import pytest

from evaluate import gates, match, parse_time, read_shots, score
from shotvision.config import load_config


def shot(time, result="make", zone="midrange"):
    return {"time": time, "result": result, "zone": zone}


def test_parse_time():
    assert parse_time("75.5") == parse_time("1:15.5") == 75.5


def test_matching_is_one_to_one_and_maximal():
    truth = [shot(10.0), shot(11.0)]
    found = [shot(10.9), shot(12.0)]
    assert len(match(truth, found, 1.5)) == 2


def test_metrics():
    truth = [shot(1), shot(5, "miss"), shot(9, zone="3pt"), shot(13)]
    found = [shot(1.2), shot(5.1, "make"), shot(9, zone="midrange"), shot(30)]
    metrics = score([(truth, found)], load_config())
    assert metrics["recall"] == 0.75
    assert metrics["make_miss_accuracy"] == pytest.approx(2 / 3)
    assert metrics["zone_accuracy"] == pytest.approx(2 / 3)
    assert metrics["false_per_100"] == 25
    assert not any(gates(metrics, load_config()).values())


def test_empty_is_not_a_pass():
    metrics = score([([], [])], load_config())
    assert metrics["recall"] is None
    assert not any(gates(metrics, load_config()).values())


def test_bad_label_is_rejected(tmp_path):
    path = tmp_path / "truth.csv"
    path.write_text("time,zone,result\n1,corner,make\n")
    with pytest.raises(ValueError):
        read_shots(path)
