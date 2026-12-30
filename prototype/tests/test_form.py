import math
import random

import pytest

from shotvision.config import load_config
from shotvision.form import FormShot, Reading, angle, find_form_patterns, follow, measure

SETTINGS = load_config()["form"]


def body(elbow, knee):
    """A 3D figure whose right elbow and both knees have known angles."""
    def bend(top, middle, degrees, size):
        turn = math.radians(180 - degrees)
        return (middle[0] + size * math.sin(turn), middle[1] + (middle[1] - top[1]) / abs(middle[1] - top[1]) * size * math.cos(turn), middle[2])
    joints = {"right_shoulder": (0.2, 0.5, 0.0), "right_elbow": (0.2, 0.2, 0.0)}
    joints["right_wrist"] = bend(joints["right_shoulder"], joints["right_elbow"], elbow, 0.3)
    for side, x in (("left", -0.1), ("right", 0.1)):
        joints[f"{side}_hip"], joints[f"{side}_knee"] = (x, 0.0, 0.0), (x, -0.4, 0.0)
        joints[f"{side}_ankle"] = bend(joints[f"{side}_hip"], joints[f"{side}_knee"], knee, 0.4)
    return joints


def shot():
    return [(i / 30, body(80 if 0.3 < i / 30 < 0.9 else 170, 110 if 0.4 < i / 30 < 0.7 else 170)) for i in range(38)]


def test_angle():
    assert angle((0, 0, 0), (1, 0, 0), (1, 0, 1)) == pytest.approx(90)
    assert angle((0, 0, 0), (1, 0, 0), (2, 0, 0)) == pytest.approx(180)


def test_known_angles_come_back():
    form = measure(shot(), 1.0, "right")
    assert form["elbow"].value == pytest.approx(80)
    assert form["knee"].value == pytest.approx(110)
    assert form["knee"].gap == pytest.approx(0)


def test_one_bad_frame_does_not_matter():
    frames = shot()
    frames[15] = (frames[15][0], body(5, 5))
    assert measure(frames, 1.0, "right")["knee"].value == pytest.approx(110)


def test_only_the_shooting_arm_counts():
    assert "elbow" not in measure(shot(), 1.0, "left")
    assert measure([], 1.0, "right") == {}


def test_a_bystander_is_not_followed():
    player, other = {"box": (440, 100, 560, 420)}, {"box": (840, 100, 960, 420)}
    frames = [(i / 30, [other, player]) for i in range(38)]
    assert [p for _, p in follow(frames, (500, 420), 1.0)] == [player] * 38
    assert follow(frames, (3000, 420), 1.0) == []


def shots(rng, knee=lambda x, made: (100, 5), count=20, base=0):
    out = []
    for x in range(0, 60, 10):
        for _ in range(count):
            made = rng.random() < 0.4
            middle, spread = knee(x, made)
            out.append(FormShot(x, 0, made, Reading(base + rng.gauss(middle, spread), 2), Reading(rng.gauss(80, 5), 2)))
    return out


def test_a_varied_spot_is_found():
    first = find_form_patterns([shots(random.Random(1), lambda x, made: (100, 18 if x == 0 else 5))], SETTINGS)[0]
    assert (first.kind, first.metric, first.spot) == ("spot", "knee", (0, 0))
    assert first.t > 0


def test_less_bend_on_misses_is_found():
    first = find_form_patterns([shots(random.Random(1), lambda x, made: (100 if made else 108, 5))], SETTINGS)[0]
    assert (first.kind, first.metric) == ("shift", "knee")
    assert first.mine - first.others == pytest.approx(8, abs=2)


def test_a_moved_camera_is_not_a_habit():
    rng = random.Random(3)
    assert find_form_patterns([shots(rng), shots(rng, base=40)], SETTINGS) == []


def test_a_badly_read_spot_is_not_a_habit():
    rng = random.Random(1)
    player = [FormShot(s.x, s.y, s.made, Reading(s.knee.value, 11 if s.x == 0 else 2), s.elbow)
              for s in shots(rng, lambda x, made: (100, 14 if x == 0 else 5))]
    assert find_form_patterns([player], SETTINGS) == []
