"""Fixture media libraries laid out like the Tape Machine drive, served by
real minidlna servers inside the test network namespace.

The trees are generated (tiny ffmpeg videos, hard-linked) so nothing binary
lives in the repository. Each tree is described by a spec of (relative path,
kind); the tests derive what the catalog must contain from the same spec.
"""
import os
import shutil
import signal
import subprocess
import time
import urllib.request

FFMPEG = ["ffmpeg", "-loglevel", "error", "-y"]
SRT = "1\n00:00:00,000 --> 00:00:01,000\nHello from the sidecar\n"

# Names that stress XML escaping both ways.
ODD_MOVIES = [
    "Tom & Jerry's [Cut] (1999)",
    "Amélie 🎬 (2001)",
    'Less <Than> & "Quoted" (2012)',
]


def make_samples(dirpath: str) -> dict:
    """Tiny media files every fixture entry is hard-linked from."""
    os.makedirs(dirpath, exist_ok=True)
    s = {k: os.path.join(dirpath, v) for k, v in {
        "mp4": "short.mp4", "big": "long.mp4", "mkv": "short.mkv",
        "tagged": "tagged.mp4", "jpg": "art.jpg",
    }.items()}
    if not os.path.exists(s["jpg"]):
        src = ["-f", "lavfi", "-i", "testsrc=size=96x54:rate=5", "-f", "lavfi", "-i", "sine=frequency=440"]
        enc = ["-c:v", "libx264", "-pix_fmt", "yuv420p", "-c:a", "aac", "-shortest"]
        subprocess.run(FFMPEG + src + ["-t", "1"] + enc + [s["mp4"]], check=True)
        subprocess.run(FFMPEG + src + ["-t", "3"] + enc + [s["big"]], check=True)
        subprocess.run(FFMPEG + ["-i", s["mp4"], "-c", "copy", s["mkv"]], check=True)
        subprocess.run(FFMPEG + ["-i", s["mp4"], "-c", "copy", "-metadata", "title=The Title Tag", s["tagged"]], check=True)
        subprocess.run(FFMPEG + ["-f", "lavfi", "-i", "color=c=purple:size=60x90", "-frames:v", "1", s["jpg"]], check=True)
    return s


def imac_spec() -> list:
    """The main library: large genre folder, large season, odd names."""
    spec = []
    for i in range(1, 601):
        d = f"Tape-Machine/MOVIES/Action/Action Movie {i:03d} ({1950 + i % 70})"
        name = os.path.basename(d)
        spec.append((f"{d}/{name}.mp4", "mp4"))
        spec.append((f"{d}/poster.jpg", "jpg"))
        if i % 2 == 0:
            spec.append((f"{d}/fanart.jpg", "jpg"))
    for name in ODD_MOVIES:
        d = f"Tape-Machine/MOVIES/Comedy/{name}"
        spec.append((f"{d}/{name}.mkv", "mkv"))
        spec.append((f"{d}/poster.jpg", "jpg"))
        spec.append((f"{d}/{name}.srt", "srt"))
    d = "Tape-Machine/MOVIES/Comedy/Up (2009)"
    spec += [
        (f"{d}/Up (2009).mp4", "big"),
        (f"{d}/Up (2009) - Trailer.mp4", "mp4"),
        (f"{d}/poster.jpg", "jpg"),
        (f"{d}/fanart.jpg", "jpg"),
        (f"{d}/Up (2009).en.srt", "srt"),
    ]
    d = "Tape-Machine/MOVIES/Comedy/Tagged Film (2015)"
    spec += [(f"{d}/Tagged Film (2015).mp4", "tagged"), (f"{d}/poster.jpg", "jpg")]
    d = "Tape-Machine/MOVIES/Comedy/Fanart Only (2003)"
    spec += [(f"{d}/Fanart Only (2003).mp4", "mp4"), (f"{d}/fanart.jpg", "jpg")]
    spec += [("Tape-Machine/MOVIES/Comedy/No Video Here (2000)/poster.jpg", "jpg")]
    # the same title in a second genre shows once
    spec += [("Tape-Machine/MOVIES/Drama/Up (2009)/Up (2009).mp4", "big"),
             ("Tape-Machine/MOVIES/Drama/Up (2009)/poster.jpg", "jpg")]
    d = "Tape-Machine/MOVIES/Family/Kids Film (2010)"
    spec += [(f"{d}/Kids Film (2010).mp4", "mp4"), (f"{d}/poster.jpg", "jpg")]

    show = "Tape-Machine/TV/Big Show (2005)"
    spec += [(f"{show}/poster.jpg", "jpg"), (f"{show}/fanart.jpg", "jpg")]
    for e in range(1, 201):
        spec.append((f"{show}/Season 1/Big Show - S01E{e:03d} - Part {e}.mp4", "mp4"))
    show = "Tape-Machine/TV/Bob's Show"
    spec += [
        (f"{show}/poster.jpg", "jpg"),
        (f"{show}/fanart.jpg", "jpg"),
        (f"{show}/Season 1/Bob's Show - S01E01 - Pilot.mkv", "mkv"),
        (f"{show}/Season 1/Bob's Show - S01E01 - Pilot.jpg", "jpg"),
        (f"{show}/Season 1/Bob's Show - S01E01 - Pilot.srt", "srt"),
        (f"{show}/Season 1/Bob's Show - S01E02 - Second.720p.WEB-DL.x264.mp4", "mp4"),
        (f"{show}/Season 1/Bob's Show S01E03.mp4", "tagged"),
        (f"{show}/Season 2/Bob's Show 2x07 - Seventh.mp4", "mp4"),
        (f"{show}/Season 10/Bob's Show - S10E01 - Much Later.mp4", "mp4"),
        (f"{show}/Specials/Bob's Show - S00E01 - Special.mp4", "mp4"),
    ]
    spec += [("Tape-Machine/TV/Bluey/Season 1/Bluey - S01E01 - Magic Xylophone.mp4", "mp4"),
             ("Tape-Machine/TV/Bluey/poster.jpg", "jpg")]
    # the media folder sits above Tape-Machine and holds other things too
    spec += [("Home Videos/Birthday.mp4", "mp4"), ("Photos/beach.jpg", "jpg")]
    return spec


def air_spec() -> list:
    """The small second server: its media folder *is* Tape-Machine."""
    return [
        ("MOVIES/Comedy/Up (2009)/Up (2009).mp4", "big"),
        ("MOVIES/Comedy/Up (2009)/poster.jpg", "jpg"),
        ("TV/Bob's Show/Season 1/Bob's Show - S01E01 - Pilot.mkv", "mkv"),
        ("TV/Bob's Show/poster.jpg", "jpg"),
    ]


def build_tree(root: str, spec: list, samples: dict) -> None:
    for rel, kind in spec:
        path = os.path.join(root, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        if kind == "srt":
            with open(path, "w", encoding="utf-8") as f:
                f.write(SRT)
        else:
            os.link(samples[kind], path)


class MiniDLNA:
    """One minidlnad serving a media folder on the test interface."""

    def __init__(self, workdir: str, media: str, name: str, port: int, uuid: str, iface: str):
        self.workdir = workdir
        self.port = port
        self.name = name
        self.location = None
        os.makedirs(os.path.join(workdir, "db"), exist_ok=True)
        self.conf = os.path.join(workdir, "minidlna.conf")
        with open(self.conf, "w") as f:
            f.write(
                f"port={port}\nfriendly_name={name}\nmedia_dir={media}\n"
                f"db_dir={workdir}/db\nlog_dir={workdir}\nroot_container=.\n"
                f"inotify=no\nnetwork_interface={iface}\nuuid={uuid}\n"
            )
        self.pidfile = os.path.join(workdir, "minidlna.pid")
        self.proc = None

    def start(self, ip: str) -> None:
        self.out = os.path.join(self.workdir, "stdout.log")
        with open(self.out, "w") as out:
            self.proc = subprocess.Popen(
                ["minidlnad", "-f", self.conf, "-P", self.pidfile, "-u", str(os.getuid()), "-R", "-S"],
                stdout=out, stderr=subprocess.STDOUT,
            )
        self.location = f"http://{ip}:{self.port}/rootDesc.xml"
        self.base = f"http://{ip}:{self.port}"
        self.control = f"{self.base}/ctl/ContentDir"
        deadline = time.time() + 180
        logs = [os.path.join(self.workdir, "minidlna.log"), self.out]
        while time.time() < deadline:
            try:
                urllib.request.urlopen(self.location, timeout=2).read()
                text = ""
                for log in logs:
                    if os.path.exists(log):
                        with open(log, errors="replace") as f:
                            text += f.read()
                if "Scanning" in text and "finished" in text:
                    return
            except OSError:
                pass
            time.sleep(0.5)
        raise RuntimeError(f"minidlna {self.name} did not finish its scan")

    def server(self, **extra) -> dict:
        """The server record the channel builds from the device description."""
        rec = dict(udn=f"uuid:{self.uuid_value()}", name=self.name, location=self.location,
                   base=self.base, control=self.control)
        rec.update(extra)
        return rec

    def uuid_value(self) -> str:
        with open(self.conf) as f:
            for line in f:
                if line.startswith("uuid="):
                    return line.strip().split("=", 1)[1]
        return ""

    def stop(self) -> None:
        if self.proc and self.proc.poll() is None:
            self.proc.send_signal(signal.SIGTERM)
            try:
                self.proc.wait(timeout=10)
            except subprocess.TimeoutExpired:
                self.proc.kill()
