"""Run the pipeline on a clip; write a shot list and an annotated video.

usage: python run_pipeline.py clip.mov calibration.json [--poses poses.json]
       [--weights ball.pt] [--out DIR]
"""

import argparse
import csv
import json
from bisect import bisect_right
from collections import deque
from pathlib import Path

import cv2

from shotvision.config import load_config
from shotvision.detectors import ColorMotionDetector, YoloDetector
from shotvision.pipeline import Calibration, Pipeline
from shotvision.types import Person

OUTPUT_ROOT = Path(__file__).resolve().parents[1] / "data" / "output"  # git-ignored
COLUMNS = ["time", "zone", "result", "confidence", "court_x", "court_y", "near_line"]


def load_poses(path):
    """Poses from tools/extract_poses.swift: {"frames": [{"t", "people"}]}."""
    frames = json.loads(Path(path).read_text())["frames"]
    times = [f["t"] for f in frames]
    people = [[Person(tuple(p["box"]), tuple(map(tuple, p["hands"])),
                      tuple(map(tuple, p["ankles"]))) for p in f["people"]] for f in frames]

    def at(time):
        index = bisect_right(times, time + 1e-3) - 1
        return people[index] if index >= 0 and time - times[index] <= 0.2 else []

    return at


def run(clip, calibration, config, out_dir, detector=None, people_at=None, video_out=True):
    capture = cv2.VideoCapture(str(clip))
    if not capture.isOpened():
        raise ValueError(f"cannot open video: {clip}")
    pipeline = Pipeline(config, calibration)
    detector = detector or ColorMotionDetector(config, calibration.rim.width)
    out_dir = Path(out_dir)
    out_dir.mkdir(parents=True, exist_ok=True)
    writer, shots, trail = None, [], deque(maxlen=20)

    while True:
        ok, frame = capture.read()
        if not ok:
            break
        time = capture.get(cv2.CAP_PROP_POS_MSEC) / 1000
        people = people_at(time) if people_at else []
        ball, shot = pipeline.process(time, detector.detect(frame), people)
        if shot:
            shots.append(shot)
        if not video_out:
            continue
        if writer is None:
            fps = capture.get(cv2.CAP_PROP_FPS) or 30
            writer = cv2.VideoWriter(str(out_dir / "annotated.mp4"),
                                     cv2.VideoWriter_fourcc(*"mp4v"), fps,
                                     (frame.shape[1], frame.shape[0]))
        draw(frame, calibration, ball, trail, shots)
        writer.write(frame)

    capture.release()
    if writer:
        writer.release()
    write_shots(out_dir / "shots.csv", shots)
    return shots


def draw(frame, calibration, ball, trail, shots):
    point = lambda p: (int(p[0]), int(p[1]))
    cv2.line(frame, point(calibration.rim.left), point(calibration.rim.right), (0, 255, 255), 2)
    trail.append(point((ball.x, ball.y)) if ball else None)
    for age, position in enumerate(trail):
        if position:
            cv2.circle(frame, position, 2 + age // 5, (255, 200, 0), -1)
    if ball:
        cv2.circle(frame, point((ball.x, ball.y)), int(ball.radius), (0, 255, 0), 2)
    makes = sum(s.result == "make" for s in shots)
    text = f"{makes}/{len(shots)}"
    if shots:
        text += f"  last: {shots[-1].result} {shots[-1].zone}"
    cv2.putText(frame, text, (20, 40), cv2.FONT_HERSHEY_SIMPLEX, 1, (255, 255, 255), 2)


def write_shots(path, shots):
    with open(path, "w", newline="") as handle:
        writer = csv.writer(handle)
        writer.writerow(COLUMNS)
        for s in shots:
            x, y = s.court_point or ("", "")
            writer.writerow([f"{s.release_time:.3f}", s.zone, s.result, s.confidence,
                             x, y, int(s.near_line)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("clip")
    parser.add_argument("calibration")
    parser.add_argument("--poses")
    parser.add_argument("--weights")
    parser.add_argument("--out")
    args = parser.parse_args()
    config = load_config()
    calibration = Calibration.from_dict(json.loads(Path(args.calibration).read_text()))
    out_dir = Path(args.out) if args.out else OUTPUT_ROOT / Path(args.clip).stem
    shots = run(args.clip, calibration, config, out_dir,
                detector=YoloDetector(config, args.weights, calibration.rim) if args.weights else None,
                people_at=load_poses(args.poses) if args.poses else None)
    print(f"{len(shots)} shots written to {out_dir}")


if __name__ == "__main__":
    main()
