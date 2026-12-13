"""Project the shared offline probe fixture into a portable Rhai module."""

import argparse
import json
from datetime import datetime
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SOURCE = ROOT / "fixtures/probe/scenarios.json"
DESTINATION = ROOT / "scenarios/replay_fixture.rhai"


def render(trace):
    source_time = datetime.fromisoformat(trace["source_epoch_utc"]).timestamp()
    primary = trace["probe_id"]
    cases = "\n".join(
        f"        {json.dumps(name)} => {json.dumps(readings[primary])},"
        for name, readings in trace["cases"].items()
    )
    return f'''// Generated from fixtures/probe/scenarios.json by scripts/build_replay_fixture.py.
fn configuration() {{
    #{{ interval: {float(trace["sample_interval_s"])}, water_after: {trace["water_after_samples"]},
       source_time: {source_time} }}
}}

fn samples(name) {{
    switch name {{
{cases}
        _ => ()
    }}
}}
'''


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    output = render(json.loads(SOURCE.read_text(encoding="utf-8")))
    if args.check:
        if not DESTINATION.exists() or DESTINATION.read_text(encoding="utf-8") != output:
            parser.exit(1, "Replay fixture is out of date. Run scripts/build_replay_fixture.py.\n")
    else:
        DESTINATION.write_text(output, encoding="utf-8", newline="\n")
