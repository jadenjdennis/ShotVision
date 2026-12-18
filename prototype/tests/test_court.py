import pytest

from shotvision.court import (classify_zone, distance_to_three_line, homography,
                              paint_corners, project)

IMAGE = [(300, 560), (700, 560), (640, 420), (360, 420)]


def test_homography_maps_corners_and_round_trips():
    matrix = homography(IMAGE, paint_corners("high_school"))
    for pixel, court in zip(IMAGE, paint_corners("high_school")):
        assert project(matrix, pixel) == pytest.approx(court, abs=1e-6)


def test_homography_rejects_points_in_a_line():
    with pytest.raises(ValueError):
        homography([(0, 0), (1, 1), (2, 2), (3, 3)], paint_corners("nba"))


@pytest.mark.parametrize("court, point, zone", [
    ("high_school", (0, 3), "layup"),
    ("high_school", (0, 19.5), "midrange"),
    ("high_school", (0, 20), "3pt"),
    ("nba", (0, 23), "midrange"),
    ("nba", (22.5, 0), "3pt"),       # corner three, inside the arc radius
    ("nba", (21.5, 0), "midrange"),
    ("college", (21.8, -2), "3pt"),
    ("college", (15, 15), "midrange"),
])
def test_zones(court, point, zone):
    assert classify_zone(court, point, 6.0) == zone


def test_distance_to_line():
    assert distance_to_three_line("high_school", (0, 20.25)) == pytest.approx(0.5)
    assert distance_to_three_line("nba", (21.0, 0)) == pytest.approx(1.0)
