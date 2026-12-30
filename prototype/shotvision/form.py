"""Body form around the release, from Apple's 3D pose joints (tools/extract_poses_3d.swift).

The absolute angles are off (a straight elbow can read 120), and by an amount that depends on
where the camera is. So a shot is only ever compared with the player's other shots from the
same spot, never with a textbook. Ported to ios/ShotTracker/Form. Change this file first.
"""

import math
from dataclasses import dataclass
from statistics import mean, median, variance

METRICS = ("knee", "elbow")


@dataclass(frozen=True)
class Reading:
    value: float  # degrees at the deepest bend before the release
    gap: float  # difference between two readings of this shot, from alternate frames (and crops)


@dataclass(frozen=True)
class FormShot:
    x: float  # court feet
    y: float
    made: bool
    knee: Reading = None
    elbow: Reading = None


@dataclass(frozen=True)
class FormPattern:
    kind: str  # "spot": how much one spot varies; "vary": misses vary against makes; "shift": misses bend against makes
    metric: str
    spot: tuple  # court feet, None when it covers every spot
    mine: float  # degrees from the player's own middle, for the spot or for the misses
    others: float  # the same for the shots it is compared with
    shots: int  # how many shots `mine` is from
    t: float  # noise units; above 0 means more varied, or for "shift" less bend


def angle(a, b, c):
    """Degrees at b, in 3D."""
    u, v = [p - q for p, q in zip(a, b)], [p - q for p, q in zip(c, b)]
    size = math.hypot(*u) * math.hypot(*v)
    if size == 0:
        return None
    return math.degrees(math.acos(max(-1, min(1, sum(p * q for p, q in zip(u, v)) / size))))


def _joint(joints, side, names):
    points = [joints.get(f"{side}_{n}") for n in names]
    return None if None in points else angle(*points)


def _deepest(series):
    """Smallest value after a 5-frame median, so one bad frame cannot set it."""
    known = [v for v in series if v is not None]
    if len(known) < 5:
        return None
    return min(median(known[max(0, i - 2):i + 3]) for i in range(len(known)))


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


def measure(frames, release, hand):
    """frames: [(time, joints)]. Returns {"knee": Reading, "elbow": Reading}, without any it cannot read."""
    before = [joints for time, joints in frames if time <= release + 0.05]

    def knee(joints):
        both = [a for a in (_joint(joints, s, ("hip", "knee", "ankle")) for s in ("left", "right")) if a is not None]
        return mean(both) if both else None

    readings = {}
    for name, series in (("knee", [knee(j) for j in before]),
                         ("elbow", [_joint(j, hand, ("shoulder", "elbow", "wrist")) for j in before])):
        whole, even, odd = _deepest(series), _deepest(series[::2]), _deepest(series[1::2])
        if None not in (whole, even, odd):
            readings[name] = Reading(whole, abs(even - odd))
    return readings


def _near(a, b, settings):
    return math.dist((a.x, a.y), (b.x, b.y)) < settings["spot_ft"]


def _strays(sessions, metric, settings):
    """Per spot: [first shot there, [(degrees from the middle, made)], [gaps]]. The middle is taken within
    one session, because the camera stands somewhere else in the next one."""
    spots = []
    for session in sessions:
        groups = []
        for shot in session:
            reading = getattr(shot, metric)
            if reading is None or reading.gap > settings["max_gap_deg"]:
                continue
            home = next((g for g in groups if _near(g[0], shot, settings)), None)
            if home is None:
                groups.append([shot])
            else:
                home.append(shot)
        for group in groups:
            if len(group) < settings["min_shots"]:
                continue
            readings = [getattr(s, metric) for s in group]
            middle = median(r.value for r in readings)
            gaps = [r.gap for r in readings]
            stray = [(r.value - middle, s.made) for r, s in zip(readings, group)]
            home = next((s for s in spots if _near(s[0], group[0], settings)), None)
            if home is None:
                spots.append([group[0], stray, gaps])
            else:
                home[1].extend(stray)
                home[2].extend(gaps)
    return spots


def _t(a, b):
    """Pooled, not Welch: a small group that happens to agree would otherwise look certain."""
    pooled = ((len(a) - 1) * variance(a) + (len(b) - 1) * variance(b)) / (len(a) + len(b) - 2)
    return (mean(a) - mean(b)) / math.sqrt(pooled * (1 / len(a) + 1 / len(b))) if pooled > 0 else 0.0


def find_form_patterns(sessions, settings):
    """Where the player's own shots differ from each other, strongest first."""
    found = []
    for metric in METRICS:
        spots = _strays(sessions, metric, settings)
        if not spots:
            continue

        def compare(kind, spot, mine, rest, gaps):
            if min(len(mine), len(rest)) < settings["min_shots"]:
                return
            t, a, b = _t(mine, rest), mean(mine), mean(rest)
            # The camera reads some spots worse than others, so the noise is that spot's own.
            size = abs(a - b) if kind == "shift" else max(a, b) / 2
            if abs(t) >= settings["min_t"] and size >= mean(gaps):
                found.append(FormPattern(kind, metric, spot, a, b, len(mine), t))

        for i, (first, stray, gaps) in enumerate(spots):
            rest = [abs(d) for j, (_, other, _) in enumerate(spots) if j != i for d, _ in other]
            compare("spot", (first.x, first.y), [abs(d) for d, _ in stray], rest, gaps)
        every = [s for _, stray, _ in spots for s in stray]
        gaps = [g for _, _, spot_gaps in spots for g in spot_gaps]
        compare("vary", None, [abs(d) for d, made in every if not made], [abs(d) for d, made in every if made], gaps)
        compare("shift", None, [d for d, made in every if not made], [d for d, made in every if made], gaps)
    return sorted(found, key=lambda p: -abs(p.t))
