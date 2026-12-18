"""Detection results -> tracker -> shot engine -> zone."""

from .court import classify_zone, distance_to_three_line, homography, paint_corners, project
from .shots import ShotEngine
from .tracker import BallTracker
from .types import Rim


class Calibration:
    def __init__(self, court_type, paint, rim_left, rim_right):
        self.court_type = court_type
        self.paint = [tuple(p) for p in paint]
        self.rim = Rim(*sorted([tuple(rim_left), tuple(rim_right)]))
        if self.rim.width < 4:
            raise ValueError("rim edges are too close together")
        self.to_court = homography(self.paint, paint_corners(court_type))

    @classmethod
    def from_dict(cls, data):
        return cls(data["court_type"], data["paint"], data["rim_left"], data["rim_right"])


class Pipeline:
    def __init__(self, config, calibration):
        self.config = config
        self.calibration = calibration
        self.tracker = BallTracker(config, calibration.rim.width)
        self.engine = ShotEngine(config, calibration.rim)

    def process(self, time, detections, people=()):
        """Return (ball detection or None, resolved Shot or None)."""
        ball = self.tracker.update(time, detections)
        shot = self.engine.update(time, (ball.x, ball.y) if ball else None, people)
        if shot and shot.feet:
            self._locate(shot)
        return ball, shot

    def _locate(self, shot):
        court = self.config["court"]
        shot.court_point = project(self.calibration.to_court, shot.feet)
        shot.zone = classify_zone(
            self.calibration.court_type, shot.court_point, court["layup_radius_ft"])
        shot.near_line = distance_to_three_line(
            self.calibration.court_type, shot.court_point) <= court["line_flag_ft"]
