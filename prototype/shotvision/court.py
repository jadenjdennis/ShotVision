"""Court geometry, image-to-court homography and zones.

Court frame, in feet: origin on the floor under the rim centre, x to the right
and y toward half court, as seen by someone at half court facing the basket.
"""

import math
from dataclasses import dataclass

import numpy as np

RIM_FROM_BASELINE_FT = 5.25
FT_LINE_FROM_BASELINE_FT = 19.0


@dataclass(frozen=True)
class Court:
    paint_width: float
    arc_radius: float
    corner_x: float  # straight corner three lines; equal to arc_radius if none


COURTS = {
    "high_school": Court(12.0, 19.75, 19.75),
    "college": Court(12.0, 22.0 + 1.75 / 12, 21.0 + 7.875 / 12),
    "nba": Court(16.0, 23.75, 22.0),
}

# Tap order for the four paint corners.
PAINT_CORNER_NAMES = ("baseline left", "baseline right", "free-throw right", "free-throw left")


def paint_corners(court_type):
    half = COURTS[court_type].paint_width / 2
    near = -RIM_FROM_BASELINE_FT
    far = FT_LINE_FROM_BASELINE_FT - RIM_FROM_BASELINE_FT
    return [(-half, near), (half, near), (half, far), (-half, far)]


def homography(source, target):
    """3x3 matrix mapping four source points onto four target points."""
    rows, values = [], []
    for (x, y), (u, v) in zip(source, target):
        rows.append([x, y, 1, 0, 0, 0, -u * x, -u * y])
        rows.append([0, 0, 0, x, y, 1, -v * x, -v * y])
        values += [u, v]
    matrix = np.array(rows, dtype=float)
    if len(values) != 8 or np.linalg.matrix_rank(matrix) < 8:
        raise ValueError("calibration needs four points, no three in a line")
    return np.append(np.linalg.solve(matrix, values), 1.0).reshape(3, 3)


def project(matrix, point):
    x, y, w = matrix @ np.array([point[0], point[1], 1.0])
    if abs(w) < 1e-9:
        raise ValueError("point maps to the horizon")
    return (float(x / w), float(y / w))


def is_three(court_type, point):
    court = COURTS[court_type]
    x, y = point
    # Height at which the straight corner line meets the arc.
    break_y = math.sqrt(max(court.arc_radius**2 - court.corner_x**2, 0.0))
    if y <= break_y:
        return abs(x) > court.corner_x
    return math.hypot(x, y) > court.arc_radius


def distance_to_three_line(court_type, point):
    court = COURTS[court_type]
    x, y = point
    break_y = math.sqrt(max(court.arc_radius**2 - court.corner_x**2, 0.0))
    if y <= break_y:
        return abs(abs(x) - court.corner_x)
    return abs(math.hypot(x, y) - court.arc_radius)


def classify_zone(court_type, point, layup_radius_ft):
    if math.hypot(*point) <= layup_radius_ft:
        return "layup"
    return "3pt" if is_three(court_type, point) else "midrange"
