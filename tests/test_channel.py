"""The packaged channel, end to end under brs-cli's SceneGraph simulator.

tools/rokudev.py builds the same zip it sideloads; the simulator boots it,
CatalogTask finds the library and publishes, the LibraryTask builds the
library and Home's rows, and remote keys walk "Who's watching?" -> Main ->
Home -> TV Shows -> Bob's Show -> Start Watching (the Pilot): once from the
home network's DLNA server, found by itself, and once from a /api/v1 server
at a Tailscale address that Settings names, with Settings opened from the top
row of Home and of Movies on the way.
"""
import json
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

BRS_CLI = os.path.join(ROOT, "node_modules", ".bin", "brs-cli")


class Channel:
    """The channel running in brs-cli with ECP: its console and the remote."""

    def __init__(self, tmp_path, registry=None):
        pkg = str(tmp_path / "marquee.zip")
        rokudev.build_zip(pkg)
        env = dict(os.environ)
        args = [BRS_CLI, "-c", "0", "-e"]
        if registry is not None:
            # a TV whose registry already holds these sections
            env["XDG_DATA_HOME"] = str(tmp_path / "data")
            seed_registry(tmp_path, env, registry)
            args.append("-y")
        self.lines = []
        self.proc = subprocess.Popen(args + [pkg], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True,
                                     cwd=str(tmp_path), env=env)
        threading.Thread(target=lambda: [self.lines.append(line.rstrip()) for line in self.proc.stdout],
                         daemon=True).start()

    def log(self):
        return "\n".join(self.lines)

    def seen(self, pattern, secs):
        end = time.time() + secs
        while time.time() < end:
            if any(re.search(pattern, line) for line in list(self.lines)):
                return True
            time.sleep(0.5)
        return False

    def press(self, *keys):
        for key in keys:
            try:
                urllib.request.urlopen(urllib.request.Request(f"http://127.0.0.1:8060/keypress/{key}",
                                                              method="POST"), timeout=5)
            except OSError as err:
                raise AssertionError(f"{key}: {err}; the channel's console:\n" + self.log()) from err
            time.sleep(1.0)

    def count(self, pattern):
        return sum(1 for line in list(self.lines) if re.search(pattern, line))

    def more(self, pattern, before, secs):
        """True once `pattern` has been logged more than `before` times."""
        end = time.time() + secs
        while time.time() < end:
            if self.count(pattern) > before:
                return True
            time.sleep(0.5)
        return False

    def last(self, text):
        return [line for line in list(self.lines) if text in line][-1]

    def land(self, key, pattern, want, secs=20):
        """Presses `key` until the console says the remote rests where `want`
        (a test of the match's groups) holds, and returns the groups. The next
        key goes once this one has landed: a busy simulator drops a key sent
        while the rows still move (pressing on a clock lost keys under load).
        A key that never lands is pressed again."""
        for _ in range(3):
            before = len(self.lines)
            self.press(key)
            end = time.time() + secs
            while time.time() < end:
                for line in list(self.lines)[before:]:
                    m = re.search(pattern, line)
                    if m and want(*m.groups()):
                        return m.groups()
                time.sleep(0.2)
        raise AssertionError(f"{key} never landed on {pattern}:\n" + self.log())

    def land_row(self, key, view, row, col=None):
        """Presses `key` until the remote rests on `row` (and `col`) of a
        browse screen; returns the column."""
        groups = self.land(key, r"SCENE: focus (\w+) (\d+) (\d+)$",
                           lambda v, r, c: v == view and int(r) == row and (col is None or int(c) == col))
        return int(groups[2])

    def top_row_tile(self, view, col):
        """Up to the top row of `view` (unless the remote rests there), then
        along to tile `col`."""
        rests = [m.groups() for m in (re.search(r"SCENE: focus (\w+) (\d+) (\d+)$", line)
                                      for line in list(self.lines)) if m]
        if rests and rests[-1][0] == view and rests[-1][1] == "0":
            at = int(rests[-1][2])
        else:
            at = self.land_row("Up", view, 0)
        while at != col:
            if at < col:
                at = self.land_row("Right", view, 0, at + 1)
            else:
                at = self.land_row("Left", view, 0, at - 1)

    def stop(self):
        self.proc.terminate()
        self.proc.wait(timeout=10)


def seed_registry(tmp_path, env, sections):
    """Writes registry sections the way brs-cli keeps them (-y); a first run
    of a tiny channel tells the device's key prefix."""
    probe = tmp_path / "probe"
    (probe / "source").mkdir(parents=True)
    (probe / "manifest").write_text("title=probe\nmajor_version=1\nminor_version=0\nbuild_version=1\n")
    (probe / "source" / "main.brs").write_text(
        'sub main()\n    s = CreateObject("roRegistrySection", "probe")\n    s.Write("k", "v")\n    s.Flush()\nend sub\n')
    subprocess.run([BRS_CLI, "-c", "0", "-y", str(probe / "source" / "main.brs")], env=env, cwd=str(probe),
                   capture_output=True, timeout=120)
    path = os.path.join(env["XDG_DATA_HOME"], "brs-cli", "registry.json")
    with open(path) as f:
        prefix = json.load(f)[0][0].split(".")[0]
    entries = [[f"{prefix}.{section}.{key}", value] for section, keys in sections.items() for key, value in keys.items()]
    with open(path, "w") as f:
        json.dump(entries, f)


def open_bobs_show_pilot(ch):
    """From Home: the top row's TV Shows (the fifth tile), All Shows, Bob's
    Show, then Start Watching."""
    ch.top_row_tile("home", 4)
    ch.press("Select")
    assert ch.seen(r"SCENE: rows shows util,.*all-shows", 60), ch.log()
    # The remote rests on the first row of titles; down to All Shows
    rows = ch.last("SCENE: rows shows ").split()[-1].split(",")
    all_shows = rows.index("all-shows")
    for row in range(2, all_shows + 1):
        ch.land_row("Down", "shows", row)
    # The shows in browse order; open each until Bob's Show
    col = 0
    for _ in range(3):
        opened = ch.count(r"SCENE: show page ")
        ch.press("Select")
        assert ch.more(r"SCENE: show page ", opened, 20), ch.log()
        if ch.last("SCENE: show page ").endswith("Bob's Show"):
            break
        shown = ch.count(r"SCENE: rows shows ")
        ch.press("Back")
        assert ch.more(r"SCENE: rows shows ", shown, 20), ch.log()
        col = ch.land_row("Right", "shows", all_shows, col + 1)
    assert ch.last("SCENE: show page ").endswith("Bob's Show"), ch.log()
    # Start Watching is focused: the Pilot, from the start
    ch.press("Select")


def test_channel_boots_publishes_and_plays_an_episode(imac, air, tmp_path):
    ch = Channel(tmp_path)
    try:
        assert ch.seen(r"SCENE: catalog arrived movies= 607 shows= 3 fromCache=false src=dlna", 180), ch.log()
        # Main and Kids to start, nobody chosen yet: the picker, Main first
        assert ch.seen(r"SCENE: profile picker", 120), ch.log()
        ch.press("Select")
        # Home: the utility row, the hero, then the rows; the remote rests on the hero
        assert ch.seen(r"SCENE: rows home util,hero,.*all-movies", 120), ch.log()
        open_bobs_show_pilot(ch)
        assert ch.seen(r"SCENE: play http://10\.77\.0\.1:8200/MediaItems/\d+\.mkv resume= 0", 20), ch.log()
    finally:
        ch.stop()
    log = ch.log()
    assert "Fixture iMac" in log and "-> ok" in log
    assert not re.search(r"(?i)crash|runtime error|BRIGHTSCRIPT: ERROR", log), log


def test_settings_and_a_server_over_tailscale_end_to_end(tape_api, tmp_path):
    """Away from home: Settings names Tape Machine at its Tailscale address
    with this TV's token. The library comes from it; Settings opens from the
    top row of Home and of Movies and tests the connection; Back returns to
    the screen it came from; an episode plays from a stream ticket with its
    subtitles. The token and the tickets never show in the console."""
    tok = tape_api.add_token()
    cfg = {"v": 1, "mode": "custom", "cur": tape_api.url, "cc": "last", "audio": "original",
           "servers": [{"url": tape_api.url, "name": "Tape Machine", "kind": "api", "tok": tok, "scope": "full"}]}
    before = len(tape_api.requests)
    ch = Channel(tmp_path, registry={"mq-settings": {"cfg": json.dumps(cfg)}})
    try:
        assert ch.seen(r"SCENE: catalog arrived movies= 607 shows= 3 fromCache=false src=api", 180), ch.log()
        assert ch.seen(r"SCENE: profile picker", 120), ch.log()
        ch.press("Select")
        assert ch.seen(r"SCENE: rows home util,hero,.*all-movies", 120), ch.log()
        # Settings is the sixth tile of the top row (Profile the seventh)
        ch.top_row_tile("home", 5)
        opened = ch.count(r"SCENE: settings$")
        ch.press("Select")
        assert ch.more(r"SCENE: settings$", opened, 20), ch.log()
        # Library, Pair with a code, Enter a device token, Test connection
        for idx in (1, 2, 3):
            ch.land("Down", r"SCENE: settings focus (\w+) (\d+)$", lambda page, i, idx=idx: int(i) == idx)
        ch.press("Select")
        assert ch.seen(r"SCENE: test 100\.101\.102\.103:8420 reach=true kind=api auth=ok movies= 607 shows= 3", 60), \
            ch.log()
        # Back leaves Settings for Home
        shown = ch.count(r"SCENE: rows home ")
        ch.press("Back")
        assert ch.more(r"SCENE: rows home ", shown, 30), ch.log()
        # Settings from Movies' top row too, and Back to Movies
        ch.top_row_tile("home", 3)
        ch.press("Select")
        assert ch.seen(r"SCENE: rows movies util,", 60), ch.log()
        ch.top_row_tile("movies", 5)
        opened = ch.count(r"SCENE: settings$")
        ch.press("Select")
        assert ch.more(r"SCENE: settings$", opened, 20), ch.log()
        shown = ch.count(r"SCENE: rows movies ")
        ch.press("Back")
        assert ch.more(r"SCENE: rows movies ", shown, 30), ch.log()
        shown = ch.count(r"SCENE: rows home ")
        ch.press("Back")
        assert ch.more(r"SCENE: rows home ", shown, 30), ch.log()
        # the Pilot, from a stream ticket on the Tailscale address
        open_bobs_show_pilot(ch)
        assert ch.seen(r"SCENE: play http://100\.101\.102\.103:8420/api/v1/stream/e_[0-9a-f]{24}\?ticket=\[redacted\]"
                       r" resume= 0", 30), ch.log()
    finally:
        ch.stop()
    log = ch.log()
    assert tok not in log
    for ticket in tape_api.tickets:
        assert ticket not in log
    assert not re.search(r"(?i)crash|runtime error|BRIGHTSCRIPT: ERROR", log), log
    seen = tape_api.requests[before:]
    # pictures came from the server with the token in the header, never in a URL
    assert any("/artwork/" in path and h.get("Authorization") == "Bearer " + tok for _, path, h in seen)
    assert all(tok not in path for _, path, _ in seen)
    # the episode's subtitles came with its ticket
    assert any(re.search(r"/subtitles/e_[0-9a-f]{24}/t0\.srt$", path) for _, path, _ in seen)
