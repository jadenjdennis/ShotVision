"""Single-ball constant-velocity Kalman tracker driven by timestamps."""

import math

import numpy as np


class BallTracker:
    def __init__(self, config, rim_width):
        self.config = config["tracker"]
        self.rim_width = rim_width
        self.reset()

    def reset(self):
        self.state = None  # x, y, vx, vy
        self.covariance = None
        self.time = None
        self.last_seen = None

    def update(self, time, detections):
        """Return the matched Detection for this frame, or None."""
        if self.state is not None and time - self.last_seen > self.config["max_gap_s"]:
            self.reset()
        if self.state is None:
            if not detections:
                return None
            best = max(detections, key=lambda d: d.confidence)
            self.state = np.array([best.x, best.y, 0.0, 0.0])
            r = self.config["measurement_noise"]
            self.covariance = np.diag([r, r, 1e6, 1e6])
            self.time = self.last_seen = time
            return best

        dt = time - self.time
        self.time = time
        transition = np.eye(4)
        transition[0, 2] = transition[1, 3] = dt
        q = self.config["process_noise"]
        noise = np.zeros((4, 4))
        for p, v in ((0, 2), (1, 3)):
            noise[p, p] = q * dt**4 / 4
            noise[p, v] = noise[v, p] = q * dt**3 / 2
            noise[v, v] = q * dt**2
        self.state = transition @ self.state
        self.covariance = transition @ self.covariance @ transition.T + noise

        # The gate widens with the time since the ball was last seen.
        gate = self.rim_width * (
            self.config["gate_rim_widths"]
            + self.config["gate_speed_rim_widths_per_s"] * (time - self.last_seen)
        )
        best, best_distance = None, gate
        for d in detections:
            distance = math.hypot(d.x - self.state[0], d.y - self.state[1])
            if distance <= best_distance:
                best, best_distance = d, distance
        if best is None:
            return None

        observe = np.eye(2, 4)
        r = np.eye(2) * self.config["measurement_noise"]
        innovation = np.array([best.x, best.y]) - observe @ self.state
        gain = self.covariance @ observe.T @ np.linalg.inv(observe @ self.covariance @ observe.T + r)
        self.state = self.state + gain @ innovation
        self.covariance = (np.eye(4) - gain @ observe) @ self.covariance
        self.last_seen = time
        return best
