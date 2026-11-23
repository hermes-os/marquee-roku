"""tools/link-subtitles.sh: give minidlna the <video>.srt names it serves."""
import os
import subprocess

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def make(tmp, files):
    for rel, text in files.items():
        path = os.path.join(tmp, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "w") as f:
            f.write(text)


def run(tmp):
    return subprocess.run(["sh", os.path.join(ROOT, "tools", "link-subtitles.sh"), str(tmp)],
                          capture_output=True, text=True, check=True).stdout


def read(tmp, rel):
    with open(os.path.join(tmp, rel)) as f:
        return f.read()


def test_links_the_english_or_only_sidecar(tmp_path):
    m = "MOVIES/Comedy/Tom & Jerry's [Cut] (1999)/Tom & Jerry's [Cut] (1999)"
    s = "TV/Bob's Show/Season 1/Bob's Show - S01E0"
    make(tmp_path, {
        f"{m}.mkv": "v", f"{m}.en.srt": "english",
        "MOVIES/Drama/Kept (2000)/Kept (2000).mp4": "v",
        "MOVIES/Drama/Kept (2000)/Kept (2000).srt": "mine", "MOVIES/Drama/Kept (2000)/Kept (2000).en.srt": "english",
        f"{s}1.mkv": "v", f"{s}1.fr.srt": "only one",
        f"{s}2.mp4": "v", f"{s}2.es.srt": "es", f"{s}2.eng.srt": "eng",
        f"{s}3.mp4": "v", f"{s}3.fr.srt": "fr", f"{s}3.de.srt": "de",
        f"{s}4.mp4": "v",
    })
    out = run(tmp_path)
    assert read(tmp_path, f"{m}.srt") == "english"
    assert read(tmp_path, "MOVIES/Drama/Kept (2000)/Kept (2000).srt") == "mine"
    assert read(tmp_path, f"{s}1.srt") == "only one"
    assert read(tmp_path, f"{s}2.srt") == "eng"
    assert not os.path.exists(os.path.join(tmp_path, f"{s}3.srt"))  # two foreign sidecars: no guess
    assert not os.path.exists(os.path.join(tmp_path, f"{s}4.srt"))
    assert out.count("linked") == 3
    assert run(tmp_path).count("linked") == 0  # idempotent
