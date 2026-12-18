"""Tap the paint corners and rim edges on a clip's first frame.

usage: python calibrate.py clip.mov {high_school,college,nba} out.json
Keys: u undo, s save (after six taps), q quit.
"""

import json
import math
import sys
from pathlib import Path

import cv2
import numpy as np

from shotvision.config import load_config
from shotvision.court import (COURTS, PAINT_CORNER_NAMES, RIM_FROM_BASELINE_FT,
                              project)
from shotvision.pipeline import Calibration
from shotvision.snap import snap

NAMES = [f"paint: {n}" for n in PAINT_CORNER_NAMES] + ["rim: left edge", "rim: right edge"]
# The two "baseline" corners may be wherever the lane lines stop, e.g. at a kerb.


def arc_points(court_type):
    """Points along the three-point line, in court feet."""
    court = COURTS[court_type]
    points = []
    for degrees in range(-100, 101, 2):
        a = math.radians(degrees)
        x, y = court.arc_radius * math.sin(a), court.arc_radius * math.cos(a)
        x = max(-court.corner_x, min(court.corner_x, x))
        if y >= -RIM_FROM_BASELINE_FT:
            points.append((x, y))
    return points


def main(clip, court_type, output):
    capture = cv2.VideoCapture(clip)
    ok, frame = capture.read()
    capture.release()
    if not ok:
        sys.exit(f"cannot read {clip}")
    taps = []
    settings = load_config()["snap"]
    fitted_taps, fitted = None, None
    cv2.namedWindow("calibrate")
    cv2.setMouseCallback(
        "calibrate",
        lambda event, x, y, *_: taps.append((x, y))
        if event == cv2.EVENT_LBUTTONDOWN and len(taps) < 6 else None)
    while True:
        view = frame.copy()
        for x, y in taps:
            cv2.drawMarker(view, (x, y), (0, 255, 255), cv2.MARKER_CROSS, 16, 1)
        prompt = NAMES[len(taps)] if len(taps) < 6 else "check the arc, then press s"
        cv2.putText(view, prompt, (20, 40), cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 255, 255), 2)
        data = None
        if len(taps) == 6:
            if fitted_taps != taps:
                fitted_taps = list(taps)
                fitted = snap(frame, court_type, taps[:4], taps[4:], settings)
                if fitted:
                    print("snapped to paint" if fitted["snapped"] else "no paint match; fitted from taps",
                          f"(lane lines end {fitted['lane_end_ft']:.1f} ft from the free-throw line)")
            paint = fitted["paint"] if fitted else taps[:4]
            data = {"court_type": court_type, "paint": paint,
                    "rim_left": taps[4], "rim_right": taps[5]}
            try:
                to_image = np.linalg.inv(Calibration.from_dict(data).to_court)
                line = np.array([project(to_image, p) for p in arc_points(court_type)], np.int32)
                cv2.polylines(view, [line], False, (0, 255, 0), 2)
            except ValueError as error:
                data = None
                cv2.putText(view, str(error), (20, 80), cv2.FONT_HERSHEY_SIMPLEX, 0.7, (0, 0, 255), 2)
        cv2.imshow("calibrate", view)
        key = cv2.waitKey(30) & 0xFF
        if key == ord("u") and taps:
            taps.pop()
        elif key == ord("s") and data:
            Path(output).parent.mkdir(parents=True, exist_ok=True)
            Path(output).write_text(json.dumps(data, indent=2))
            print(f"saved {output}")
            break
        elif key == ord("q"):
            break
    cv2.destroyAllWindows()


if __name__ == "__main__":
    if len(sys.argv) != 4 or sys.argv[2] not in COURTS:
        sys.exit(__doc__)
    main(*sys.argv[1:])
