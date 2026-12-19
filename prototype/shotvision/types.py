"""Plain data passed between pipeline stages. Image y grows downward."""

from dataclasses import dataclass, field


@dataclass(frozen=True)
class Detection:
    x: float
    y: float
    radius: float
    confidence: float


@dataclass(frozen=True)
class Person:
    box: tuple  # (left, top, right, bottom) in pixels
    hands: tuple = ()  # wrist points, may be empty
    ankles: tuple = ()  # ankle points, may be empty


@dataclass(frozen=True)
class Rim:
    left: tuple
    right: tuple

    @property
    def center(self):
        return ((self.left[0] + self.right[0]) / 2, (self.left[1] + self.right[1]) / 2)

    @property
    def width(self):
        return abs(self.right[0] - self.left[0])


@dataclass
class Shot:
    release_time: float
    resolved_time: float
    result: str  # "make" or "miss"
    confidence: float
    feet: tuple = None  # image pixels
    court_point: tuple = None  # feet
    zone: str = "unknown"
    near_line: bool = False
    trail: list = field(default_factory=list)
