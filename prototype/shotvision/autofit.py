"""Find the court with no taps.

A coarse search over where the phone is and where it points, scored against a map of
thin painted lines, then the best guesses refined with the snapper's own solver.
"""

import math

import cv2
import numpy as np

from . import snap as sn
from .court import COURTS, RIM_FROM_BASELINE_FT, paint_corners

SCALE = 4  # the search runs on a quarter-size line map
LINE_ANGLES = (0, 8, -8, 20, -20, 35, -35, 55, -55, 90)


def line_map(image, settings):
    """Quarter-size map, 1 on a line and fading with distance from it."""
    height, width = image.shape[:2]
    half = cv2.resize(image[:, :, :3], (width // 2, height // 2), interpolation=cv2.INTER_AREA)
    pixels = half.astype(np.float32)
    ridge = np.zeros(pixels.shape[:2], bool)
    for degrees in LINE_ANGLES:
        c, r = math.cos(math.radians(degrees)), math.sin(math.radians(degrees))
        # Averaging along the direction keeps lines and washes out speckled ground.
        kernel = np.zeros((13, 13), np.float32)
        cv2.line(kernel, (int(round(6 - 6 * c)), int(round(6 - 6 * r))),
                 (int(round(6 + 6 * c)), int(round(6 + 6 * r))), 1.0)
        smooth = cv2.filter2D(pixels, -1, kernel / kernel.sum())
        for w in (2, 4):
            shift = (int(round(w * c)), int(round(-w * r)))  # across the line
            a = np.roll(smooth, shift, (0, 1))
            b = np.roll(smooth, (-shift[0], -shift[1]), (0, 1))
            differences = [np.abs(smooth - side).mean(axis=2) for side in (a, b)]
            ridge |= np.minimum(*differences) >= settings["min_contrast"]
    # Drop specks too small to be part of a line.
    count, labels, stats, _ = cv2.connectedComponentsWithStats(ridge.astype(np.uint8))
    ridge &= (stats[:, cv2.CC_STAT_AREA] >= 40)[labels]
    small = cv2.resize(ridge.astype(np.uint8) * 255, (width // SCALE, height // SCALE),
                       interpolation=cv2.INTER_AREA) > 0
    distance = cv2.distanceTransform((~small).astype(np.uint8), cv2.DIST_L2, 3)
    return np.exp(-0.5 * (distance / 1.5) ** 2).astype(np.float32)


def look_at(position, target, focal, depth, radius=6.0):
    """Camera state for a level phone at `position` (x, y, height) facing `target`."""
    eye = np.array([position[0], position[1], -position[2]])
    forward = np.array([target[0], target[1], 0.0]) - eye
    forward /= np.linalg.norm(forward)
    right = np.cross([0.0, 0, 1], forward)  # world z points down
    right /= np.linalg.norm(right)
    rotation = np.array([right, np.cross(forward, right), forward])
    vector = cv2.Rodrigues(rotation @ sn._FACING_BASKET.T)[0].ravel()
    return np.array([*vector, *(-rotation @ eye), focal, depth, radius])


def _search(lines, court_type, centre, focal, settings):
    """Best (score, state) for every camera position, over all small aim changes."""
    depth = sn.FT_Y - settings["assumed_lane_ft"]
    # Between the rule book and the roomier circles found on real courts.
    curves = sn.model_curves(court_type, depth, settings, 6.25)
    points = np.array([(x, y, 1.0) for curve in curves for x, y in curve])
    height, width = lines.shape
    step = 2  # quarter-size pixels
    shift_x = np.arange(-width // 2, width // 2 + 1, step)
    shift_y = np.arange(-height // 3, height // 3 + 1, step)
    pad = max(shift_x.max(), shift_y.max()) + 2
    padded = np.pad(lines, pad)
    stride = padded.shape[1]
    flat = padded.ravel()
    shifts = (shift_y[:, None] * stride + shift_x[None, :]).ravel()
    beside = max(int(round(settings["beside_px"] / SCALE)), 2) * stride  # lines are mostly level

    out = []
    for side in settings["search_x_ft"]:
        for away in settings["search_distance_ft"]:
            for tall in settings["search_height_ft"]:
                state = look_at((side, away, tall), (0.0, sn.FT_Y), focal, depth, 6.25)
                matrix = sn._floor_matrix(state, centre)
                if _sag(matrix, court_type) < settings["min_circle_depth_px"] * centre[0] / 960:
                    continue
                projected = points @ matrix.T
                if np.any(projected[:, 2] * np.sign(projected[:, 2].sum()) <= 0):
                    continue  # part of the key would be behind the camera
                xy = np.floor(projected[:, :2] / projected[:, 2:] / SCALE).astype(np.int64)
                if np.ptp(xy[:, 0]) > width or np.ptp(xy[:, 1]) < 4:
                    continue
                # Points that stay in the padded map for every shift.
                xy[:, 0] = np.clip(xy[:, 0], -pad + shift_x.max(), width + pad - 1 - shift_x.max())
                xy[:, 1] = np.clip(xy[:, 1], -pad + shift_y.max() + 2,
                                   height + pad - 3 - shift_y.max())
                at = (xy[:, 1] + pad) * stride + xy[:, 0] + pad
                index = at[:, None] + shifts[None, :]
                on = flat[index]
                gain = on - (flat[index - beside] + flat[index + beside]) / 2
                # Every curve has to show, so weight the weakest one.
                per_curve = gain.reshape(len(curves), -1, len(shifts)).mean(axis=1)
                score = per_curve.mean(axis=0) + per_curve.min(axis=0)
                best = int(score.argmax())
                row, column = divmod(best, len(shift_x))
                aimed = _aimed(state, shift_x[column] * SCALE, shift_y[row] * SCALE, focal)
                out.append((float(score[best]), aimed))
    return sorted(out, key=lambda item: -item[0])


def _aimed(state, dx, dy, focal):
    """The same camera turned so the picture moves by (dx, dy) pixels."""
    turn = sn._rotation(np.array([0.0, math.atan(dx / focal), 0])) @ sn._rotation(
        np.array([-math.atan(dy / focal), 0, 0]))
    rotation = turn @ sn._rotation(state[:3])
    moved = state.copy()
    moved[:3] = cv2.Rodrigues(rotation)[0].ravel()
    moved[3:6] = turn @ state[3:6]
    return moved


def _pose(state):
    """Camera position (x, y, height) and roll in radians."""
    rotation = sn._rotation(state[:3]) @ sn._FACING_BASKET
    x, y, z = -rotation.T @ state[3:6]
    return x, y, -z, math.asin(max(-1.0, min(1.0, rotation[0, 2])))


def _residuals(state, court_type, matches, centre, settings, width_scale):
    """The snapper's line residuals, with loose limits standing in for the taps."""
    lines = sn._residuals(state, court_type, matches, [], [], centre, settings, width_scale)
    _, _, tall, roll = _pose(state)
    low, high = settings["search_height_ft"][0], settings["search_height_ft"][-1]
    nominal = settings["focal_fraction"] * 2 * centre[0]
    # Without taps, height, distance and zoom can trade off, so hold the lens firmly.
    return np.append(lines, [
        (state[6] - nominal) / (0.03 * nominal),
        roll / math.radians(4.0),
        max(low - tall, 0.0, tall - high) / 0.05,
        (state[7] - (sn.FT_Y - settings["assumed_lane_ft"])) / 3.0,
    ])


def _refine(image, state, court_type, centre, settings, width_scale):
    for radius in settings["search_radius_px"]:
        curves = sn.model_curves(court_type, state[7], settings, state[8])
        matches = sn._matches(image, sn._floor_matrix(state, centre), curves,
                              max(int(radius * width_scale), 2), settings)
        if len(matches) < settings["samples_per_curve"]:
            break
        state = sn._solve(state, (court_type, matches, centre, settings, width_scale),
                          settings["solver_steps"], _residuals)
    return state


def _sag(matrix, court_type):
    """How many pixels the free-throw circle bulges away from the free-throw line."""
    half = COURTS[court_type].paint_width / 2
    a, b, top = [sn._image_point(matrix, p) for p in
                 [(-half, sn.FT_Y), (half, sn.FT_Y), (0.0, sn.FT_Y + 6.0)]]
    size = math.dist(a, b)
    if size < 1e-6:
        return 0.0
    return abs((b[0] - a[0]) * (top[1] - a[1]) - (b[1] - a[1]) * (top[0] - a[0])) / size


def _plausible(state, court_type, centre, settings):
    """A real phone standing on the court, seeing a key that is not squashed flat."""
    _, _, tall, roll = _pose(state)
    heights = settings["search_height_ft"]
    if not heights[0] - 0.3 <= tall <= heights[-1] + 0.5 or abs(roll) > math.radians(10):
        return False
    nominal = settings["focal_fraction"] * 2 * centre[0]
    if abs(state[6] / nominal - 1) > 0.15:
        return False
    matrix = sn._floor_matrix(state, centre)
    half = COURTS[court_type].paint_width / 2
    if _sag(matrix, court_type) < settings["min_circle_depth_px"] * centre[0] / 960:
        return False
    corners = [sn._image_point(matrix, (x, sn.FT_Y)) for x in (-half, half)]
    return all(0 <= x < 2 * centre[0] and 0 <= y < 2 * centre[1] for x, y in corners)


def _lane_end(image, state, court_type, centre, settings):
    """How far the lane lines run from the free-throw line before the paint stops."""
    matrix = sn._floor_matrix(state, centre)
    half = COURTS[court_type].paint_width / 2
    furthest = sn.FT_Y + RIM_FROM_BASELINE_FT  # a regulation baseline
    end, gap, length = 0.0, 0, 0.0
    while length + 0.5 <= furthest and gap < 4:
        length += 0.5
        seen = 0
        for x in (-half, half):
            a = sn._image_point(matrix, (x, sn.FT_Y - length + 0.25))
            b = sn._image_point(matrix, (x, sn.FT_Y - length - 0.25))
            size = math.dist(a, b)
            if size < 1e-6:
                continue
            nx, ny = -(b[1] - a[1]) / size, (b[0] - a[0]) / size
            seen += any(sn.line_response(image, a[0] + o * nx, a[1] + o * ny, nx, ny,
                                         settings["half_widths_px"], settings["along_px"])
                        >= settings["min_contrast"] for o in range(-3, 4))
        if seen:
            end, gap = length, 0
        else:
            gap += 1
    return min(max(end, 6.0), furthest)


def _confidence(image, state, court_type, centre, settings):
    """support() for each curve, with the contrast bar raised above this ground's grain.

    Without taps there is nothing else to vouch for a fit, and sunlit asphalt is rough
    enough to pass the ordinary bar almost anywhere.
    """
    curves = sn.model_curves(court_type, state[7], settings, state[8])
    matrix = sn._floor_matrix(state, centre)
    grain = []
    for curve in curves:
        pixels = [sn._image_point(matrix, p) for p in curve]
        for i, (x, y) in enumerate(pixels):
            a, b = pixels[max(i - 1, 0)], pixels[min(i + 1, len(pixels) - 1)]
            size = math.dist(a, b)
            if size < 1e-6:
                continue
            nx, ny = -(b[1] - a[1]) / size, (b[0] - a[0]) / size
            for side in (-settings["beside_px"], settings["beside_px"]):
                # The strongest of the same few offsets support() is allowed to try.
                grain.append(max(sn.line_response(
                    image, x + at * nx, y + at * ny, nx, ny,
                    settings["half_widths_px"], settings["along_px"])
                    for at in range(side - settings["on_line_px"], side + settings["on_line_px"] + 1)))
    bar = max(settings["min_contrast"], float(np.percentile(grain, settings["grain_percentile"])))
    return sn.support(image, matrix, curves, dict(settings, min_contrast=bar))


def _rank(shares):
    """(average support, weakest line). A fit that misses one line shows in the second."""
    return sum(shares) / 4, min(shares)


def find(image, court_type, settings):
    """The court as {"paint", "court", "rim", "score", "lane_end_ft", "camera_height_ft"}.

    Returns None if no fit is good enough. `paint` (where the lane lines are painted to)
    and `rim` are in the same order as the six taps, so passing them to snap() after a
    drag refits the court. `court` is the regulation corners, which zones are measured
    from. The rim is placed by assuming its height.
    """
    width_scale = image.shape[1] / 1920.0
    centre = (image.shape[1] / 2, image.shape[0] / 2)
    focal = settings["focal_fraction"] * image.shape[1]
    guesses = _search(line_map(image, settings), court_type, centre, focal, settings)

    best = None
    for _, state in guesses[:settings["refine_count"]]:
        state = _refine(image, state, court_type, centre, settings, width_scale)
        if not _plausible(state, court_type, centre, settings):
            continue
        shares = _confidence(image, state, court_type, centre, settings)
        score, weakest = _rank(shares)
        if min(shares[2], shares[3]) < settings["min_support"] or score < settings["min_find_support"]:
            continue
        if best is None or score + weakest > best[0] + best[1]:
            best = (score, weakest, state)
        if weakest >= settings["sure_find_support"]:
            break
    if best is None:
        return None

    score, weakest, state = best
    # Fit once more with the lane lines drawn as long as they really are: more paint to
    # hold on to than the search assumed.
    length = _lane_end(image, state, court_type, centre, settings)
    state = state.copy()
    state[7] = sn.FT_Y - length
    polished = _refine(image, state, court_type, centre,
                       dict(settings, assumed_lane_ft=length), width_scale)
    if _plausible(polished, court_type, centre, settings):
        again, low = _rank(_confidence(image, polished, court_type, centre, settings))
        if again + low >= score + weakest:
            score, state = again, polished
    state = state.copy()
    state[7] = sn.FT_Y - _lane_end(image, state, court_type, centre, settings)
    matrix = sn._floor_matrix(state, centre)
    half = COURTS[court_type].paint_width / 2
    paint = [sn._image_point(matrix, p) for p in
             [(-half, state[7]), (half, state[7]), (half, sn.FT_Y), (-half, sn.FT_Y)]]
    return {"paint": paint, "court": [sn._image_point(matrix, p) for p in paint_corners(court_type)],
            "rim": sn._rim_points(state, centre, settings["rim_height_ft"]),
            "score": score, "lane_end_ft": float(sn.FT_Y - state[7]),
            "camera_height_ft": float(_pose(state)[2])}
