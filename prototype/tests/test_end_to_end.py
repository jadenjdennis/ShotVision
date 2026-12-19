"""Synthetic video through the colour detector. Proves wiring, not accuracy."""

import cv2
import numpy as np
import pytest

from evaluate import read_shots, score
from run_pipeline import run
from scenarios import PAINT, RIM_LEFT, RIM_RIGHT, SCENARIOS, sample
from shotvision.config import load_config
from shotvision.pipeline import Calibration

ORANGE = (30, 110, 230)


def test_clip_to_metrics(tmp_path):
    clip = tmp_path / "clip.mp4"
    writer = cv2.VideoWriter(str(clip), cv2.VideoWriter_fourcc(*"mp4v"), 30, (960, 600))
    truth, offset = [], 0.0
    for name in ("swish", "short", "rim_then_in"):
        legs, expected = SCENARIOS[name]
        frames = sample(legs, 30)
        truth.append({"time": offset + 1.0, "result": expected[0], "zone": "unknown"})
        for _, position in frames:
            image = np.full((600, 960, 3), 90, dtype=np.uint8)
            if position:
                cv2.circle(image, (int(position[0]), int(position[1])), 14, ORANGE, -1)
            writer.write(image)
        offset += len(frames) / 30
    writer.release()

    config = load_config()
    run(clip, Calibration("high_school", PAINT, RIM_LEFT, RIM_RIGHT), config, tmp_path / "out")
    metrics = score([(truth, read_shots(tmp_path / "out" / "shots.csv", strict=False))], config)

    assert metrics["recall"] == 1 and metrics["false_shots"] == 0
    assert metrics["make_miss_accuracy"] == 1
    assert (tmp_path / "out" / "annotated.mp4").stat().st_size > 0
