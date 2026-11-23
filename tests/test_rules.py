"""The rule libraries (components/lib) under brs-cli: tests/brs/rules.

The player, watch, content-policy, row, hero, search, similarity, TMDB matcher
and profile rules, each threshold pinned through an injected clock, and the
row rules over a generated library of 650 movies and 1,200 episodes. The
suite prints "ALL PASSED" or one "FAIL" line per failed check.
"""
import glob
import os
import subprocess

from brs_runner import BRS_CLI, ROOT


def test_rules():
    # paths relative to the repository, which -r makes pkg:/ (the TMDB
    # fixtures); -n: no SceneGraph
    files = sorted(glob.glob(os.path.join("components", "lib", "*.brs"), root_dir=ROOT))
    files += sorted(glob.glob(os.path.join("tests", "brs", "rules", "*.brs"), root_dir=ROOT))
    proc = subprocess.run([BRS_CLI, "-c", "0", "-n", "-r", "."] + files, cwd=ROOT,
                          capture_output=True, text=True, timeout=900)
    out = proc.stdout + proc.stderr
    print(out)
    assert "ALL PASSED" in out, "\n".join(line for line in out.splitlines() if "FAIL" in line or "rror" in line) or out[-4000:]
