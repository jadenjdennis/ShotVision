"""The snapper against a drawn court seen by a known low camera."""

import math

import cv2
import numpy as np
import pytest

from shotvision import snap as sn
from shotvision.config import load_config
from shotvision.court import homography, paint_corners, project

SETTINGS = load_config()["snap"]
CENTRE = (960, 540)
# Phone 1.3 ft up, 36 ft from the rim, turned a little; lanes stop 14 ft from the line.
CAMERA = np.array([0.03, 0.12, 0.01, 0.0, -2.0, 36.0, 1420.0, sn.FT_Y - 14.0])
CHECKS = [(0, 10), (0, 13.75), (0, 19.75), (14, 14), (-10, 7)]


def _view():
    state = CAMERA.copy()
    # Place the camera at height 1.3 ft behind court point (0, 36).
    rotation = sn._rotation(state[:3]) @ sn._FACING_BASKET
    state[3:6] = -rotation @ np.array([0.0, 36.0, -1.3])
    matrix = sn._floor_matrix(state, CENTRE)
    taps = [sn._image_point(matrix, p) for p in
            [(-6, state[7]), (6, state[7]), (6, sn.FT_Y), (-6, sn.FT_Y)]]
    rim = sn._rim_points(state, CENTRE, 10.0)
    return state, matrix, taps, rim


def _court_image(matrix, depth):
    image = np.full((1080, 1920, 3), 80, np.uint8)
    image += np.random.default_rng(1).integers(0, 12, image.shape, dtype=np.uint8)
    for curve in sn.model_curves("high_school", depth, dict(SETTINGS, samples_per_curve=200)):
        points = np.array([sn._image_point(matrix, p) for p in curve], np.int32)
        cv2.polylines(image, [points], False, (40, 200, 230), 3, cv2.LINE_AA)  # yellow paint
    return image


def _error_ft(truth, paint):
    back = np.linalg.inv(homography(paint_corners("high_school"), paint))
    return max(math.dist(point, project(back, sn._image_point(truth, point))) for point in CHECKS)


def _noisy(points, amount, seed):
    rng = np.random.default_rng(seed)
    return [(x + rng.uniform(-amount, amount), y + rng.uniform(-amount, amount)) for x, y in points]


@pytest.mark.parametrize("seed", [1, 2, 3])
def test_snaps_noisy_taps_onto_the_paint(seed):
    state, matrix, taps, rim = _view()
    noisy = _noisy(taps, 8, seed)
    result = sn.snap(_court_image(matrix, state[7]), "high_school", noisy, _noisy(rim, 1.5, seed),
                     SETTINGS)
    assert result["snapped"]
    # Over 100 noisy trials the median is 0.9 ft and the 95th percentile 1.3 ft.
    assert _error_ft(matrix, result["paint"]) < 1.5
    assert result["lane_end_ft"] == pytest.approx(14.0, abs=1.5)
    # Four taps alone, with the far ones assumed to be a regulation baseline, are far worse.
    assert _error_ft(matrix, noisy) > 3.0


def test_without_paint_the_fit_comes_from_the_taps():
    _, matrix, taps, rim = _view()
    result = sn.snap(np.full((1080, 1920, 3), 80, np.uint8), "high_school", taps, rim, SETTINGS)
    assert not result["snapped"]
    assert _error_ft(matrix, result["paint"]) < 1.0


def test_speckled_ground_is_not_mistaken_for_paint():
    # Sunlit asphalt: strong grain, no lines anywhere.
    _, matrix, taps, rim = _view()
    grain = np.random.default_rng(2).normal(110, 40, (540, 960)).clip(0, 255).astype(np.uint8)
    image = cv2.cvtColor(cv2.resize(grain, (1920, 1080)), cv2.COLOR_GRAY2BGR)
    result = sn.snap(image, "high_school", taps, rim, SETTINGS)
    assert not result["snapped"]


def test_nonsense_taps_are_refused():
    taps = [(100, 100), (900, 1000), (200, 900), (1800, 50)]
    image = np.full((1080, 1920, 3), 80, np.uint8)
    assert sn.snap(image, "high_school", taps, [(10, 1000), (1900, 1000)], SETTINGS) is None
