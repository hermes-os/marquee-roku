#!/usr/bin/env python3
"""Dev-loop tool for the Marquee Roku channel.

Commands:
  push [--no-launch] [--tmdb-key-file PATH]
                          zip the channel, sideload it, launch it
  launch                  launch the dev channel
  key K [K ...]           send ECP keypresses (Up Down Left Right Select Back Home Play Info)
  text STRING             type a string via ECP Lit_ keypresses
  shot OUT.jpg            capture a screenshot of the running dev channel
  console SECS [--grep P] attach to the debug console and print output
  active                  print the active app
  free                    exit 0 if TV is on home/screensaver/dev (safe to grab), else 1

Reads the dev password from ~/.hermes/profiles/cal/state/roku-dev.pass.

The TMDB key for online movie facts is read on this host at push time, from
MARQUEE_TMDB_API_KEY or the file given with --tmdb-key-file, and written only
into the sideload package (config/tmdb.key). It is never stored in the
repository and never printed. Without a key the channel browses on local
facts alone.
"""
import argparse
import io
import os
import socket
import subprocess
import sys
import time
import urllib.parse
import urllib.request
import zipfile
import xml.etree.ElementTree as ET

TV = os.environ.get("ROKU_IP", "192.168.1.50")
PASS_FILE = os.path.expanduser("~/.hermes/profiles/cal/state/roku-dev.pass")
SRC = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PKG_ENTRIES = ["manifest", "source", "components", "images", "data"]


def passwd() -> str:
    with open(PASS_FILE) as f:
        return f.read().strip()


def ecp(path: str, method: str = "POST", timeout: int = 8) -> bytes:
    req = urllib.request.Request(f"http://{TV}:8060{path}", method=method)
    with urllib.request.urlopen(req, timeout=timeout) as r:
        return r.read()


def digest_curl(form: dict, url_path: str, out: str | None = None) -> bytes:
    cmd = ["curl", "-s", "-m", "90", "--digest", "-u", f"rokudev:{passwd()}"]
    for k, v in form.items():
        cmd += ["-F", f"{k}={v}"]
    cmd.append(f"http://{TV}{url_path}")
    if out:
        cmd += ["-o", out]
    r = subprocess.run(cmd, capture_output=True)
    return r.stdout


def tmdb_key(key_file: str | None) -> str:
    """The TMDB key from the environment or a file; empty when there is none."""
    key = os.environ.get("MARQUEE_TMDB_API_KEY", "").strip()
    if key_file:
        with open(os.path.expanduser(key_file)) as f:
            key = f.read().strip()
    return key


def build_zip(dest: str, key: str = "") -> None:
    with zipfile.ZipFile(dest, "w", zipfile.ZIP_DEFLATED) as z:
        if key:
            z.writestr("config/tmdb.key", key)
        for entry in PKG_ENTRIES:
            path = os.path.join(SRC, entry)
            if os.path.isfile(path):
                z.write(path, entry)
                continue
            for root, _, files in os.walk(path):
                for f in files:
                    p = os.path.join(root, f)
                    z.write(p, os.path.relpath(p, SRC))


def cmd_push(args) -> int:
    zip_path = "/tmp/marquee-roku.zip"
    key = tmdb_key(args.tmdb_key_file)
    build_zip(zip_path, key)
    print("TMDB key:", "packaged" if key else "none (online facts off)")
    out = digest_curl({"mysubmit": "Install", "archive": f"@{zip_path}"}, "/plugin_install")
    text = out.decode(errors="replace")
    ok = "Install Success" in text or "Identical to previous version" in text
    print("install:", "ok" if ok else "UNKNOWN (check console)")
    if not args.no_launch:
        time.sleep(1)
        ecp("/launch/dev")
        print("launched")
    return 0


def cmd_launch(args) -> int:
    ecp("/launch/dev")
    return 0


def cmd_key(args) -> int:
    for k in args.keys:
        ecp(f"/keypress/{k}")
        time.sleep(args.delay)
    return 0


def cmd_text(args) -> int:
    for ch in args.string:
        ecp("/keypress/Lit_" + urllib.parse.quote(ch, safe=""))
        time.sleep(0.15)
    return 0


def cmd_shot(args) -> int:
    digest_curl({"mysubmit": "Screenshot", "archive": ""}, "/plugin_inspect")
    time.sleep(1)
    data = digest_curl({}, f"/pkgs/dev.jpg?ts={int(time.time())}")
    if not data or data[:2] != b"\xff\xd8":
        print("screenshot failed", file=sys.stderr)
        return 1
    with open(args.out, "wb") as f:
        f.write(data)
    print(args.out)
    return 0


def cmd_console(args) -> int:
    s = socket.create_connection((TV, 8085), timeout=5)
    s.settimeout(1)
    buf = b""
    end = time.time() + args.secs
    while time.time() < end:
        try:
            d = s.recv(4096)
            if not d:
                break
            buf += d
        except socket.timeout:
            continue
    for line in buf.decode(errors="replace").splitlines():
        if args.grep is None or args.grep in line:
            print(line)
    return 0


def active_app() -> str:
    xml = ecp("/query/active-app", method="GET").decode()
    el = ET.fromstring(xml).find("app")
    return f"{el.get('id')}:{el.text}"


def cmd_active(args) -> int:
    print(active_app())
    return 0


def cmd_free(args) -> int:
    app = active_app()
    app_id = app.split(":", 1)[0]
    free = app_id in ("562859", "dev") or "Roku" in app
    print(app, "->", "free" if free else "IN USE")
    return 0 if free else 1


def main() -> int:
    ap = argparse.ArgumentParser()
    sub = ap.add_subparsers(dest="cmd", required=True)
    p = sub.add_parser("push"); p.add_argument("--no-launch", action="store_true"); p.add_argument("--tmdb-key-file"); p.set_defaults(fn=cmd_push)
    p = sub.add_parser("launch"); p.set_defaults(fn=cmd_launch)
    p = sub.add_parser("key"); p.add_argument("keys", nargs="+"); p.add_argument("--delay", type=float, default=0.6); p.set_defaults(fn=cmd_key)
    p = sub.add_parser("text"); p.add_argument("string"); p.set_defaults(fn=cmd_text)
    p = sub.add_parser("shot"); p.add_argument("out"); p.set_defaults(fn=cmd_shot)
    p = sub.add_parser("console"); p.add_argument("secs", type=int); p.add_argument("--grep"); p.set_defaults(fn=cmd_console)
    p = sub.add_parser("active"); p.set_defaults(fn=cmd_active)
    p = sub.add_parser("free"); p.set_defaults(fn=cmd_free)
    args = ap.parse_args()
    return args.fn(args)


if __name__ == "__main__":
    sys.exit(main())
