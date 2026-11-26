"""The scene's scripts run on the render thread, where Roku refuses to create
MAIN|TASK-only components: the channel stops in the debugger, frozen. The
BrightScript emulator in the other tests does not enforce this, so check the
source. Seen 2026-11-25: Bandersnatch's details page froze on roFileSystem."""
import re
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
# Components Roku creates only on the main thread or in a Task.
TASK_ONLY = {"roFileSystem", "roUrlTransfer", "roSocketAddress", "roStreamSocket",
             "roDataGramSocket", "roHttpAgent", "roAudioPlayer", "roImageCanvas",
             "roScreen", "roPosterScreen", "roSpringboardScreen", "roVideoScreen"}


def scene_scripts():
    xml = (ROOT / "components" / "MarqueeScene.xml").read_text()
    for uri in re.findall(r'uri="pkg:/([^"]+\.brs)"', xml):
        yield ROOT / uri


def test_scene_scripts_create_no_task_only_component():
    found = []
    for path in scene_scripts():
        for n, line in enumerate(path.read_text().splitlines(), 1):
            code = line.split("'", 1)[0]
            for name in re.findall(r'CreateObject\(\s*"(\w+)"', code, re.I):
                if name in TASK_ONLY or name.lower() in {t.lower() for t in TASK_ONLY}:
                    found.append(f"{path.relative_to(ROOT)}:{n}: {name}")
    assert not found, "render-thread code creates task-only components:\n" + "\n".join(found)


def test_the_scene_scripts_are_found():
    names = {p.name for p in scene_scripts()}
    assert {"Story.brs", "Details.brs"} <= names
