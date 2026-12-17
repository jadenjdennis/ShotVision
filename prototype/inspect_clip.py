"""Report a clip's resolution, frame rate and duration, using frame timestamps."""

import sys

import cv2


def inspect_clip(path):
    video = cv2.VideoCapture(str(path))
    if not video.isOpened():
        raise ValueError(f"cannot open video: {path}")

    timestamps = []  # seconds, one per decoded frame
    width = height = 0
    while True:
        ok, frame = video.read()
        if not ok:
            break
        height, width = frame.shape[:2]
        timestamps.append(video.get(cv2.CAP_PROP_POS_MSEC) / 1000)
    video.release()

    if len(timestamps) < 2:
        raise ValueError(f"fewer than 2 frames: {path}")

    gaps = [later - earlier for earlier, later in zip(timestamps, timestamps[1:])]
    span = timestamps[-1] - timestamps[0]
    return {
        "width": width,
        "height": height,
        "frames": len(timestamps),
        "duration_s": span + span / len(gaps),  # include the last frame
        "average_fps": len(gaps) / span,
        "longest_gap_ms": max(gaps) * 1000,
    }


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("usage: python inspect_clip.py <video>")
    for name, value in inspect_clip(sys.argv[1]).items():
        print(f"{name:15} {value:.2f}" if isinstance(value, float) else f"{name:15} {value}")
