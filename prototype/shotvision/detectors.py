"""Ball detectors. Each has detect(frame) -> list of Detection."""

import math
import os
from pathlib import Path

import cv2
import numpy as np

from .types import Detection


class ColorMotionDetector:
    """Baseline needing no model: orange, round and moving. Not accuracy-proven."""

    def __init__(self, config, rim_width):
        self.config = config["detector"]
        self.min_radius = self.config["min_radius_rim_widths"] * rim_width
        self.max_radius = self.config["max_radius_rim_widths"] * rim_width
        self.previous = None

    def detect(self, frame):
        gray = cv2.cvtColor(frame, cv2.COLOR_BGR2GRAY)
        previous, self.previous = self.previous, gray
        if previous is None:
            return []
        hsv = cv2.cvtColor(frame, cv2.COLOR_BGR2HSV)
        mask = cv2.inRange(hsv, np.array(self.config["hsv_low"]), np.array(self.config["hsv_high"]))
        moving = (cv2.absdiff(gray, previous) > self.config["motion_threshold"]).astype(np.uint8) * 255
        moving = cv2.dilate(moving, np.ones((7, 7), np.uint8))
        mask = cv2.morphologyEx(mask, cv2.MORPH_CLOSE, np.ones((3, 3), np.uint8))
        contours, _ = cv2.findContours(mask, cv2.RETR_EXTERNAL, cv2.CHAIN_APPROX_SIMPLE)
        found = []
        for contour in contours:
            (x, y), radius = cv2.minEnclosingCircle(contour)
            if not self.min_radius <= radius <= self.max_radius:
                continue
            circularity = cv2.contourArea(contour) / (math.pi * radius**2)
            if circularity < self.config["min_circularity"]:
                continue
            box = moving[max(int(y - radius), 0):int(y + radius) + 1,
                         max(int(x - radius), 0):int(x + radius) + 1]
            if box.size == 0 or box.mean() < 0.15 * 255:
                continue
            found.append(Detection(x, y, radius, min(circularity, 1.0)))
        return found


class YoloDetector:
    """Ultralytics weights already on disk. Never downloads."""

    BALL_CLASS_NAMES = {"ball", "basketball", "sports ball"}

    def __init__(self, config, weights, rim=None):
        self.rim = rim  # adds the app's second, close-up pass around the rim
        if not Path(weights).is_file():
            raise FileNotFoundError(f"weights not found (nothing is auto-downloaded): {weights}")
        os.environ.setdefault("YOLO_AUTOINSTALL", "false")  # never fetch packages
        try:
            from ultralytics import YOLO, settings
            settings.update({"sync": False})  # no usage reporting
        except ImportError as error:
            raise ImportError("install ultralytics to use --weights") from error
        self.model = YOLO(str(weights))
        self.confidence = config["detector"]["min_confidence"]

    def detect(self, frame):
        found = self._run(frame, 0, 0)
        if self.rim:
            height, width = frame.shape[:2]
            side = int(min(self.rim.width * 5, height))
            left = int(max(0, min(self.rim.center[0] - side / 2, width - side)))
            top = int(max(0, min(self.rim.center[1] - side / 2, height - side)))
            found += self._run(frame[top:top + side, left:left + side], left, top)
        return found

    def _run(self, image, dx, dy):
        result = self.model.predict(image, imgsz=640, conf=self.confidence, verbose=False)[0]
        found = []
        for box in result.boxes:
            if result.names[int(box.cls)].lower() in self.BALL_CLASS_NAMES:
                left, top, right, bottom = box.xyxy[0].tolist()
                found.append(Detection((left + right) / 2 + dx, (top + bottom) / 2 + dy,
                                       max(right - left, bottom - top) / 2, float(box.conf)))
        return found
