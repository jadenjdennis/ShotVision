"""Snap a tapped calibration onto the painted key.

The fit uses the two lane lines, the free-throw line and the free-throw circle. The
two "baseline" taps only say where the lane lines run and that both are at the same
depth, so a court whose lines stop short of a regulation baseline still fits.

Images are BGR or BGRA arrays. Mirrored by ios/ShotTracker/Court/LineSnapper.swift.
"""

import math

import numpy as np

from .court import (COURTS, FT_LINE_FROM_BASELINE_FT, RIM_FROM_BASELINE_FT, paint_corners,
                    project)

FT_Y = FT_LINE_FROM_BASELINE_FT - RIM_FROM_BASELINE_FT


def model_curves(court_type, depth, settings, radius=6.0):
    """Painted curves as lists of court points; `depth` is where the lane taps sit."""
    half = COURTS[court_type].paint_width / 2
    n = settings["samples_per_curve"]
    ys = [depth + (FT_Y - depth) * (i + 0.5) / n for i in range(n)]
    xs = [-half + 2 * half * (i + 0.5) / n for i in range(n)]
    angles = [math.pi * (i + 0.5) / n for i in range(n)]
    return [[(-half, y) for y in ys], [(half, y) for y in ys], [(x, FT_Y) for x in xs],
            # 6 ft by the rules, though real paint is often a little off
            [(radius * math.cos(a), FT_Y + radius * math.sin(a)) for a in angles]]


def _colour(image, x, y):
    height, width = image.shape[:2]
    column, row = int(math.floor(x + 0.5)), int(math.floor(y + 0.5))
    if not (0 <= column < width and 0 <= row < height):
        return None
    return [float(v) for v in image[row, column][:3]]


def _strip(image, x, y, tx, ty, along):
    """Mean colour over a short run along the line, so speckled ground averages out."""
    colours = [_colour(image, x + a * tx, y + a * ty) for a in along]
    if None in colours:
        return None
    return [sum(channel) / len(colours) for channel in zip(*colours)]


def line_response(image, x, y, nx, ny, half_widths, along):
    """How much (x, y) differs from the ground on both sides along the normal.

    Works for paint of any colour. A plain edge (kerb, shadow) scores low because one
    side matches the centre.
    """
    tx, ty = ny, -nx
    centre = _strip(image, x, y, tx, ty, along)
    if centre is None:
        return 0.0
    best = 0.0
    for w in half_widths:
        sides = [_strip(image, x + s * w * nx, y + s * w * ny, tx, ty, along) for s in (-1, 1)]
        if None in sides:
            continue
        differences = [sum(abs(a - b) for a, b in zip(centre, side)) / 3 for side in sides]
        best = max(best, min(differences))
    return best


RIM_HALF_WIDTH_FT = 0.75
# Camera state: rotation (3), translation (3), focal length in pixels, lane tap depth (ft),
# free-throw circle radius (ft).
# World axes are court x, court y and DOWN, which makes them right handed.
_FACING_BASKET = np.array([[1.0, 0, 0], [0, 0, 1.0], [0, -1.0, 0]])


def _rotation(v):
    angle = float(np.linalg.norm(v))
    if angle < 1e-12:
        return np.eye(3)
    x, y, z = v / angle
    k = np.array([[0, -z, y], [z, 0, -x], [-y, x, 0]])
    return np.eye(3) + math.sin(angle) * k + (1 - math.cos(angle)) * k @ k


def _floor_matrix(state, centre):
    """3x3 matrix from court feet (on the floor) to image pixels."""
    rotation = _rotation(state[:3]) @ _FACING_BASKET
    focal = state[6]
    intrinsics = np.array([[focal, 0, centre[0]], [0, focal, centre[1]], [0, 0, 1.0]])
    matrix = intrinsics @ np.column_stack([rotation[:, 0], rotation[:, 1], state[3:6]])
    return matrix / matrix[2, 2]


def _image_point(params, point):
    x, y, w = params @ (point[0], point[1], 1.0)
    return (x / w, y / w)


def _rim_points(state, centre, height):
    rotation = _rotation(state[:3]) @ _FACING_BASKET
    out = []
    for side in (-RIM_HALF_WIDTH_FT, RIM_HALF_WIDTH_FT):
        x, y, z = rotation @ (side, 0.0, -height) + state[3:6]
        z = max(z, 0.1)
        out.append((centre[0] + state[6] * x / z, centre[1] + state[6] * y / z))
    return out


def _matches(image, params, curves, radius, settings, shift=0):
    """(curve index, sample index, matched pixel, normal) for every sample with paint nearby."""
    found = []
    for c, curve in enumerate(curves):
        pixels = [_image_point(params, p) for p in curve]
        for i, (x, y) in enumerate(pixels):
            a, b = pixels[max(i - 1, 0)], pixels[min(i + 1, len(pixels) - 1)]
            length = math.hypot(b[0] - a[0], b[1] - a[1])
            if length < 1e-6:
                continue
            nx, ny = -(b[1] - a[1]) / length, (b[0] - a[0]) / length
            best = None
            for offset in range(-radius, radius + 1):
                at = offset + shift
                response = line_response(image, x + at * nx, y + at * ny, nx, ny,
                                         settings["half_widths_px"], settings["along_px"])
                if response < settings["min_contrast"]:
                    continue
                # Prefer paint close to where the model already is.
                score = response * (1.0 - 0.5 * abs(offset) / (radius + 1))
                if best is None or score > best[0]:
                    best = (score, offset)
            if best:
                found.append((c, i, (x + best[1] * nx, y + best[1] * ny), (nx, ny)))
    return found


def support(image, params, curves, settings):
    """How much more of each curve lies on paint than the ground just beside it does.

    Comparing with parallel copies of the curve keeps rough ground from passing as paint.
    """
    def shares(shift):
        found = _matches(image, params, curves, settings["on_line_px"], settings, shift)
        return [sum(1 for m in found if m[0] == c) / len(curve) for c, curve in enumerate(curves)]

    on, left, right = [shares(s) for s in (0, -settings["beside_px"], settings["beside_px"])]
    return [a - (b + c) / 2 for a, b, c in zip(on, left, right)]


def _residuals(state, court_type, matches, taps, rim, centre, settings, width_scale):
    depth = state[7]
    matrix = _floor_matrix(state, centre)
    curves = model_curves(court_type, depth, settings, state[8])
    half = COURTS[court_type].paint_width / 2
    out = []
    limit = settings["outlier_px"] * width_scale
    for c, i, pixel, (nx, ny) in matches:
        x, y = _image_point(matrix, curves[c][i])
        r = nx * (x - pixel[0]) + ny * (y - pixel[1])
        # Far matches count less (Cauchy weighting).
        out.append(r / math.sqrt(1.0 + (r / limit) ** 2))
    corners = [(-half, depth), (half, depth), (half, FT_Y), (-half, FT_Y)]
    seen = [_image_point(matrix, corner) for corner in corners] + _rim_points(state, centre, settings["rim_height_ft"])
    sigmas = [settings["tap_sigma_px"]] * 4 + [settings["rim_sigma_px"]] * 2
    for (x, y), tap, sigma in zip(seen, list(taps) + list(rim), sigmas):
        out += [(x - tap[0]) / (sigma * width_scale), (y - tap[1]) / (sigma * width_scale)]
    # The main camera's focal length is roughly known.
    nominal = settings["focal_fraction"] * 2 * centre[0]
    out.append((state[6] - nominal) / (0.08 * nominal))
    out.append((state[8] - 6.0) / settings["circle_sigma_ft"])
    return np.array(out)


def _solve(state, arguments, steps, residuals=None):
    """Damped Gauss-Newton with the matches held fixed."""
    residuals = residuals or _residuals
    damping = 1e-3
    for _ in range(steps):
        r = residuals(state, *arguments)
        jacobian = np.empty((len(r), len(state)))
        for k in range(len(state)):
            step = 1e-6 * max(abs(state[k]), 1.0)
            moved = state.copy()
            moved[k] += step
            jacobian[:, k] = (residuals(moved, *arguments) - r) / step
        normal = jacobian.T @ jacobian
        scaled = normal + damping * np.diag(np.diag(normal) + 1e-6)
        trial = state - np.linalg.solve(scaled, jacobian.T @ r)
        after = residuals(trial, *arguments)
        if after @ after < r @ r:
            state, damping = trial, damping / 4
        else:
            damping *= 8
    return state


def _from_taps(court_type, taps, rim, centre, settings, width_scale):
    """Camera that best explains the six taps, tried from several starting places."""
    best = None
    for distance in (20.0, 30.0, 45.0):
        for height in (2.0, 5.0):
            start = np.array([0.0, 0, 0, 0, height, distance,
                              settings["focal_fraction"] * 2 * centre[0], -RIM_FROM_BASELINE_FT, 6.0])
            # Aim at the free-throw line.
            start[4] = height - 0.1 * distance
            arguments = (court_type, [], taps, rim, centre, settings, width_scale)
            state = _solve(start, arguments, 40)
            r = _residuals(state, *arguments)
            if best is None or r @ r < best[0]:
                best = (r @ r, state)
    return best[1]


def _result(state, court_type, centre, **extra):
    matrix = _floor_matrix(state, centre)
    rotation = _rotation(state[:3]) @ _FACING_BASKET
    position = -rotation.T @ state[3:6]
    return {"paint": [project(matrix, p) for p in paint_corners(court_type)],
            "lane_end_ft": float(FT_Y - state[7]), "camera_height_ft": float(-position[2]), **extra}


def snap(image, court_type, taps, rim, settings):
    """Calibration fitted as a real camera, then refined onto the paint.

    `taps` are the four paint taps and `rim` the left and right rim taps. Returns
    {"paint": four refined corners, "snapped": whether paint was used, "support",
    "lane_end_ft", "camera_height_ft"}, or None if no camera explains the taps.
    """
    width_scale = image.shape[1] / 1920.0
    centre = (image.shape[1] / 2, image.shape[0] / 2)
    state = _from_taps(court_type, taps, rim, centre, settings, width_scale)
    matrix = _floor_matrix(state, centre)
    half = COURTS[court_type].paint_width / 2
    seen = [_image_point(matrix, c) for c in
            [(-half, state[7]), (half, state[7]), (half, FT_Y), (-half, FT_Y)]]
    seen += _rim_points(state, centre, settings["rim_height_ft"])
    errors = [math.dist(a, b) for a, b in zip(seen, list(taps) + list(rim))]
    if max(errors) > settings["max_tap_error_px"] * width_scale:
        return None
    from_taps = _result(state, court_type, centre, snapped=False, support=[0.0] * 4)

    for radius in settings["search_radius_px"]:
        curves = model_curves(court_type, state[7], settings, state[8])
        matches = _matches(image, _floor_matrix(state, centre), curves,
                           max(int(radius * width_scale), 2), settings)
        if len(matches) < settings["samples_per_curve"]:
            return from_taps
        state = _solve(state, (court_type, matches, taps, rim, centre, settings, width_scale),
                       settings["solver_steps"])
    matrix = _floor_matrix(state, centre)
    shares = support(image, matrix, model_curves(court_type, state[7], settings, state[8]), settings)
    result = _result(state, court_type, centre, snapped=True, support=shares)
    # Judged over all four curves together, since any one of them can be faint or in
    # shade. The circle must show, and the free-throw corners must stay near the taps.
    moved = max(math.dist(result["paint"][i], taps[i]) for i in (2, 3))
    if (sum(shares) / 4 < settings["min_support"]
            or shares[3] < settings["min_support"]
            or moved > settings["max_move_px"] * width_scale):
        return from_taps
    return result
