"""What a player's saved shots say about how they play.

Every pattern compares a group of shots with what the player's other shots from the same
zones predict. Without that, a session with more threes would look like a slump.
Ported to ios/ShotTracker/Store/Patterns.swift. Change this file first.
"""

import math
from dataclasses import dataclass

ZONES = ("layup", "midrange", "3pt")


@dataclass(frozen=True)
class SavedShot:
    time: float  # seconds into the session
    zone: str
    made: bool
    x: float = None  # court feet, None when the shooter was not found
    y: float = None


@dataclass(frozen=True)
class Pattern:
    kind: str  # "spot", "late", "quick", "change" or "balance"
    subject: str  # zone, or zone and side; empty when it covers all shots
    makes: int
    attempts: int
    expected: float  # makes the player's other shots predict
    z: float  # noise units; negative is worse than usual

    @property
    def strength(self):
        return abs(self.z)


def side(shot, settings):
    """left, right or center as seen facing the hoop. None near the rim or if unknown."""
    if shot.x is None or shot.y is None or shot.zone not in ("midrange", "3pt"):
        return None
    angle = math.degrees(math.atan2(shot.x, shot.y))  # 0 is straight in front of the rim
    if abs(angle) <= settings["side_angle_deg"]:
        return "center"
    return "right" if angle > 0 else "left"


def compare(kind, subject, group, others, settings):
    """The group against the player's other shots, zone by zone. None if it could be noise."""
    makes = attempts = 0
    expected = variance = 0.0
    for zone in ZONES:
        mine = [s for s in group if s.zone == zone]
        rest = [s for s in others if s.zone == zone]
        if not mine or len(rest) < settings["min_attempts"]:
            continue  # nothing reliable to compare this zone with
        rate = (sum(s.made for s in rest) + 1) / (len(rest) + 2)
        n = len(mine)
        makes += sum(s.made for s in mine)
        attempts += n
        expected += n * rate
        # Luck in the group, plus not knowing the usual rate exactly.
        variance += rate * (1 - rate) * (n + n * n / len(rest))
    if attempts < settings["min_attempts"]:
        return None
    z = (makes - expected) / math.sqrt(variance)
    if abs(z) < settings["min_z"]:
        return None
    return Pattern(kind, subject, makes, attempts, expected, z)


def without_doubles(session, settings):
    """Two shots this close are one shot counted twice. Which result is right is unknown,
    so neither is used. The totals elsewhere still include both."""
    gap = settings["double_count_s"]
    apart = [b.time - a.time >= gap for a, b in zip(session, session[1:])]
    return [s for s, before, after in zip(session, [True] + apart, apart + [True]) if before and after]


def split(shots, chosen):
    return [s for s, c in zip(shots, chosen) if c], [s for s, c in zip(shots, chosen) if not c]


def find_patterns(sessions, settings):
    """sessions: lists of SavedShot, oldest session first. Strongest pattern first."""
    sessions = [without_doubles(sorted(s, key=lambda shot: shot.time), settings) for s in sessions]
    sessions = [s for s in sessions if s]
    shots = [shot for session in sessions for shot in session]
    found = []

    sides = [side(s, settings) for s in shots]
    for zone in ("midrange", "3pt"):
        for name in ("left", "center", "right"):
            group, rest = split(shots, [s.zone == zone and d == name for s, d in zip(shots, sides)])
            found.append(compare("spot", f"{zone} {name}", group, rest, settings))

    late, quick = [], []
    for session in sessions:
        start = len(session) - int(len(session) * settings["late_fraction"])
        late += [i >= start for i in range(len(session))]
        quick += [i > 0 and session[i].time - session[i - 1].time < settings["quick_gap_s"]
                  for i in range(len(session))]
    found.append(compare("late", "", *split(shots, late), settings))
    found.append(compare("quick", "", *split(shots, quick), settings))

    if len(sessions) > 1:
        before = [shot for session in sessions[:-1] for shot in session]
        found.append(compare("change", "", sessions[-1], before, settings))

    found = sorted((p for p in found if p), key=lambda p: -p.strength)

    # Not a make rate, so it has no noise score and goes last.
    known = [s for s in shots if s.zone in ZONES]
    if len(known) >= settings["balance_min_shots"]:
        for zone in ZONES:
            group = [s for s in known if s.zone == zone]
            if len(group) < settings["balance_share"] * len(known):
                found.append(Pattern("balance", zone, sum(s.made for s in group), len(group), 0.0, 0.0))
    return found
