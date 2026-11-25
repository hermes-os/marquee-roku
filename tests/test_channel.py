"""The packaged channel, end to end under brs-cli's SceneGraph simulator.

tools/rokudev.py builds the same zip it sideloads; the simulator boots it,
CatalogTask finds the fixture servers and publishes, the LibraryTask builds
the library and Home's rows, and remote keys walk "Who's watching?" -> Main
-> Home -> TV Shows -> Bob's Show -> Start Watching (the Pilot).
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

    def press(*keys):
        for key in keys:
            urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:8060/keypress/{key}", method="POST"), timeout=5)
            time.sleep(1.0)

    def count(pattern):
        return sum(1 for line in lines if re.search(pattern, line))

    def more(pattern, before, secs):
        """True once `pattern` has been logged more than `before` times."""
        end = time.time() + secs
        while time.time() < end:
            if count(pattern) > before:
                return True
            time.sleep(0.5)
        return False

    def focuses():
        return [m.groups() for m in (re.search(r"SCENE: focus (\w+) (\d+) (\d+)$", line) for line in list(lines)) if m]

    def land(key, view, row, col=None, secs=20):
        """Presses `key` until the remote rests on `row` (and `col`) of `view`,
        and returns the column. The next key goes once this one has landed: a
        busy simulator drops a key sent while the rows still move (pressing on
        a clock lost keys under load). A key that never lands is pressed again."""
        for _ in range(3):
            before = len(focuses())
            press(key)
            end = time.time() + secs
            while time.time() < end:
                for v, r, c in focuses()[before:]:
                    if v == view and int(r) == row and (col is None or int(c) == col):
                        return int(c)
                time.sleep(0.2)
        raise AssertionError(f"{key} never reached {view} {row} {col}:\n" + "\n".join(lines))

    try:
        assert seen(r"SCENE: catalog arrived movies= 607 shows= 3 fromCache=false", 180), "\n".join(lines)
        # Main and Kids to start, nobody chosen yet: the picker, Main first
        assert seen(r"SCENE: profile picker", 120), "\n".join(lines)
        press("Select")
        # Home: the utility row, the hero, then the rows; the remote rests on the hero
        assert seen(r"SCENE: rows home util,hero,.*all-movies", 120), "\n".join(lines)
        # Up to the utility row (Search first), along to TV Shows (the fifth)
        col = land("Up", "home", 0)
        while col < 4:
            col = land("Right", "home", 0, col + 1)
        press("Select")
        assert seen(r"SCENE: rows shows util,.*all-shows", 60), "\n".join(lines)
        # The remote rests on the first row of titles; down to All Shows
        rows = [line for line in lines if "SCENE: rows shows " in line][-1].split()[-1].split(",")
        all_shows = rows.index("all-shows")
        for row in range(2, all_shows + 1):
            land("Down", "shows", row)
        # The shows in browse order; open each until Bob's Show
        col = 0
        for _ in range(3):
            opened = count(r"SCENE: show page ")
            press("Select")
            assert more(r"SCENE: show page ", opened, 20), "\n".join(lines)
            if [line for line in lines if "SCENE: show page " in line][-1].endswith("Bob's Show"):
                break
            shown = count(r"SCENE: rows shows ")
            press("Back")
            assert more(r"SCENE: rows shows ", shown, 20), "\n".join(lines)
            col = land("Right", "shows", all_shows, col + 1)
        assert [line for line in lines if "SCENE: show page " in line][-1].endswith("Bob's Show"), "\n".join(lines)
        # Start Watching is focused: the Pilot, from the server, from the start
        press("Select")
        assert seen(r"SCENE: play http://10\.77\.0\.1:8200/MediaItems/\d+\.mkv resume= 0", 20), "\n".join(lines)
    finally:
        proc.terminate()
        proc.wait(timeout=10)
    log = "\n".join(lines)
    assert "Fixture iMac" in log and "-> ok" in log
    assert not re.search(r"(?i)crash|runtime error|BRIGHTSCRIPT: ERROR", log), log
