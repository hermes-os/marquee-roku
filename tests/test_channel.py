"""The packaged channel, end to end under brs-cli's SceneGraph simulator.

tools/rokudev.py builds the same zip it sideloads; the simulator boots it,
CatalogTask finds the fixture servers and publishes, and remote keys walk
Home -> Shows -> Bob's Show -> Pilot -> Play.
"""
import os
import re
import subprocess
import sys
import threading
import time
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import rokudev  # noqa: E402


def test_channel_boots_publishes_and_plays_an_episode(imac, air, tmp_path):
    pkg = str(tmp_path / "marquee.zip")
    rokudev.build_zip(pkg)
    lines = []
    proc = subprocess.Popen([os.path.join(ROOT, "node_modules", ".bin", "brs-cli"), "-c", "0", "-e", pkg],
                            stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, cwd=str(tmp_path))
    threading.Thread(target=lambda: [lines.append(line.rstrip()) for line in proc.stdout], daemon=True).start()

    def seen(pattern, secs):
        end = time.time() + secs
        while time.time() < end:
            if any(re.search(pattern, line) for line in lines):
                return True
            time.sleep(0.5)
        return False

    try:
        assert seen(r"SCENE: catalog arrived movies= 607 shows= 3 fromCache=false", 180), "\n".join(lines)
        time.sleep(3)
        # Home: utility row, Shows (no Continue Watching yet), genres. Shows are
        # Big Show, Bluey, Bob's Show; Bob's first episode is the Pilot.
        for key in ["Down", "Right", "Right", "Select", "Select", "Select"]:
            urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:8060/keypress/{key}", method="POST"), timeout=5)
            time.sleep(1.5)
        assert seen(r"SCENE: play http://10\.77\.0\.1:8200/MediaItems/\d+\.mkv resume= 0", 20), "\n".join(lines)
    finally:
        proc.terminate()
        proc.wait(timeout=10)
    log = "\n".join(lines)
    assert "Fixture iMac" in log and "-> ok" in log
    assert not re.search(r"(?i)crash|runtime error|BRIGHTSCRIPT: ERROR", log), log
