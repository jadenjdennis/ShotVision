import math

import pytest

from shotvision.form import angle, measure


def body(x, elbow, knee, raised):
    """A stick figure whose right elbow and knees have known angles."""
    shoulder, hip = (x, 200.0), (x, 300.0)
    upper = math.radians(-60 if raised else 60)
    elbow_at = (x + 50 * math.cos(upper), 200 + 50 * math.sin(upper))
    turn = upper + math.pi - math.radians(elbow)
    wrist = (elbow_at[0] + 50 * math.cos(turn), elbow_at[1] + 50 * math.sin(turn))
    knee_at = (x, 360.0)
    down = math.radians(90 + 180 - knee)
    ankle = (x + 60 * math.cos(down), 360 + 60 * math.sin(down))
    joints = {"right_shoulder": shoulder, "right_hip": hip, "right_elbow": elbow_at, "right_wrist": wrist,
              "right_knee": knee_at, "right_ankle": ankle}
    return {"box": (x - 60, 100, x + 60, 420), "joints": joints}


def shot(x=500):
    frames = []
    for i in range(38):
        t = i / 30  # the release is at 1.0
        frames.append((t, [body(x, 170 if t > 0.9 else 80, 110 if 0.4 < t < 0.7 else 170, t > 0.8)]))
    return frames


def test_angle():
    assert angle((0, 0), (1, 0), (1, 1)) == pytest.approx(90)
    assert angle((0, 0), (1, 0), (2, 0)) == pytest.approx(180)


def test_known_angles_come_back():
    form = measure(shot(), (500, 420), 1.0)
    assert form.side == "right"
    assert form.elbow_bend == pytest.approx(80, abs=1)
    assert form.elbow_release == pytest.approx(170, abs=1)
    assert form.knee_bend == pytest.approx(110, abs=1)
    assert form.release_height > 0.5


def test_a_bystander_is_ignored():
    frames = [(t, [body(900, 45, 45, True)] + people) for t, people in shot()]
    assert measure(frames, (500, 420), 1.0) == measure(shot(), (500, 420), 1.0)


def test_one_bad_frame_does_not_matter():
    frames = shot()
    frames[15] = (frames[15][0], [body(500, 5, 5, False)])
    assert measure(frames, (500, 420), 1.0).knee_bend == pytest.approx(110, abs=1)


def test_no_shooter():
    assert measure([], (0, 0), 1.0) is None
    assert measure(shot(), (3000, 420), 1.0) is None
