"""Run the channel's BrightScript catalog code under brs-cli (brs-node).

The driver (tests/brs/driver.brs) is loaded together with the channel's own
component files, so the tests exercise the code that ships, not a copy.
"""
import json
import os
import subprocess
import tempfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
BRS_CLI = os.path.join(ROOT, "node_modules", ".bin", "brs-cli")
SOURCES = [
    "components/Dlna.brs",
    "components/Library.brs",
    "components/CatalogTask.brs",
    "components/Api.brs",
] + sorted(os.path.join("components", "lib", f) for f in os.listdir(os.path.join(ROOT, "components", "lib"))
           if f.endswith(".brs")) + [
    "tests/brs/driver.brs",
]


def run_brs(test: str, timeout: int = 600, **params):
    """Run one driver test and return its decoded RESULT."""
    return run_brs_out(test, timeout, **params)[0]


def run_brs_out(test: str, timeout: int = 600, **params):
    """Run one driver test: (its decoded RESULT, everything it printed)."""
    with tempfile.TemporaryDirectory() as ext:
        with open(os.path.join(ext, "input.json"), "w", encoding="utf-8") as f:
            json.dump(dict(params, test=test), f, ensure_ascii=False)
        cmd = [BRS_CLI, "-c", "0", "-x", ext] + [os.path.join(ROOT, s) for s in SOURCES]
        proc = subprocess.run(cmd, cwd=ext, capture_output=True, text=True, timeout=timeout)
    out = proc.stdout
    for line in out.splitlines():
        if line.startswith("RESULT:"):
            return json.loads(line[len("RESULT:"):]), out + proc.stderr
    raise AssertionError(f"brs-cli gave no RESULT for {test!r}:\n{out[-4000:]}\n{proc.stderr[-4000:]}")
