"""Write the cases the Swift port must reproduce. Rerun after changing logic or config."""

import json
import random
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "prototype" / "tests"))

from scenarios import PAINT, RIM_LEFT, RIM_RIGHT, SCENARIOS, sample  # noqa: E402
from shotvision.config import load_config  # noqa: E402
from shotvision.form import FormShot, Reading, find_form_patterns, measure  # noqa: E402
from shotvision.insights import SavedShot, find_patterns  # noqa: E402
from shotvision.pipeline import Calibration, Pipeline  # noqa: E402
from shotvision.types import Detection, Person  # noqa: E402

OUTPUT = ROOT / "ios" / "ShotTrackerTests" / "Fixtures" / "parity.json"
SHOOTER = {"box": [170, 380, 230, 560], "hands": [[200, 450]], "ankles": [[190, 555], [210, 555]]}


def build():
    cases = []
    for name, (legs, _) in SCENARIOS.items():
        for fps in (15, 30, 60):
            pipeline = Pipeline(load_config(), Calibration("high_school", PAINT, RIM_LEFT, RIM_RIGHT))
            person = Person(tuple(SHOOTER["box"]), tuple(map(tuple, SHOOTER["hands"])),
                            tuple(map(tuple, SHOOTER["ankles"])))
            frames, shots = [], []
            for time, position in sample(legs, fps):
                frames.append({"t": time, "ball": list(position) if position else None})
                detections = [Detection(*position, 12, 0.9)] if position else []
                _, shot = pipeline.process(time, detections, (person,))
                if shot:
                    shots.append({"release": shot.release_time, "result": shot.result,
                                  "confidence": shot.confidence, "zone": shot.zone,
                                  "court": list(shot.court_point)})
            cases.append({"name": f"{name}@{fps}", "frames": frames, "shots": shots})
    return {"court_type": "high_school", "paint": PAINT, "rim_left": RIM_LEFT,
            "rim_right": RIM_RIGHT, "shooter": SHOOTER, "cases": cases}


def build_insights():
    """Made-up players with real habits, so that every kind of pattern turns up."""
    rng = random.Random(7)
    spots = {"layup": [(1, 2)], "midrange": [(-11, 6), (0, 13), (11, 6)],
             "3pt": [(-18, 12), (0, 22), (18, 12)]}
    cases = []
    for _ in range(12):
        habit = {k: rng.uniform(-0.35, 0.35) for k in ("left", "late", "quick", "last")}
        weights = [rng.choice((0.05, 1)) for _ in range(2)] + [1]
        sessions = []
        for number in range(3):
            time, shots = 0.0, []
            for i in range(60):
                gap = rng.choice((4, 14)) if rng.random() > 0.05 else 0.5
                time += gap
                zone = rng.choices(list(spots), weights)[0]
                x, y = rng.choice(spots[zone])
                p = (0.5 + habit["left"] * (x < -5) + habit["late"] * (i > 40)
                     + habit["quick"] * (gap == 4) + habit["last"] * (number == 2))
                known = rng.random() > 0.05
                shots.append(SavedShot(time, zone if known else "unknown", rng.random() < p,
                                       x if known else None, y if known else None))
            sessions.append(shots)
        patterns = find_patterns(sessions, load_config()["insights"])
        cases.append({"sessions": [[vars(s) for s in shots] for shots in sessions],
                      "patterns": [vars(p) for p in patterns]})
    return {"cases": cases}


def build_form():
    """Made-up joints and made-up players with form habits."""
    rng = random.Random(11)
    names = [f"{s}_{n}" for s in ("left", "right") for n in ("shoulder", "elbow", "wrist", "hip", "knee", "ankle")]
    windows = []
    for _ in range(6):
        place = {n: [rng.uniform(-1, 1) for _ in range(3)] for n in names}
        frames = []
        for i in range(40):
            joints = {n: [round(v + rng.gauss(0, 0.05), 3) for v in p] for n, p in place.items() if rng.random() > 0.1}
            frames.append((i / 30, joints))
        readings = measure(frames, 1.0, "right")
        windows.append({"frames": [{"t": t, "joints": j} for t, j in frames],
                        "readings": {k: vars(r) for k, r in readings.items()}})
    cases = []
    for _ in range(16):
        loose, shift, wild = rng.choice((0, 14)), rng.choice((0, 7)), rng.choice((0, 9))
        sessions = []
        for number in range(2):
            shots = []
            for x in (-20, -10, 0, 10, 20):
                for _ in range(15):
                    made = rng.random() < 0.4
                    knee = rng.gauss(100 + 30 * number + (0 if made else shift), 5 + loose * (x == 0))
                    elbow = rng.gauss(80, 5 + (0 if made else wild))
                    shots.append(FormShot(x + rng.random(), 10 + rng.random(), made,
                                          Reading(knee, rng.uniform(0, 14)) if rng.random() > 0.05 else None, Reading(elbow, 2)))
            sessions.append(shots)
        cases.append({"sessions": [[{"x": s.x, "y": s.y, "made": s.made, "knee": s.knee and vars(s.knee),
                                     "elbow": vars(s.elbow)} for s in shots] for shots in sessions],
                      "patterns": [vars(p) for p in find_form_patterns(sessions, load_config()["form"])]})
    return {"windows": windows, "cases": cases}


if __name__ == "__main__":
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(build()))
    OUTPUT.with_name("insights.json").write_text(json.dumps(build_insights()))
    OUTPUT.with_name("form.json").write_text(json.dumps(build_form()))
    print(f"wrote {OUTPUT}")
