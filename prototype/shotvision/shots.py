"""Shot state machine: idle -> at rim -> resolved -> cooldown.

"Held" and "released" are recovered backwards from the history when an attempt
reaches the rim, so a flight that never gets there (a pass) costs nothing.
Everything is in image pixels, scaled by the tapped rim width, and uses
timestamps only.
"""

import math
from collections import deque

from .types import Shot


class ShotEngine:
    def __init__(self, config, rim):
        self.config = config["shot"]
        self.rim = rim
        self.history = deque()  # (time, ball position or None, people)
        self.attempt = None
        self.blocked_until = -math.inf
        self.armed = True  # false until the ball drops below the rim again

    def update(self, time, ball, people=()):
        """Feed one processed frame. ball is (x, y) or None. Returns a Shot or None."""
        keep = self.config["release_lookback_s"] + self.config["attempt_timeout_s"]
        self.history.append((time, ball, tuple(people)))
        while time - self.history[0][0] > keep:
            self.history.popleft()

        w = self.rim.width
        cx, cy = self.rim.center
        if ball is not None and ball[1] > cy + self.config["resolve_below_rim_widths"] * w:
            if self.attempt is None:
                self.armed = True

        if self.attempt is None:
            if ball is not None and self.armed and time >= self.blocked_until:
                self._maybe_start(time, ball)
            return None
        return self._advance(time, ball)

    def _in_zone(self, ball):
        w = self.rim.width
        cx, cy = self.rim.center
        return (
            abs(ball[0] - cx) <= self.config["zone_half_width_rim_widths"] * w
            and cy - self.config["zone_above_rim_widths"] * w <= ball[1] < cy
        )

    def _maybe_start(self, time, ball):
        if not self._in_zone(ball):
            return
        cy = self.rim.center[1]
        low = cy + self.config["rise_from_below_rim_widths"] * self.rim.width
        rose = any(
            b is not None and b[1] >= low and time - t <= self.config["rise_window_s"]
            for t, b, _ in self.history
        )
        if rose:
            self.attempt = {"start": time, "last": ball, "last_time": time,
                            "crossing": None, "left_net": False, "below": False}

    def _advance(self, time, ball):
        attempt = self.attempt
        w = self.rim.width
        cx, cy = self.rim.center
        if ball is not None:
            px, py = attempt["last"]
            if py < cy <= ball[1]:  # crossed rim height going down
                fraction = (cy - py) / (ball[1] - py)
                attempt["crossing"] = px + fraction * (ball[0] - px)
                attempt["left_net"] = False
            elif ball[1] < cy <= py:  # bounced back up: earlier crossing is void
                attempt["crossing"] = None
            if attempt["crossing"] is not None and ball[1] >= cy:
                if abs(ball[0] - cx) > self.config["net_half_width_rim_widths"] * w:
                    attempt["left_net"] = True
                else:
                    attempt["below"] = True
            attempt["last"], attempt["last_time"] = ball, time
            if ball[1] > cy + self.config["resolve_below_rim_widths"] * w:
                return self._resolve(time)
        if time - attempt["start"] > self.config["attempt_timeout_s"]:
            return self._resolve(time)
        return None

    def _resolve(self, time):
        attempt, self.attempt = self.attempt, None
        self.blocked_until = time + self.config["cooldown_s"]
        cx, cy = self.rim.center
        w = self.rim.width
        self.armed = attempt["last"][1] > cy + self.config["resolve_below_rim_widths"] * w

        crossing = attempt["crossing"]
        half_span = self.config["make_span_fraction"] * w / 2
        made = (
            crossing is not None
            and abs(crossing - cx) <= half_span
            and not attempt["left_net"]
        )
        if made:
            # Lower when the ball was not seen under the rim, or clipped the edge.
            margin = 1 - abs(crossing - cx) / half_span
            confidence = (0.55 + 0.4 * margin) if attempt["below"] else 0.4
        elif crossing is not None:
            off = abs(crossing - cx) / w
            confidence = min(0.95, max(0.5, off))
        else:
            confidence = 0.6  # never seen coming down through rim height

        release_time, feet = self._release(attempt["start"])
        trail = [b for t, b, _ in self.history if b is not None and t >= release_time]
        return Shot(release_time, time, "make" if made else "miss",
                    round(confidence, 3), feet=feet, trail=trail)

    def _release(self, start):
        """Last moment before the rim that someone had the ball, and their feet."""
        w = self.rim.width
        cy = self.rim.center[1]
        limit = self.config["hand_distance_rim_widths"] * w
        frames = [f for f in self.history
                  if f[0] <= start and start - f[0] <= self.config["release_lookback_s"]]
        for time, ball, people in reversed(frames):
            if ball is None or not people:
                continue
            person, distance = min(
                ((p, _reach(p, ball)) for p in people), key=lambda item: item[1])
            if distance <= limit:
                return time, _feet(person)
        # No one near the ball: take the lowest ball position of the rise.
        below = [(t, b) for t, b, _ in frames if b is not None and b[1] > cy]
        if below:
            return max(below, key=lambda item: item[1][1])[0], None
        return start, None


def _reach(person, ball):
    """Distance from the ball to the person's hands, or to their box."""
    if person.hands:
        return min(math.dist(hand, ball) for hand in person.hands)
    left, top, right, bottom = person.box
    return math.hypot(max(left - ball[0], 0, ball[0] - right),
                      max(top - ball[1], 0, ball[1] - bottom))


def _feet(person):
    if person.ankles:
        n = len(person.ankles)
        return (sum(a[0] for a in person.ankles) / n, sum(a[1] for a in person.ankles) / n)
    left, _, right, bottom = person.box
    return ((left + right) / 2, bottom)
