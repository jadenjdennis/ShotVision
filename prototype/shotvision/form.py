"""Body form around the release, from 2D pose joints. Not shown in the app until validated.

One camera sees a flat projection, so an angle is only comparable between shots taken from
about the same spot. Nothing here is a true 3D angle.
"""

import math
from dataclasses import dataclass

BEFORE_S = 1.0  # the dip and rise before the release
AFTER_S = 0.25  # the arm finishes extending just after the ball leaves


@dataclass(frozen=True)
class Form:
    side: str  # shooting arm
    elbow_bend: float = None  # smallest elbow angle before the release, degrees
    elbow_release: float = None  # largest elbow angle around the release, degrees
    knee_bend: float = None  # smallest knee angle before the release, degrees
    release_height: float = None  # wrist above shoulder, in torso lengths


def angle(a, b, c):
    """Degrees at b."""
    one, two = math.atan2(a[1] - b[1], a[0] - b[0]), math.atan2(c[1] - b[1], c[0] - b[0])
    turn = abs(math.degrees(one - two)) % 360
    return min(turn, 360 - turn)


def _joint_angle(joints, side, names):
    points = [joints.get(f"{side}_{n}") for n in names]
    return None if None in points else angle(*points)


def _torso(joints):
    sizes = [math.dist(joints[f"{s}_shoulder"], joints[f"{s}_hip"]) for s in ("left", "right")
             if f"{s}_shoulder" in joints and f"{s}_hip" in joints]
    return sum(sizes) / len(sizes) if sizes else None


def _second(values, largest=False):
    """Second most extreme value, so one bad frame cannot set the result."""
    values = sorted((v for v in values if v is not None), reverse=largest)
    return values[1] if len(values) > 2 else None


def follow(frames, feet, release):
    """The same person through the window: nearest feet at the release, then nearest box."""
    def middle(person):
        left, top, right, bottom = person["box"]
        return ((left + right) / 2, (top + bottom) / 2)

    def height(person):
        return person["box"][3] - person["box"][1]

    seen = [(t, people) for t, people in frames if people]
    if not seen:
        return []
    start = min(range(len(seen)), key=lambda i: abs(seen[i][0] - release))

    def foot(person):
        return ((person["box"][0] + person["box"][2]) / 2, person["box"][3])

    chosen = min(seen[start][1], key=lambda p: math.dist(foot(p), feet))
    if math.dist(foot(chosen), feet) > 0.5 * height(chosen):
        return []
    track = [(seen[start][0], chosen)]
    for order in (range(start + 1, len(seen)), range(start - 1, -1, -1)):
        last = chosen
        for i in order:
            person = min(seen[i][1], key=lambda p: math.dist(middle(p), middle(last)))
            if math.dist(middle(person), middle(last)) > 0.4 * height(last):
                continue
            track.append((seen[i][0], person))
            last = person
    return sorted(track, key=lambda item: item[0])


def measure(frames, feet, release):
    """frames: [(time, people)] with "box" and "joints" per person. None if the shooter is lost."""
    window = [(t, p) for t, p in frames if release - BEFORE_S <= t <= release + AFTER_S]
    track = follow(window, feet, release)
    if not track:
        return None
    near = [p["joints"] for t, p in track if abs(t - release) <= AFTER_S]

    def lift(joints, side):
        wrist, shoulder, torso = joints.get(f"{side}_wrist"), joints.get(f"{side}_shoulder"), _torso(joints)
        return (shoulder[1] - wrist[1]) / torso if wrist and shoulder and torso else None

    lifts = {s: _second([lift(j, s) for j in near], largest=True) for s in ("left", "right")}
    known = {s: v for s, v in lifts.items() if v is not None}
    if not known:
        return None
    side = max(known, key=known.get)
    before = [p["joints"] for t, p in track if t <= release]
    arm, leg = ("shoulder", "elbow", "wrist"), ("hip", "knee", "ankle")
    knees = [min((a for a in (_joint_angle(j, s, leg) for s in ("left", "right")) if a is not None),
                 default=None) for j in before]
    return Form(side,
                elbow_bend=_second([_joint_angle(j, side, arm) for j in before]),
                elbow_release=_second([_joint_angle(j, side, arm) for j in near], largest=True),
                knee_bend=_second(knees),
                release_height=known[side])
