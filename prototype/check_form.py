"""How far can the form measurements be trusted on a real session, and what do they show?

usage: python check_form.py shots.json joints3d.json [right|left]

shots.json is the windows file given to tools/extract_poses_3d.swift, with x, y and made per shot.
There is no ground truth for joint angles, so this checks what can be checked:
coverage   how often each number could be measured at all
noise      the same shot measured twice, from odd and from even frames; how much they differ
spread     how much the number varies between shots from one spot; must be well above the noise
false      how often shuffled or made-up shots with no habit still produce a pattern
"""

import json
import random
import sys
from statistics import median

from shotvision.config import load_config
from shotvision.form import METRICS, FormShot, Reading, _strays, find_form_patterns, measure


def load(shots_path, joints_path, hand):
    shots, joints = json.load(open(shots_path)), json.load(open(joints_path))
    return [FormShot(s["x"], s["y"], s["made"],
                     **measure([(f["t"], f["joints"]) for f in j["frames"] if f["joints"]], s["release"], hand))
            for s, j in zip(shots, joints)]


def false_rate(settings, runs=2000):
    rng = random.Random(2)
    hits = 0
    for _ in range(runs):
        shots = [FormShot(x, 0, rng.random() < 0.35, Reading(rng.gauss(100, 8), 2), Reading(rng.gauss(80, 8), 2))
                 for x in range(0, 80, 10) for _ in range(10)]
        hits += bool(find_form_patterns([shots], settings))
    return hits / runs


def main(shots_path, joints_path, hand="right"):
    settings = load_config()["form"]
    shots = load(shots_path, joints_path, hand)
    for metric in METRICS:
        have = [getattr(s, metric) for s in shots if getattr(s, metric)]
        spots = _strays([shots], metric, settings)
        gaps = [g for _, _, spot_gaps in spots for g in spot_gaps]
        away = [abs(d) for _, stray, _ in spots for d, _ in stray]
        if not away:
            print(f"{metric}: too few shots from one spot")
            continue
        print(f"{metric}: coverage {len(have) / len(shots):.0%}, noise {median(gaps):.1f}, "
              f"spread {1.4826 * median(away):.1f} degrees, {len(spots)} spots, {len(away)} shots")
    found = find_form_patterns([shots], settings)
    print("\n".join(map(str, found)) or "no pattern clears the bar")
    print(f"false pattern rate: {false_rate(settings):.1%}")


if __name__ == "__main__":
    if len(sys.argv) not in (3, 4):
        sys.exit(__doc__)
    main(*sys.argv[1:])
