import json

from make_fixtures import OUTPUT, build


def test_swift_fixtures_are_current():
    assert json.loads(OUTPUT.read_text()) == json.loads(json.dumps(build())), \
        "run prototype/make_fixtures.py"
