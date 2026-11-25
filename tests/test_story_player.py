"""The interactive player end to end, in brs-cli's SceneGraph simulator.

The harness is the channel itself: tools/rokudev.py's zip, with a scene built
from MarqueeScene.xml (the same children and scripts) plus
tests/brs/story/StoryHarness.brs, which fakes the film's clock on the Video
node so the channel's own observers, timers' callbacks and key handling run
Bandersnatch: every default from 1A to the credits, picks with the remote,
leaving and coming back, a pause, another profile, the phone's code, an
ending's immediate jump, seeking inside a segment, and the films that must
play as normal films. No TV and no video are needed; what the TV adds (real
decoding and seek times) is Foreman's to watch.
"""
import json
import os
import subprocess
import sys
import zipfile

import pytest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "tools"))
import rokudev  # noqa: E402

HARNESS = os.path.join(ROOT, "tests", "brs", "story")
BRS_CLI = os.path.join(ROOT, "node_modules", ".bin", "brs-cli")


def harness_xml(scene_xml: str) -> str:
    """MarqueeScene.xml as the harness: same children and scripts, plus the
    harness's fields and script."""
    xml = scene_xml.replace('name="MarqueeScene"', 'name="StoryHarness"', 1)
    at = xml.index(">", xml.index("<component")) + 1
    extra = (
        '\n    <interface>\n'
        '        <field id="scenario" type="string"/>\n'
        '        <field id="go" type="boolean" onChange="harnessGo"/>\n'
        '        <field id="done" type="boolean"/>\n'
        '    </interface>\n'
        '    <script type="text/brightscript" uri="pkg:/components/StoryHarness.brs"/>'
    )
    return xml[:at] + extra + xml[at:]


@pytest.fixture(scope="module")
def harness(tmp_path_factory):
    tmp = tmp_path_factory.mktemp("story")
    channel = tmp / "channel.zip"
    rokudev.build_zip(str(channel))
    stage = tmp / "stage"
    with zipfile.ZipFile(channel) as z:
        z.extractall(stage)
    os.remove(stage / "source" / "main.brs")
    with open(stage / "components" / "MarqueeScene.xml", encoding="utf-8") as f:
        scene = f.read()
    with open(stage / "components" / "StoryHarness.xml", "w", encoding="utf-8") as f:
        f.write(harness_xml(scene))
    for name, dest in (("StoryHarness.brs", "components/StoryHarness.brs"), ("main.brs", "source/main.brs")):
        with open(os.path.join(HARNESS, name), encoding="utf-8") as f, open(stage / dest, "w", encoding="utf-8") as g:
            g.write(f.read())
    pkg = tmp / "harness.zip"
    with zipfile.ZipFile(pkg, "w", zipfile.ZIP_DEFLATED) as z:
        for root, _, files in os.walk(stage):
            for name in files:
                path = os.path.join(root, name)
                z.write(path, os.path.relpath(path, stage))
    return {"stage": str(stage), "pkg": str(pkg)}


def lower_keys(v):
    """BrightScript stores `aa.someKey` as somekey; the tests read every key
    lower-cased."""
    if isinstance(v, dict):
        return {k.lower(): lower_keys(x) for k, x in v.items()}
    if isinstance(v, list):
        return [lower_keys(x) for x in v]
    return v


def run_scenario(harness, name: str) -> dict:
    # A runaway harness dies of its own heap limit, not of the machine's.
    env = dict(os.environ, NODE_OPTIONS="--max-old-space-size=1536")
    # its own empty network: the scene's tasks find no server either way
    proc = subprocess.run(["unshare", "--net", BRS_CLI, "-c", "0", "-k", f"scenario={name}", harness["pkg"]], env=env,
                          capture_output=True, text=True, timeout=900, cwd=os.path.dirname(harness["pkg"]))
    out = proc.stdout + proc.stderr
    for line in out.splitlines():
        if line.startswith("RESULT:"):
            assert "BRIGHTSCRIPT: ERROR" not in out and "runtime error" not in out.lower(), out[-6000:]
            return lower_keys(json.loads(line[len("RESULT:"):]))
    raise AssertionError(f"no RESULT from {name}:\n{out[-6000:]}")


def test_harness_compiles_and_lints_clean(harness):
    """The harness's BrightScript is held to the channel's rules too."""
    config = {
        "rootDir": harness["stage"],
        "files": ["manifest", "source/**/*.brs", "components/**/*.brs", "components/**/*.xml"],
        "createPackage": False,
        "plugins": ["@rokucommunity/bslint"],
        "lintConfig": os.path.join(ROOT, "bslint.json"),
    }
    path = os.path.join(os.path.dirname(harness["stage"]), "bsconfig.json")
    with open(path, "w") as f:
        json.dump(config, f)
    proc = subprocess.run(["npx", "--no-install", "bsc", "--project", path], cwd=ROOT,
                          capture_output=True, text=True, timeout=600)
    out = proc.stdout + proc.stderr
    assert proc.returncode == 0, out
    assert " - error " not in out and " - warning " not in out, out


# The segments every default leads through (tests/brs/rules/StoryTest.brs
# pins the same path against the reference player).
DEFAULTS = ("1A 1E 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vfs 3Y SS17 3Vx 3Z 3AH 4C2 "
            "7A 7B 7C 7D 7L SS51 R4 3M 3N 8L SS20 3Nx 3Q 3S ZHw6 3AC2 5A 5H 5V 5QA 5UA 5AD 5AF 8Q SS52 Z7c "
            "5VA 5Mp 8K S37A R2 3AD3 8J 8JA SS57 R6 3AF1 6A 6D 8D 0Cr4").split()


def test_every_default_to_the_credits(harness):
    r = run_scenario(harness, "defaults")
    assert r["started"], r
    assert r["interval"] == pytest.approx(0.1), "position reports ten times a second while a story plays"
    assert r["path"] == DEFAULTS
    # never a frame of another segment, never a jump heard
    assert r["wrongframes"] == []
    assert r["coverwithsound"] == 0
    # every choice point showed its choices, none before their time, with the
    # controls out of the way
    assert r["choicepoints"] >= 45 and r["notshown"] == [] and r["shownearly"] == []
    assert r["hudoverchoices"] == 0
    # the credits' exit closes the player; the film is watched at 90 minutes,
    # and the story is forgotten so the next play starts over
    assert r["closed"] and r["view"] == "home"
    assert r["watched"] and r["length"] == 5400
    assert not r["storykept"]


def test_pick_leave_pause_other_profile_and_resume(harness):
    r = run_scenario(harness, "pick-leave-resume")
    assert r["firstchoice"] == "1A"
    assert r["focusstart"] == 0 and r["focusafterright"] == 1
    assert r["picked"] == 1 and r["pickedshown"], "Frosties, shown picked"
    assert not r["afterpickshown"], "the pick leaves the screen"
    assert r["next"] == "1D"
    assert r["jumpedto"] == r["segstart"] + 20, "the jump lands half a frame into 1D"
    assert r["secondchoice"] == "1D"
    assert r["pausedsaved"] and r["pausedseg"] == "1D" and r["pausedshown"], "a pause saves and keeps the choices up"
    assert r["closed"]
    assert r["savedseg"] == "1D" and r["savedvars"]
    assert r["savedplayed"] >= r["played"] > 150
    assert r["progress"]["d"] == 5400 and 150 < r["progress"]["p"] < 5400 and r["progress"]["w"] == 0
    assert r["detailactions"][:2] == ["resume", "restart"]
    assert r["otherprofileseg"] == "1A", "another profile has its own story"
    assert r["resumedseg"] == "1D" and r["resumedvars"]
    assert r["resumedat"] == r["choicestart"] + 20, "left during the choices: back to the choice point's start"
    assert r["resumedseg2"] == "1D" and r["resumedchoice"]
    assert r["wrongframes"] == []
    assert r["afterstartover"]
    assert r["detailactionsafter"][0] != "resume"


def test_the_single_path_cut_plays_as_a_film(harness):
    r = run_scenario(harness, "not-the-master")
    assert not r["story"]
    assert r["seekto"] == 1200000, "from its own resume point"
    assert r["interval"] == pytest.approx(0.5)
    assert r["recorded"]["d"] == 5580 and r["recorded"]["p"] >= 1210
    assert not r["savedstory"]


def test_the_cut_ignores_a_saved_story(harness):
    r = run_scenario(harness, "cut-with-a-story")
    assert not r["story"]
    assert r["seekto"] == 0, "the story's seek undone: the cut plays from its start"
    assert not r["covered"] and not r["muted"]
    assert r["storykept"], "the master's story waits for the master"


def test_other_films_are_untouched(harness):
    r = run_scenario(harness, "other-film")
    assert not r["story"]
    assert r["seekto"] == 600000
    assert r["interval"] == pytest.approx(0.5)
    assert r["recorded"]["d"] == 4500 and r["recorded"]["p"] >= 605


def test_the_phone_code(harness):
    r = run_scenario(harness, "code")
    assert r["resumedseg"] == "6A" and r["slots"]
    assert r["entered"] == "20541" and r["pick"] == 0
    assert r["next"] == "6C"
    assert r["wrongframes"] == []


def test_an_ending_jumps_at_once_and_ends_the_film(harness):
    r = run_scenario(harness, "ending-now")
    assert r["seg"] == "0cr1"
    assert r["jumpedto"] == r["creditsstart"] + 20
    assert r["covered"], "black and silent during the jump"
    assert r["uncoveredafter"], "the credits play once there"
    assert r["watched"] and r["storygone"]
    assert r["closed"] and r["stillgone"]
    assert r["wrongframes"] == []


def test_seeking_stays_in_the_segment(harness):
    r = run_scenario(harness, "seek")
    assert 20 <= r["clockpos"] <= 22 and r["clockdur"] == pytest.approx(r["seglen"] / 1000)
    assert r["afterback"] == r["segstart"] + 20, "back to the segment's start at most"
    assert r["afterforward"] in r["momentstarts"], "on to the next moment at most"
    assert r["afterforward"] <= r["choicestart"]
    assert r["choiceshown"]
    assert r["wrongframes"] == []
