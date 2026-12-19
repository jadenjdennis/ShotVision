"""Shared thresholds. The iOS app bundles the same config/pipeline.json."""

import json
from pathlib import Path

CONFIG_PATH = Path(__file__).resolve().parents[2] / "config" / "pipeline.json"


def load_config(path=CONFIG_PATH):
    with open(path) as handle:
        return json.load(handle)
