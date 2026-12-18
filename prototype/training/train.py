"""Clean the mined labels, build a YOLO dataset and fine-tune the nano model.

usage: python train.py build mined_dir dataset_dir
       python train.py fit dataset_dir base.pt run_dir

The filters below came from looking at sample crops of each source (Dec 17, 2026).
"""

import json
import random
import sys
from pathlib import Path

import cv2
import numpy as np

NO_FLIGHT = {"yt_ss10AxV3OzI"}  # moving camera: every flight label was background
COLOUR_CHECK = {"yt_DehANa3ldzU", "yt_fL3Wv-RTvBM", "yt_gXiYqhqUz6A",
                "yt_eB1xLY3EKGI", "yt_b1JGAGhGX5o"}  # had grey or white false hits
PER_SOURCE = 700


def keep(name, image, box):
    x, y, w, h, origin = box
    if name == "yt_b1JGAGhGX5o" and x > 1840:  # a lamp at the frame edge
        return False
    if origin != "flight":
        return True
    if name in NO_FLIGHT:
        return False
    if name in COLOUR_CHECK:  # balls are redder than they are blue
        r = max(2, int(w / 4))
        patch = image[max(int(y) - r, 0):int(y) + r, max(int(x) - r, 0):int(x) + r]
        blue, _, red = patch.reshape(-1, 3).mean(0) if patch.size else (0, 0, 0)
        return red - blue > 8
    return True


def remove_overlays(image):
    """The screen recording has the app's cyan trail and green circle drawn on it."""
    hsv = cv2.cvtColor(image, cv2.COLOR_BGR2HSV)
    mask = cv2.inRange(hsv, (50, 140, 150), (75, 255, 255)) | cv2.inRange(hsv, (90, 130, 180), (105, 255, 255))
    mask[:250, 1400:] = 0
    return cv2.inpaint(image, cv2.dilate(mask, np.ones((5, 5), np.uint8)), 4, cv2.INPAINT_TELEA)


def merge(boxes):
    """One box per ball; the teacher's box wins over the flight finder's."""
    out = []
    for box in sorted(boxes, key=lambda b: b[4] != "teacher"):
        if all(np.hypot(box[0] - o[0], box[1] - o[1]) > max(box[2], o[2]) * 0.7 for o in out):
            out.append(box)
    return out


def write(root, split, stem, image, boxes, left=0, top=0):
    height, width = image.shape[:2]
    lines = []
    for x, y, w, h, _ in boxes:
        cx, cy = x - left, y - top
        if 0 < cx < width and 0 < cy < height:
            lines.append(f"0 {cx / width:.5f} {cy / height:.5f} {w / width:.5f} {h / height:.5f}")
    cv2.imwrite(str(root / "images" / split / f"{stem}.jpg"), image, [cv2.IMWRITE_JPEG_QUALITY, 90])
    (root / "labels" / split / f"{stem}.txt").write_text("\n".join(lines))


def build(mined, root):
    random.seed(0)
    for kind in ("images", "labels"):
        for split in ("train", "val"):
            (root / kind / split).mkdir(parents=True, exist_ok=True)
    for path in sorted(mined.glob("*.json")):
        name = path.stem
        entries = []
        for frame, entry in sorted(json.loads(path.read_text()).items(), key=lambda e: int(e[0])):
            image = cv2.imread(entry["file"])
            boxes = merge([b for b in entry["boxes"] if keep(name, image, b)])
            if boxes:
                entries.append((int(frame), entry["file"], boxes))
        cut = int(len(entries) * 0.88)  # validation is the last stretch of each video
        picked = [(e, "train") for e in random.sample(entries[:cut], min(cut, PER_SOURCE))]
        picked += [(e, "val") for e in entries[cut:][::max(1, (len(entries) - cut) // 80)]]
        for (frame, file, boxes), split in picked:
            image = cv2.imread(file)
            if name == "trial1":
                image = remove_overlays(image)
            stem = f"{name}_{frame:06d}"
            write(root, split, stem, image, boxes)
            # A second, close view, like the app's crop around the rim.
            x, y = random.choice(boxes)[:2]
            side = random.randint(360, 640)
            left = int(np.clip(x - random.uniform(0.15, 0.85) * side, 0, 1920 - side))
            top = int(np.clip(y - random.uniform(0.15, 0.85) * side, 0, 1080 - side))
            write(root, split, stem + "_crop", image[top:top + side, left:left + side], boxes, left, top)
        print(name, "labelled frames", len(entries), "used", len(picked), flush=True)
    (root / "data.yaml").write_text(
        f"path: {root.resolve()}\ntrain: images/train\nval: images/val\nnames:\n  0: basketball\n")


def fit(root, base, run):
    from ultralytics import YOLO, settings
    settings.update({"sync": False})
    YOLO(base).train(data=str(root / "data.yaml"), imgsz=640, epochs=30, patience=8, batch=32,
                     device="mps", amp=False, plots=False, workers=4, scale=0.6,
                     project=str(run.resolve()), name="ball", exist_ok=True)


if __name__ == "__main__":
    if sys.argv[1] == "build":
        build(Path(sys.argv[2]), Path(sys.argv[3]))
    else:
        fit(Path(sys.argv[2]), sys.argv[3], Path(sys.argv[4]))
