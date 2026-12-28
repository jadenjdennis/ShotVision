import json

from make_fixtures import OUTPUT, build, build_insights


def test_swift_fixtures_are_current():
    assert json.loads(OUTPUT.read_text()) == json.loads(json.dumps(build())), \
        "run prototype/make_fixtures.py"


def test_swift_insight_fixtures_are_current():
    saved = json.loads(OUTPUT.with_name("insights.json").read_text())
    assert saved == json.loads(json.dumps(build_insights())), "run prototype/make_fixtures.py"
