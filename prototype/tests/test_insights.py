import random

from shotvision.config import load_config
from shotvision.insights import SavedShot, find_patterns, side

SETTINGS = load_config()["insights"]
LEFT, CENTER, RIGHT = (-18, 12), (0, 22), (18, 12)


def shots(zone, spot, results, start=0.0, gap=20.0):
    return [SavedShot(start + i * gap, zone, bool(r), *spot) for i, r in enumerate(results)]


def rate(makes, attempts):
    """Makes spread evenly, so order adds no pattern of its own."""
    return [(i * makes) // attempts != ((i + 1) * makes) // attempts for i in range(attempts)]


def kinds(patterns):
    return {(p.kind, p.subject) for p in patterns}


def test_sides_are_seen_facing_the_hoop():
    assert [side(SavedShot(0, "3pt", True, *p), SETTINGS) for p in (LEFT, CENTER, RIGHT)] \
        == ["left", "center", "right"]
    assert side(SavedShot(0, "layup", True, 3, 1), SETTINGS) is None
    assert side(SavedShot(0, "3pt", True), SETTINGS) is None


def test_cold_spot_is_found_and_is_negative():
    session = shots("3pt", LEFT, rate(2, 20)) + shots("3pt", RIGHT, rate(10, 20), start=400)
    found = {p.subject: p for p in find_patterns([session], SETTINGS) if p.kind == "spot"}
    assert found["3pt left"].z < 0 < found["3pt right"].z
    assert (found["3pt left"].makes, found["3pt left"].attempts) == (2, 20)


def test_few_attempts_say_nothing():
    session = shots("3pt", LEFT, [0] * 5) + shots("3pt", RIGHT, rate(10, 20), start=400)
    assert ("spot", "3pt left") not in kinds(find_patterns([session], SETTINGS))


def test_more_threes_late_is_not_fatigue():
    # Every zone holds steady; only the mix changes.
    session = (shots("layup", (1, 1), rate(32, 40)) + shots("3pt", CENTER, rate(3, 10), start=800)
               + shots("3pt", CENTER, rate(9, 30), start=1000))
    assert "late" not in {p.kind for p in find_patterns([session], SETTINGS)}


def test_real_late_drop_is_found():
    session = shots("midrange", CENTER, rate(24, 40) + rate(3, 20))
    late = next(p for p in find_patterns([session], SETTINGS) if p.kind == "late")
    assert late.z < 0


def test_quick_shots():
    pairs, time = [], 0.0
    for i in range(20):  # a set shot that usually goes in, then a rushed one that does not
        pairs += [SavedShot(time, "midrange", i % 4 != 0, 0, 12),
                  SavedShot(time + 3, "midrange", i % 5 == 0, 0, 12)]
        time += 30
    quick = next(p for p in find_patterns([pairs], SETTINGS) if p.kind == "quick")
    assert quick.z < 0 and quick.attempts == 20


def test_double_counted_shots_are_left_out():
    # Every shot is followed by a phantom miss half a second later.
    real = shots("midrange", CENTER, rate(20, 40))
    phantom = [SavedShot(s.time + 0.5, "midrange", False, *CENTER) for s in real[:15]]
    assert find_patterns([real + phantom], SETTINGS) == find_patterns([real[15:]], SETTINGS)


def test_change_needs_an_earlier_session():
    old, new = shots("midrange", CENTER, rate(8, 30)), shots("midrange", CENTER, rate(22, 30))
    assert "change" not in {p.kind for p in find_patterns([new], SETTINGS)}
    change = next(p for p in find_patterns([old, new], SETTINGS) if p.kind == "change")
    assert change.z > 0


def test_neglected_zone():
    session = shots("3pt", CENTER, rate(12, 40))
    assert {("balance", "layup"), ("balance", "midrange")} <= kinds(find_patterns([session], SETTINGS))


def test_no_shots():
    assert find_patterns([], SETTINGS) == find_patterns([[]], SETTINGS) == []


def test_steady_player_rarely_gets_a_false_pattern():
    """A player with no real pattern: how often does luck alone produce each claim?"""
    rng = random.Random(1)
    rates = {"layup": 0.7, "midrange": 0.45, "3pt": 0.33}
    trials, claims = 400, 0
    for _ in range(trials):
        sessions = []
        for _ in range(3):
            zones = [rng.choice(list(rates)) for _ in range(50)]
            sessions.append([SavedShot(i * rng.uniform(5, 20), z, rng.random() < rates[z],
                                       *rng.choice((LEFT, CENTER, RIGHT))) for i, z in enumerate(zones)])
        claims += len([p for p in find_patterns(sessions, SETTINGS) if p.kind != "balance"])
    # Nine comparisons are made each time, so a looser threshold would mislead most players.
    assert claims / trials < 0.35
