"""Log ground truth while rewatching a clip.

usage: python label_clip.py clip.mov out.csv
Space pause, a/d back/forward 3 s. At the moment of a shot press the zone
(1 layup, 2 midrange, 3 three) then m (make) or x (miss). u undo, q save+quit.
"""

import csv
import sys
from pathlib import Path

import cv2


def main(clip, output):
    if Path(output).exists():
        sys.exit(f"{output} already exists; pick a new name so labels are not lost")
    capture = cv2.VideoCapture(clip)
    if not capture.isOpened():
        sys.exit(f"cannot open {clip}")
    delay = int(1000 / (capture.get(cv2.CAP_PROP_FPS) or 30))
    rows, zone, stamp, paused, frame = [], None, 0.0, False, None
    zones = {ord("1"): "layup", ord("2"): "midrange", ord("3"): "3pt"}
    while True:
        if not paused or frame is None:
            ok, new = capture.read()
            if ok:
                frame = new
            else:
                paused = True
        if frame is None:
            sys.exit("no frames")
        time = capture.get(cv2.CAP_PROP_POS_MSEC) / 1000
        view = frame.copy()
        status = f"{time:7.1f}s  shots {len(rows)}  zone {zone or '-'}"
        cv2.putText(view, status, (20, 40), cv2.FONT_HERSHEY_SIMPLEX, 1, (0, 255, 255), 2)
        cv2.imshow("label", view)
        key = cv2.waitKey(delay) & 0xFF
        if key == ord("q"):
            break
        if key == ord(" "):
            paused = not paused
        elif key in (ord("a"), ord("d")):
            jump = -3 if key == ord("a") else 3
            capture.set(cv2.CAP_PROP_POS_MSEC, max(time + jump, 0) * 1000)
            frame = None
        elif key in zones:
            zone, stamp = zones[key], time
        elif key in (ord("m"), ord("x")) and zone:
            rows.append([f"{stamp:.2f}", zone, "make" if key == ord("m") else "miss"])
            zone = None
        elif key == ord("u") and rows:
            rows.pop()
    Path(output).parent.mkdir(parents=True, exist_ok=True)
    with open(output, "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(["time", "zone", "result"])
        writer.writerows(sorted(rows, key=lambda r: float(r[0])))
    print(f"saved {len(rows)} shots to {output}")


if __name__ == "__main__":
    if len(sys.argv) != 3:
        sys.exit(__doc__)
    main(*sys.argv[1:])
