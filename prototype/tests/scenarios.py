"""Synthetic ball paths around a rim at (500, 200)-(580, 200). Width 80 px."""

PAINT = [(300, 560), (700, 560), (640, 420), (360, 420)]
RIM_LEFT, RIM_RIGHT = (500, 200), (580, 200)


def parabola(start, peak_y, end, duration, t):
    """Point at time t on a flight from start to end whose apex is peak_y."""
    (x0, y0), (x1, y1) = start, end
    s = t / duration
    # y(s) = y0 + b*s + c*s^2 with y(1) = y1 and minimum peak_y
    rise, drop = y0 - peak_y, y1 - peak_y
    k = rise**0.5 / (rise**0.5 + drop**0.5)
    c = rise / k**2
    return (x0 + (x1 - x0) * s, peak_y + c * (s - k) ** 2)


# name: (list of (start, peak_y, end, seconds) legs, expected results)
SCENARIOS = {
    "swish": ([((200, 450), 60, (585, 330), 1.3)], ["make"]),
    "short": ([((200, 450), 60, (462, 380), 1.3)], ["miss"]),
    "long": ([((200, 450), 60, (660, 380), 1.3)], ["miss"]),
    "rim_out": ([((200, 450), 60, (505, 195), 1.1), ((505, 195), 130, (400, 420), 0.8)], ["miss"]),
    "rim_then_in": ([((200, 450), 60, (505, 195), 1.1), ((505, 195), 140, (542, 330), 0.8)], ["make"]),
    "pass_below_rim": ([((200, 450), 300, (800, 450), 1.0)], []),
}


def sample(legs, fps, start_time=1.0):
    """(time, position or None) with a second of nothing before and after."""
    total = sum(leg[3] for leg in legs)
    frames = []
    for i in range(int((start_time + total + 2.0) * fps)):
        time = i / fps
        t, position = time - start_time, None
        if t >= 0:
            for start, peak, end, seconds in legs:
                if t <= seconds:
                    position = parabola(start, peak, end, seconds, t)
                    break
                t -= seconds
        frames.append((time, position))
    return frames
