"""Auto-label basketballs in local videos (no human labels).

Two independent sources per video:
  teacher  a large COCO model's "sports ball" boxes, run on sampled frames
  flight   small moving blobs that follow a gravity arc (finds balls in the air)

usage: python mine.py sources.json teacher.pt out_dir
sources.json: [{"name", "path", "crop": [x0, x1] | null, "skip": [[from_s, to_s], ...]}]
Every frame is scaled to 1920x1080 first. "skip" ranges are never read (held out).
Writes out_dir/<name>/*.jpg and out_dir/<name>.json.
"""

import json
import sys
from pathlib import Path

import cv2
import numpy as np
from ultralytics import YOLO

BALL = 32  # COCO "sports ball"
HALF = (960, 540)


def prepare(frame, crop):
    if crop:
        frame = frame[:, crop[0]:crop[1]]
    return cv2.resize(frame, (1920, 1080))


def blobs(before, frame, after):
    """Compact things that differ from both neighbouring frames, in half-scale pixels."""
    moved = cv2.min(cv2.absdiff(frame, before), cv2.absdiff(frame, after))
    mask = cv2.dilate((moved > 18).astype(np.uint8), np.ones((3, 3), np.uint8))
    count, _, stats, centres = cv2.connectedComponentsWithStats(mask)
    found = []
    for k in range(1, count):
        _, _, w, h, area = stats[k]
        if 20 <= area <= 1600 and 0.6 <= w / h <= 1.7 and area / (w * h) >= 0.55:
            found.append((float(centres[k][0]), float(centres[k][1]), (w + h) / 2 - 2))
    return found if len(found) < 60 else []  # many blobs means the camera moved


def arcs(frames):
    """Chains of blobs that fit x linear and y quadratic in time. frames: [(index, blobs)]."""
    used, tracks = set(), []
    for start in range(len(frames) - 8):
        for i, first in enumerate(frames[start][1]):
            for j, second in enumerate(frames[start + 1][1]):
                if (start, i) in used or (start + 1, j) in used:
                    continue
                if not 3 <= np.hypot(second[0] - first[0], second[1] - first[1]) <= 45:
                    continue
                chain, missed = [(start, i, first), (start + 1, j, second)], 0
                for step in range(start + 2, min(start + 90, len(frames))):
                    tail = chain[-6:]
                    t = np.array([c[0] for c in tail])
                    degree = 2 if len(tail) >= 4 else 1
                    px = np.polyval(np.polyfit(t, [c[2][0] for c in tail], 1), step)
                    py = np.polyval(np.polyfit(t, [c[2][1] for c in tail], degree), step)
                    near = [(np.hypot(b[0] - px, b[1] - py), k, b)
                            for k, b in enumerate(frames[step][1])]
                    best = min(near, default=None)
                    if best and best[0] <= 7 + 3 * missed:
                        chain.append((step, best[1], best[2]))
                        missed = 0
                    else:
                        missed += 1
                        if missed > 2:
                            break
                if is_flight(chain):
                    used.update((c[0], c[1]) for c in chain)
                    tracks.append(chain)
    return tracks


def is_flight(chain):
    if len(chain) < 9:
        return False
    t = np.array([c[0] for c in chain], float)
    x = np.array([c[2][0] for c in chain])
    y = np.array([c[2][1] for c in chain])
    size = np.array([c[2][2] for c in chain])
    fx, fy = np.polyfit(t, x, 1), np.polyfit(t, y, 2)
    error = np.hypot(np.polyval(fx, t) - x, np.polyval(fy, t) - y)
    return (np.sqrt(np.mean(error**2)) < 2.5
            and 0.04 < fy[0] < 1.2  # curves downward, like gravity at 30 steps a second
            and np.ptp(y) > 35
            and np.std(size) / np.mean(size) < 0.35)


def mine(source, teacher, out):
    name = source["name"]
    capture = cv2.VideoCapture(source["path"])
    fps = capture.get(cv2.CAP_PROP_FPS)
    step = max(1, round(fps / 30))
    images = out / name
    images.mkdir(parents=True, exist_ok=True)
    labels = {}
    window, chunk, index, sample = [], [], -1, -1

    def save(frame_id, frame, box, origin):
        entry = labels.setdefault(frame_id, {"boxes": []})
        path = images / f"{frame_id:06d}.jpg"
        if "file" not in entry:
            cv2.imwrite(str(path), frame, [cv2.IMWRITE_JPEG_QUALITY, 92])
            entry["file"] = str(path)
        entry["boxes"].append([*box, origin])

    def flush():
        positions = [(k, c[2]) for k, c in enumerate(chunk)]
        for track in arcs(positions):
            size = float(np.median([c[2][2] for c in track])) * 2
            for position, _, blob in track[::2]:
                frame_id, packed, _ = chunk[position]
                frame = cv2.imdecode(packed, cv2.IMREAD_COLOR)
                save(frame_id, frame, [blob[0] * 2, blob[1] * 2, size, size], "flight")
        chunk.clear()

    while capture.grab():
        index += 1
        if index % step:
            continue
        time = index / fps
        if any(a <= time < b for a, b in source.get("skip", [])):
            flush()
            window.clear()
            continue
        frame = prepare(capture.retrieve()[1], source.get("crop"))
        sample += 1
        gray = cv2.resize(cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY), HALF, interpolation=cv2.INTER_AREA)
        window.append((index, frame, gray))
        if len(window) == 3:
            frame_id, middle, _ = window[1]
            found = blobs(window[0][2], window[1][2], window[2][2])
            packed = cv2.imencode(".jpg", middle, [cv2.IMWRITE_JPEG_QUALITY, 95])[1]
            chunk.append((frame_id, packed, found))
            window.pop(0)
            if len(chunk) == 300:
                flush()
        if sample % 15 == 0:  # teacher, twice a second
            result = teacher.predict(frame, imgsz=1280, conf=0.2, classes=[BALL], verbose=False)[0]
            for box in result.boxes:
                left, top, right, bottom = box.xyxy[0].tolist()
                save(index, frame, [(left + right) / 2, (top + bottom) / 2,
                                    right - left, bottom - top], "teacher")
    flush()
    (out / f"{name}.json").write_text(json.dumps(labels))
    boxes = [b for entry in labels.values() for b in entry["boxes"]]
    print(name, "images", len(labels),
          "teacher", sum(b[4] == "teacher" for b in boxes),
          "flight", sum(b[4] == "flight" for b in boxes), flush=True)


def main():
    sources, weights, out = json.loads(Path(sys.argv[1]).read_text()), sys.argv[2], Path(sys.argv[3])
    teacher = YOLO(weights)
    for source in sources:
        if not (out / f"{source['name']}.json").exists():
            mine(source, teacher, out)


if __name__ == "__main__":
    main()
