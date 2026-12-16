"""A stand-in for Marquee's media API (/api/v1), as marquee-server and Tape
Machine's tape-machined speak it, serving the same fixture library as the
iMac's minidlna. The channel's code reaches it over the test network at a
Tailscale-style address (100.101.102.103), the way a Roku away from home
reaches a server through a Tailscale subnet router or a tunnel.

Two dialects, as the two servers differ:
  marquee  ids "m-"/"e-"/"s-" + 16 hex, titles and years from the file
           name, show_id/show_title and a shows list, added_at,
           unavailable_sources, watch entries keyed "id"; pairing starts
           without a token (the code shows on the server's console).
  tape     ids "m_"/"e_"/"s_" + 24 hex, `identity` (the library folders),
           show {id, name, year, folder}, category, modified_at,
           library_available, watch entries keyed "title_id" (a PUT with an
           entry without one is refused whole); only the owner makes pairing
           codes.
"""
import hashlib
import json
import os
import re
import secrets
import threading
from datetime import datetime, timezone
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from urllib.parse import parse_qs, urlparse

KIDS_GENRES = {"Family"}
KIDS_SHOWS = {"Bluey"}


def _title_year(name):
    m = re.match(r"^(.*) \((\d{4})\)$", name)
    return (m.group(1), int(m.group(2))) if m else (name, 0)


def _episode_token(name):
    m = re.search(r"S(\d+)\s*E(\d+)", name, re.I)
    if not m:
        m = re.search(r"(?:^|[^0-9])(\d{1,2})x(\d{2,3})(?:[^0-9]|$)", name, re.I)
    return (int(m.group(1)), int(m.group(2))) if m else None


def _iso(ts):
    return datetime.fromtimestamp(ts, timezone.utc).strftime("%Y-%m-%dT%H:%M:%S.000Z")


def library(media, spec):
    """The fixture tree as titles: [{kind, folder, genre, file, ...}]."""
    groups = {}
    for rel, kind in spec:
        parts = rel.split("/")
        if "MOVIES" not in parts:
            continue
        i = parts.index("MOVIES")
        if len(parts) != i + 4 or not parts[i + 3].endswith((".mp4", ".mkv")):
            continue
        genre, folder, name = parts[i + 1], parts[i + 2], parts[i + 3]
        path = os.path.join(media, rel)
        cur = groups.get((genre, folder))
        if cur is None or os.path.getsize(path) > os.path.getsize(cur):
            groups[(genre, folder)] = path
    movies = {}
    for genre, folder in sorted(groups, key=lambda k: (k[0].lower(), k[1].lower())):
        if folder.lower() in movies:
            continue
        path = groups[(genre, folder)]
        d = os.path.dirname(path)
        stem = os.path.splitext(os.path.basename(path))[0]
        movies[folder.lower()] = dict(kind="movie", folder=folder, genre=genre, path=path,
                                      size=os.path.getsize(path), poster=_maybe(d, "poster.jpg"),
                                      fanart=_maybe(d, "fanart.jpg"), srt=_maybe(d, stem + ".srt"), thumb=None)
    episodes = []
    seen = set()
    for rel, kind in spec:
        parts = rel.split("/")
        if "TV" not in parts:
            continue
        i = parts.index("TV")
        if len(parts) != i + 4 or not parts[i + 3].endswith((".mp4", ".mkv")):
            continue
        show, season_dir, name = parts[i + 1], parts[i + 2], parts[i + 3]
        sm = re.match(r"^season\s*0*(\d+)$", season_dir.strip(), re.I)
        if not sm:
            continue
        tok = _episode_token(os.path.splitext(name)[0])
        if not tok:
            continue
        if (show, tok) in seen:
            continue
        seen.add((show, tok))
        path = os.path.join(media, rel)
        d = os.path.dirname(path)
        stem = os.path.splitext(name)[0]
        show_dir = os.path.dirname(d)
        title = stem.split(" - ")[-1] if " - " in stem else ""
        episodes.append(dict(kind="episode", show=show, season=tok[0], episode=tok[1], path=path,
                             size=os.path.getsize(path), title=title,
                             thumb=_maybe(d, stem + ".jpg"), srt=_maybe(d, stem + ".srt"),
                             poster=_maybe(show_dir, "poster.jpg"), fanart=_maybe(show_dir, "fanart.jpg")))
    return list(movies.values()) + episodes


def _maybe(d, name):
    p = os.path.join(d, name)
    return p if os.path.exists(p) else None


class MockApi:
    """One /api/v1 server on (ip, port) in a dialect, over the fixture tree."""

    def __init__(self, ip, port, media, spec, dialect="tape", name="Living Room"):
        self.ip, self.port, self.dialect, self.name = ip, port, dialect, name
        self.url = f"http://{ip}:{port}"
        self.items = library(media, spec)
        self.tokens = {}            # token -> scope ("full" | "kids")
        self.codes = {}             # code -> {pairing_id, scope}
        self.tickets = {}           # ticket -> title id
        self.watch = {"p1": {}, "p2": {}}
        self.profiles = [{"id": "p1", "name": "Main", "maturity": "adult"},
                         {"id": "p2", "name": "Kids", "maturity": "kids"}]
        self.loading = False
        self.offline_half = False   # half the library's disk is unplugged
        self.requests = []          # (method, path with query, headers)
        self.epoch = secrets.token_hex(4)
        self._index()
        self.httpd = None

    # -- the library as the dialect shows it --------------------------------

    def _id(self, prefix, *parts):
        if self.dialect == "tape":
            h = hashlib.sha256("\0".join(parts).encode()).hexdigest()[:24]
            return f"{prefix}_{h}"
        h = hashlib.sha256("|".join(parts).encode()).hexdigest()[:16]
        return f"{prefix}-{h}"

    def _index(self):
        self.titles = {}
        self.shows = {}
        for it in self.items:
            if it["kind"] == "movie":
                fold = re.sub(r"\s+", " ", it["folder"]).lower()
                tid = self._id("m", "movie", fold)
                kids = it["genre"] in KIDS_GENRES
            else:
                show_name, show_year = _title_year(it["show"])
                fold = re.sub(r"\s+", " ", it["show"]).lower()
                tid = self._id("e", "episode", fold, str(it["season"]), str(it["episode"]))
                sid = self._id("s", "show", fold)
                kids = it["show"] in KIDS_SHOWS
                self.shows.setdefault(sid, dict(id=sid, folder=it["show"], name=show_name, year=show_year,
                                                poster=it["poster"], fanart=it["fanart"], kids=kids))
                it["show_id"] = sid
            it["id"] = tid
            it["kids"] = kids
            self.titles[tid] = it

    def visible(self, scope):
        items = sorted(self.titles.values(), key=lambda t: t["id"])
        if self.offline_half:
            items = items[: len(items) // 2]
        return [t for t in items if scope == "full" or t["kids"]]

    def title_json(self, it):
        maturity = "kids" if it["kids"] else "adult"
        container = os.path.splitext(it["path"])[1][1:]
        mtime = os.path.getmtime(it["path"])
        art = {"poster": bool(it.get("poster")), "fanart": bool(it.get("fanart")), "thumb": bool(it.get("thumb"))}
        if it["kind"] == "movie":
            title, year = _title_year(it["folder"])
            base = {"id": it["id"], "kind": "movie", "title": title, "sort_title": title.lower(), "artwork": art,
                    "container": container}
            if self.dialect == "tape":
                base.update(year=year or None, identity={"movie_folder": it["folder"]}, category=it["genre"],
                            genres=[it["genre"]], certification=None, maturity=maturity, show=None, season=None,
                            episode=None, episode_title=None, size_bytes=it["size"], modified_at=_iso(mtime),
                            subtitles=self._subs(it), story=False)
            else:
                base.update(year=year, duration_ms=0, added_at=_iso(mtime), genres=[it["genre"]],
                            maturity=maturity, maturity_level=0 if it["kids"] else 3, available=True,
                            direct_play=container != "mkv", size=it["size"], story=False)
            return base
        show = self.shows[it["show_id"]]
        base = {"id": it["id"], "kind": "episode", "season": it["season"], "episode": it["episode"],
                "episode_title": it["title"], "container": container, "artwork": art}
        if self.dialect == "tape":
            base.update(title=show["name"], year=show["year"] or None, sort_title=show["name"].lower(),
                        identity={"show_folder": show["folder"], "season": it["season"], "episode": it["episode"]},
                        category=None, genres=[], certification=None, maturity=maturity,
                        show={"id": show["id"], "name": show["name"], "year": show["year"] or None,
                              "folder": show["folder"]},
                        size_bytes=it["size"], modified_at=_iso(mtime), subtitles=self._subs(it), story=False)
        else:
            base.update(title=show["name"], sort_title=show["name"].lower(), year=show["year"], duration_ms=0,
                        added_at=_iso(mtime), genres=[], maturity=maturity, maturity_level=0 if it["kids"] else 3,
                        available=True, direct_play=container != "mkv", size=it["size"], story=False,
                        show_id=show["id"], show_title=show["name"])
        return base

    def _subs(self, it):
        if not it.get("srt"):
            return []
        if self.dialect == "tape":
            return [{"id": "t0", "language": "en", "label": "English", "forced": False, "format": "srt"}]
        return [{"index": 0, "language": "en", "label": "English", "format": "srt", "vtt": "0.vtt"}]

    def catalog(self, scope, cursor):
        current = f"{self.epoch}.{len(self.visible(scope))}"
        if cursor == current:
            body = {"cursor": current, "full": False, "titles": [], "removed": []}
        else:
            titles = [self.title_json(t) for t in self.visible(scope)]
            body = {"cursor": current, "full": True, "titles": titles, "removed": []}
            if self.dialect == "tape":
                body.update(library_available=not self.offline_half, scanned_at=_iso(0))
            else:
                body["unavailable_sources"] = 1 if self.offline_half else 0
                shows = {}
                for t in self.visible(scope):
                    if t["kind"] == "episode":
                        s = self.shows[t["show_id"]]
                        shows[s["id"]] = {"id": s["id"], "title": s["name"], "year": s["year"],
                                          "artwork": {"poster": bool(s["poster"]), "fanart": bool(s["fanart"])}}
                body["shows"] = list(shows.values())
        if self.dialect == "tape":
            body.setdefault("library_available", True)
        return body

    # -- pairing --------------------------------------------------------------

    def make_code(self, scope="full"):
        """A code the owner makes (Tape Machine's app, or a paired phone)."""
        code = f"{secrets.randbelow(10 ** 6):06d}"
        self.codes[code] = {"pairing_id": secrets.token_hex(4), "scope": scope}
        return code

    def add_token(self, scope="full"):
        tok = "mq_" + secrets.token_urlsafe(32)
        self.tokens[tok] = scope
        return tok

    # -- serving --------------------------------------------------------------

    def start(self):
        api = self

        class Handler(BaseHTTPRequestHandler):
            protocol_version = "HTTP/1.1"

            def log_message(self, *args):
                pass

            def do_GET(self):
                api._handle(self, "GET")

            def do_HEAD(self):
                api._handle(self, "HEAD")

            def do_POST(self):
                api._handle(self, "POST")

            def do_PUT(self):
                api._handle(self, "PUT")

        self.httpd = ThreadingHTTPServer((self.ip, self.port), Handler)
        self.httpd.daemon_threads = True
        threading.Thread(target=self.httpd.serve_forever, daemon=True).start()
        return self

    def stop(self):
        if self.httpd:
            self.httpd.shutdown()
            self.httpd.server_close()
            self.httpd = None

    def _send(self, h, code, body=b"", ctype="application/json", extra=None, head=False):
        if isinstance(body, (dict, list)):
            body = json.dumps(body).encode()
        h.send_response(code)
        h.send_header("Content-Type", ctype)
        h.send_header("Content-Length", str(len(body)))
        for k, v in (extra or {}).items():
            h.send_header(k, v)
        h.end_headers()
        if not head:
            h.wfile.write(body)

    def _error(self, h, code, what, message):
        if self.dialect == "tape":
            body = {"error": {"code": what, "message": message}}
        else:
            body = {"error": what, "message": message}
        self._send(h, code, body)

    def _handle(self, h, method):
        u = urlparse(h.path)
        q = {k: v[0] for k, v in parse_qs(u.query).items()}
        length = int(h.headers.get("Content-Length") or 0)
        raw = h.rfile.read(length) if length else b""
        self.requests.append((method, h.path, dict(h.headers)))
        parts = [p for p in u.path.split("/") if p][2:] if u.path.startswith("/api/v1/") else None
        if parts is None:
            return self._error(h, 404, "not_found", "No such route")
        auth = h.headers.get("Authorization", "")
        scope = self.tokens.get(auth[7:]) if auth.startswith("Bearer ") else None

        if parts == ["health"]:
            if self.dialect == "tape":
                return self._send(h, 200, {"status": "ok", "server": "tape-machine", "api_version": 1})
            return self._send(h, 200, {"status": "ok", "server": "marquee-server", "api": 1, "version": "3.9"})
        if parts == ["pair", "start"] and method == "POST":
            if self.dialect == "tape" and scope != "full":
                return self._error(h, 401, "unauthorized", "Sign in with a valid token")
            body = json.loads(raw or b"{}")
            code = self.make_code(body.get("scope", "full"))
            self.last_code = code
            pairing = self.codes[code]["pairing_id"]
            return self._send(h, 200, {"pairing_id": pairing, "expires_in": 300, "code_length": 6,
                                       "scope": "full", "approval": "server-console"})
        if parts == ["pair", "claim"] and method == "POST":
            body = json.loads(raw or b"{}")
            pair = self.codes.pop(str(body.get("code", "")), None)
            if pair is None:
                return self._error(h, 401, "wrong_code", "That code is wrong or has expired")
            tok = self.add_token(pair["scope"])
            if self.dialect == "tape":
                restricted = pair["scope"] == "kids"
                return self._send(h, 200, {"token": tok, "device_id": "d_1",
                                           "scope": {"kind": "profile" if restricted else "admin",
                                                     "profile_id": "p2" if restricted else None,
                                                     "restricted": restricted, "cloud": not restricted}})
            return self._send(h, 200, {"token": tok, "token_type": "Bearer", "scope": pair["scope"],
                                       "device_id": "d1", "device_name": body.get("device_name", "")})
        # stream routes take a ticket in place of the header
        if parts and parts[0] == "stream" and len(parts) >= 2 and method in ("GET", "HEAD") and "ticket" in q:
            if self.tickets.get(q["ticket"]) != parts[1]:
                return self._error(h, 401, "unauthorized", "Bad ticket")
            scope = "full"
        if scope is None:
            return self._error(h, 401, "unauthorized", "Sign in with a valid token")
        if self.loading and parts == ["catalog"]:
            return self._send(h, 503, {"error": "library_loading", "message": "Reading the library"},
                              extra={"Retry-After": "5"})

        if parts == ["capabilities"]:
            if self.dialect == "tape":
                return self._send(h, 200, {"server": "tape-machine", "version": "0.9.0", "api_version": 1,
                                           "direct_play": True, "hls": True, "cloud_library": True,
                                           "subtitle_formats": ["srt", "vtt"], "story_maps": True,
                                           "scope": {"kind": "admin", "profile_id": None,
                                                     "restricted": scope == "kids", "cloud": scope != "kids"}})
            return self._send(h, 200, {"server": "marquee-server", "kind": "marquee-server", "name": self.name,
                                       "api": 1, "version": "3.9", "hls": True, "direct_play": True,
                                       "cloud_library": False, "scope": scope, "library_ready": True})
        if parts == ["catalog"]:
            return self._send(h, 200, self.catalog(scope, q.get("cursor")))
        if parts == ["profiles"]:
            profs = [p for p in self.profiles if scope == "full" or p["maturity"] == "kids"]
            return self._send(h, 200, {"profiles": profs})
        if len(parts) == 3 and parts[0] == "profiles" and parts[2] == "watch-state":
            store = self.watch.get(parts[1])
            if store is None:
                return self._error(h, 404, "profile_not_found", "No such profile")
            key = "title_id" if self.dialect == "tape" else "id"
            if method == "PUT":
                entries = json.loads(raw)["entries"]
                # tape-machined reads the body into typed entries: one without
                # its title_id fails the whole request; Marquee's server skips it
                if self.dialect == "tape" and any(not isinstance(e.get("title_id"), str) for e in entries):
                    return self._error(h, 422, "bad_request", "missing field `title_id`")
                # and a restricted profile's whole batch for one title above its level
                kids_profile = next(p for p in self.profiles if p["id"] == parts[1])["maturity"] == "kids"
                if self.dialect == "tape" and kids_profile and any(
                        not self.titles.get(e["title_id"], {}).get("kids") for e in entries):
                    return self._error(h, 404, "not_found", "Not found")
                for e in entries:
                    tid = e.get(key)
                    if tid not in self.titles:
                        continue
                    cur = store.get(tid)
                    if cur is None or e["updated_at"] > cur["updated_at"]:
                        store[tid] = {key: tid, **{k: e.get(k) for k in
                                                   ("position_ms", "duration_ms", "watched", "updated_at")}}
            return self._send(h, 200, {"profile_id": parts[1], "entries": list(store.values())})

        title = self.titles.get(parts[1]) if len(parts) > 1 else None
        if title is not None and scope == "kids" and not title["kids"]:
            title = None
        show = self.shows.get(parts[1]) if len(parts) > 1 else None
        if show is not None and scope == "kids" and not show["kids"]:
            show = None
        if parts[0] == "artwork" and len(parts) == 3:
            src = title or show
            path = src.get(parts[2]) if src else None
            if not path:
                return self._error(h, 404, "not_found", "No artwork")
            with open(path, "rb") as f:
                return self._send(h, 200, f.read(), "image/jpeg")
        if parts[0] == "subtitles" and title is not None:
            if len(parts) == 2:
                return self._send(h, 200, {"id": title["id"], "subtitles": self._subs(title)})
            if len(parts) == 3 and title.get("srt") and parts[2] in ("t0.srt", "0.srt"):
                with open(title["srt"], "rb") as f:
                    return self._send(h, 200, f.read(), "application/x-subrip")
        if parts[0] == "stream" and title is not None:
            if len(parts) == 3 and parts[2] == "ticket" and method == "POST":
                ticket = secrets.token_urlsafe(16)
                self.tickets[ticket] = title["id"]
                if self.dialect == "tape":
                    return self._send(h, 200, {"ticket": ticket, "expires_at": _iso(0),
                                               "direct_url": f"/api/v1/stream/{title['id']}?ticket={ticket}",
                                               "hls_url": f"/api/v1/stream/{title['id']}/hls/master.m3u8?ticket={ticket}"})
                return self._send(h, 200, {"ticket": ticket, "expires_in": 21600,
                                           "stream_url": f"/api/v1/stream/{title['id']}?ticket={ticket}"})
            if len(parts) == 2:
                return self._file(h, title["path"], method == "HEAD")
            if len(parts) == 4 and parts[2] == "hls":
                return self._send(h, 200, b"#EXTM3U\n#EXT-X-VERSION:3\n", "application/vnd.apple.mpegurl")
        return self._error(h, 404, "not_found", "Not found")

    def _file(self, h, path, head):
        with open(path, "rb") as f:
            data = f.read()
        rng = h.headers.get("Range")
        m = re.match(r"bytes=(\d+)-(\d*)", rng or "")
        if m:
            start = int(m.group(1))
            end = int(m.group(2)) if m.group(2) else len(data) - 1
            if start >= len(data):
                return self._send(h, 416, b"", "video/mp4", {"Content-Range": f"bytes */{len(data)}"}, head)
            chunk = data[start:end + 1]
            return self._send(h, 206, chunk, "video/mp4",
                              {"Accept-Ranges": "bytes", "Content-Range": f"bytes {start}-{end}/{len(data)}"}, head)
        return self._send(h, 200, data, "video/mp4", {"Accept-Ranges": "bytes"}, head)
