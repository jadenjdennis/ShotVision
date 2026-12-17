import cv2
import numpy as np
import pytest

from inspect_clip import inspect_clip


def test_reports_size_rate_and_duration(tmp_path):
    path = tmp_path / "clip.mp4"
    writer = cv2.VideoWriter(str(path), cv2.VideoWriter_fourcc(*"mp4v"), 60, (320, 240))
    for _ in range(120):
        writer.write(np.zeros((240, 320, 3), dtype=np.uint8))
    writer.release()

    info = inspect_clip(path)

    assert (info["width"], info["height"], info["frames"]) == (320, 240, 120)
    assert info["average_fps"] == pytest.approx(60, abs=0.5)
    assert info["duration_s"] == pytest.approx(2.0, abs=0.05)


def test_rejects_missing_file(tmp_path):
    with pytest.raises(ValueError):
        inspect_clip(tmp_path / "missing.mov")
