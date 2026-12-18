"""Score app shots against hand-logged ground truth (PRD metrics).

usage: python evaluate.py truth.csv shots.csv [truth2.csv shots2.csv ...]
Both files need columns: time, zone, result. Time is seconds or m:ss.
"""

import csv
import sys

from shotvision.config import load_config

ZONES = {"3pt", "midrange", "layup"}
RESULTS = {"make", "miss"}


def parse_time(text):
    seconds = 0.0
    for part in str(text).strip().split(":"):
        seconds = seconds * 60 + float(part)
    return seconds


def read_shots(path, strict=True):
    shots = []
    with open(path, newline="") as handle:
        for line, row in enumerate(csv.DictReader(handle), start=2):
            zone = row["zone"].strip().lower()
            result = row["result"].strip().lower()
            if result not in RESULTS or (strict and zone not in ZONES):
                raise ValueError(f"{path}:{line}: bad zone or result: {zone!r}, {result!r}")
            shots.append({"time": parse_time(row["time"]), "zone": zone, "result": result})
    return sorted(shots, key=lambda s: s["time"])


def match(truth, found, window):
    """Pairs in time order: as many as possible, then least total time error."""
    best = [[(0, 0.0, [])] * (len(found) + 1) for _ in range(len(truth) + 1)]
    for i, real in enumerate(truth, start=1):
        for j, guess in enumerate(found, start=1):
            options = [best[i - 1][j], best[i][j - 1]]
            error = abs(real["time"] - guess["time"])
            if error <= window:
                count, total, pairs = best[i - 1][j - 1]
                options.append((count + 1, total - error, pairs + [(real, guess)]))
            best[i][j] = max(options, key=lambda o: (o[0], o[1]))
    return best[-1][-1][2]


def score(sessions, config):
    """sessions: list of (truth, found). Counts are pooled across sessions."""
    real = detected = results = zones = false = 0
    for truth, found in sessions:
        pairs = match(truth, found, config["eval"]["match_window_s"])
        real += len(truth)
        detected += len(pairs)
        false += len(found) - len(pairs)
        results += sum(a["result"] == b["result"] for a, b in pairs)
        zones += sum(a["zone"] == b["zone"] for a, b in pairs)
    ratio = lambda part, whole: part / whole if whole else None
    return {
        "real_shots": real,
        "detected": detected,
        "false_shots": false,
        "recall": ratio(detected, real),
        "precision": ratio(detected, detected + false),
        "make_miss_accuracy": ratio(results, detected),
        "zone_accuracy": ratio(zones, detected),
        "false_per_100": ratio(false * 100, real),
    }


def gates(metrics, config):
    gate, limit = config["eval"]["gate"], config["eval"]["max_false_per_100"]
    passed = {name: metrics[name] is not None and metrics[name] >= gate
              for name in ("recall", "make_miss_accuracy", "zone_accuracy")}
    value = metrics["false_per_100"]
    passed["false_per_100"] = value is not None and value <= limit
    return passed


def main(args):
    if not args or len(args) % 2:
        sys.exit(__doc__)
    config = load_config()
    sessions = [(read_shots(t), read_shots(f, strict=False))
                for t, f in zip(args[::2], args[1::2])]
    metrics = score(sessions, config)
    passed = gates(metrics, config)
    for name, value in metrics.items():
        text = "n/a" if value is None else f"{value:.3f}" if isinstance(value, float) else value
        verdict = "" if name not in passed else ("  PASS" if passed[name] else "  FAIL")
        print(f"{name:20} {text}{verdict}")


if __name__ == "__main__":
    main(sys.argv[1:])
