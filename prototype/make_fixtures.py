"""Write the cases the Swift port must reproduce. Rerun after changing logic or config."""

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "prototype" / "tests"))

from scenarios import PAINT, RIM_LEFT, RIM_RIGHT, SCENARIOS, sample  # noqa: E402
from shotvision.config import load_config  # noqa: E402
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


if __name__ == "__main__":
    OUTPUT.parent.mkdir(parents=True, exist_ok=True)
    OUTPUT.write_text(json.dumps(build()))
    print(f"wrote {OUTPUT}")
