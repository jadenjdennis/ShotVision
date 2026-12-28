"""How far can the form measurements be trusted on a real session?

usage: python check_form.py shots.csv joints.json calibration.json

There is no ground truth for joint angles, so this checks what can be checked:
coverage   how often each number could be measured at all
noise      the same shot measured twice, from odd and from even frames; how much they differ
spread     how much the number varies between shots; a habit is only visible if spread >> noise
"""

import csv
import json
import sys
from statistics import median

from shotvision.form import AFTER_S, BEFORE_S, measure
from shotvision.pipeline import Calibration

import cv2
import numpy as np

METRICS = ("elbow_bend", "elbow_release", "knee_bend", "release_height")


def to_image(calibration, x, y):
    from shotvision.court import paint_corners
    court = np.float32(paint_corners(calibration.court_type))
    matrix = cv2.getPerspectiveTransform(court, np.float32(calibration.paint))
    return tuple(cv2.perspectiveTransform(np.float32([[[x, y]]]), matrix)[0][0])


def spread(values):
    middle = median(values)
    return 1.4826 * median(abs(v - middle) for v in values)  # a standard deviation outliers cannot inflate


def main(shots_path, joints_path, calibration_path):
    calibration = Calibration.from_dict(json.load(open(calibration_path)))
    frames = [(f["t"], f["people"]) for f in json.load(open(joints_path))["frames"]]
    shots = [s for s in csv.DictReader(open(shots_path))]
    placed = [s for s in shots if s["court_x"]]
    results = []
    for shot in placed:
        t = float(shot["time"])
        window = [f for f in frames if t - BEFORE_S <= f[0] <= t + AFTER_S]
        feet = to_image(calibration, float(shot["court_x"]), float(shot["court_y"]))
        results.append([measure(part, feet, t) for part in (window, window[::2], window[1::2])])
    print(f"{len(shots)} shots, {len(placed)} with a known shooter")
    print(f"{'':16}{'coverage':>9}{'middle':>9}{'noise':>8}{'spread':>8}")
    for name in METRICS:
        whole = [getattr(r[0], name) for r in results if r[0] and getattr(r[0], name) is not None]
        pairs = [(getattr(r[1], name), getattr(r[2], name)) for r in results if r[1] and r[2]]
        gaps = [a - b for a, b in pairs if a is not None and b is not None]
        if len(whole) < 3 or len(gaps) < 3:
            print(f"{name:16}{len(whole):>6}/{len(placed)}  too few to judge")
            continue
        noise = 1.4826 * median(abs(g) for g in gaps) / 2 ** 0.5
        print(f"{name:16}{len(whole) / len(placed):>9.0%}{median(whole):>9.2f}{noise:>8.2f}{spread(whole):>8.2f}")


if __name__ == "__main__":
    if len(sys.argv) != 4:
        sys.exit(__doc__)
    main(*sys.argv[1:])
