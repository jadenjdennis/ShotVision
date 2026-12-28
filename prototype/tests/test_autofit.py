"""Finding the court with no taps, on the drawn court from test_snap."""

import numpy as np
from test_snap import SETTINGS, _court_image, _error_ft, _view

from shotvision import autofit, snap as sn


def test_finds_the_court_without_taps():
    state, matrix, _, rim = _view()
    result = autofit.find(_court_image(matrix, state[7]), "high_school", SETTINGS)
    assert result is not None
    assert _error_ft(matrix, result["paint"]) < 1.5
    assert max(np.hypot(*np.subtract(a, b)) for a, b in zip(result["rim"], rim)) < 25


def test_a_found_court_can_be_refitted_as_taps():
    state, matrix, _, _ = _view()
    image = _court_image(matrix, state[7])
    found = autofit.find(image, "high_school", SETTINGS)
    refit = sn.snap(image, "high_school", found["paint"], found["rim"], SETTINGS)
    assert refit["snapped"]
    assert _error_ft(matrix, refit["paint"]) < 1.5


def test_finds_nothing_without_lines():
    grain = np.random.default_rng(2).normal(110, 40, (1080, 1920, 3)).clip(0, 255).astype(np.uint8)
    assert autofit.find(grain, "high_school", SETTINGS) is None
