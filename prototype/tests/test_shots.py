import pytest

from scenarios import PAINT, RIM_LEFT, RIM_RIGHT, SCENARIOS, sample
from shotvision.config import load_config
from shotvision.pipeline import Calibration, Pipeline
from shotvision.types import Detection, Person


def play(frames, people=()):
    pipeline = Pipeline(load_config(), Calibration("high_school", PAINT, RIM_LEFT, RIM_RIGHT))
    shots = []
    for time, position in frames:
        detections = [Detection(*position, 12, 0.9)] if position else []
        _, shot = pipeline.process(time, detections, people)
        if shot:
            shots.append(shot)
    return shots


@pytest.mark.parametrize("fps", [15, 30, 60])
@pytest.mark.parametrize("name", SCENARIOS)
def test_scenarios_at_every_frame_rate(name, fps):
    legs, expected = SCENARIOS[name]
    assert [s.result for s in play(sample(legs, fps))] == expected


def test_dropped_frames_near_the_rim():
    frames = sample(SCENARIOS["swish"][0], 30)
    kept = [f for i, f in enumerate(frames) if i % 7 not in (2, 3)]
    assert [s.result for s in play(kept)] == ["make"]


def test_two_shots_are_counted_twice():
    legs = SCENARIOS["swish"][0]
    first = sample(legs, 30)
    offset = first[-1][0] + 1 / 30
    second = [(t + offset, p) for t, p in sample(legs, 30)]
    assert [s.result for s in play(first + second)] == ["make", "make"]


def test_shooter_is_the_one_with_hands_on_the_ball():
    shooter = Person((170, 380, 230, 560), hands=((200, 450),), ankles=((190, 555), (210, 555)))
    rebounder = Person((520, 300, 600, 560), hands=((560, 320),), ankles=((550, 555),))
    shot, = play(sample(SCENARIOS["swish"][0], 30), (rebounder, shooter))
    assert shot.feet == (200, 555)
    assert shot.zone in ("midrange", "3pt")
    assert shot.release_time == pytest.approx(1.0, abs=0.25)


def test_without_people_zone_is_unknown():
    shot, = play(sample(SCENARIOS["swish"][0], 30))
    assert shot.zone == "unknown" and shot.court_point is None
