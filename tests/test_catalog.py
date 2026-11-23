"""Library layout to catalog: what the channel shows and plays."""
import calendar
import time
import urllib.request

import pytest

from brs_runner import run_brs
from expect import episode_id, expected_movies, sha8
from fixture import SRT, MiniDLNA, build_tree
from proxy import ControlProxy


@pytest.fixture(scope="module")
def scan(imac):
    r = run_brs("scan", server=imac.server(), pageSize=100)
    assert r["state"] == "ok"
    return r


@pytest.fixture(scope="module")
def proxy(imac):
    p = ControlProxy("10.77.0.1", 8301, imac.control)
    yield p
    p.close()


def fetch(cat, path):
    return urllib.request.urlopen(cat["root"] + path, timeout=10).read()


def test_movies_match_the_folders(imac, scan):
    cat = scan["catalog"]
    want = expected_movies(imac.spec)
    got = {m["id"]: m for m in cat["movies"]}
    assert set(got) == set(want)
    for mid, w in want.items():
        m = got[mid]
        assert (m["title"], m["year"], m["genre"], m["fmt"]) == (w["title"], w["year"], w["genre"], w["fmt"]), m
        assert (m["poster"] != "", m["fanart"] != "", m["srt"] != "") == (w["poster"], w["fanart"], w["srt"]), m
        assert m["video"].startswith("/")
    titles = [m["title"] for m in cat["movies"]]
    assert titles == sorted(titles, key=str.lower)
    assert cat["size"] == len(want) + 206
    assert cat["server"] == {k: imac.server()[k] for k in ("udn", "name", "location")}
    assert cat["root"] == imac.base


def test_file_dates_come_from_the_server(scan):
    # minidlna's dc:date for a video is the file's date: Recently Added and the
    # hero read it. The fixture files were made minutes ago (dates are local
    # time read as UTC, so allow a day either way).
    now = time.time()
    cat = scan["catalog"]
    eps = [e for s in cat["shows"] for season in s["seasons"] for e in season["eps"]]
    for entry in cat["movies"] + eps:
        assert abs(entry["mt"] - now) < 2 * 86400, entry
    didl = ('<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/">'
            '<item id="1"><dc:title>A</dc:title><dc:date>2024-05-01T20:15:00</dc:date></item>'
            '<item id="2"><dc:title>B</dc:title><dc:date>2019-12-25</dc:date></item>'
            '<item id="3"><dc:title>C</dc:title><dc:date>unknown</dc:date></item>'
            '<item id="4"><dc:title>D</dc:title></item></DIDL-Lite>')
    escaped = didl.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    envelope = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
                '<u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1"><Result>' + escaped +
                '</Result><NumberReturned>4</NumberReturned><TotalMatches>4</TotalMatches></u:BrowseResponse></s:Body></s:Envelope>')
    dates = [e["date"] for e in run_brs("parse_browse", text=envelope)["entries"]]
    assert dates == [calendar.timegm((2024, 5, 1, 20, 15, 0)), calendar.timegm((2019, 12, 25, 0, 0, 0)), 0, 0]


def test_shows_seasons_and_episodes(scan):
    shows = {s["title"]: s for s in scan["catalog"]["shows"]}
    assert list(shows) == ["Big Show", "Bluey", "Bob's Show"]
    big = shows["Big Show"]
    assert (big["year"], big["id"]) == (2005, sha8("TV/Big Show (2005)"))
    assert [s["n"] for s in big["seasons"]] == [1]
    eps = big["seasons"][0]["eps"]
    assert [(e["s"], e["e"], e["title"]) for e in eps] == [(1, n, f"Part {n}") for n in range(1, 201)]
    assert len({e["id"] for e in eps}) == 200

    bob = shows["Bob's Show"]
    assert bob["poster"] and bob["fanart"]
    assert [s["n"] for s in bob["seasons"]] == [1, 2, 10]  # numeric order; Specials is not a season
    got = [(e["s"], e["e"], e["title"], e["fmt"], e["thumb"] != "", e["srt"] != "", e["id"])
           for s in bob["seasons"] for e in s["eps"]]
    assert got == [
        (1, 1, "Pilot", "mkv", True, True, episode_id("Bob's Show", 1, 1)),
        (1, 2, "Second", "mp4", False, False, episode_id("Bob's Show", 1, 2)),
        # its title tag stands in for the file name; the server still knows S01E03
        (1, 3, "The Title Tag", "mp4", False, False, episode_id("Bob's Show", 1, 3)),
        (2, 7, "Seventh", "mp4", False, False, episode_id("Bob's Show", 2, 7)),
        (10, 1, "Much Later", "mp4", False, False, episode_id("Bob's Show", 10, 1)),
    ]
    bluey = shows["Bluey"]
    assert bluey["poster"] and bluey["fanart"] == ""


def test_urls_serve_the_library_files(imac, scan, samples):
    cat = scan["catalog"]
    by_title = {m["title"]: m for m in cat["movies"]}
    up = by_title["Up"]
    with open(samples["big"], "rb") as f:
        assert fetch(cat, up["video"]) == f.read()  # the feature, not the trailer beside it
    with open(samples["jpg"], "rb") as f:
        art = f.read()
    assert fetch(cat, up["poster"]) == art and fetch(cat, up["fanart"]) == art
    tom = by_title["Tom & Jerry's [Cut]"]
    assert fetch(cat, tom["srt"]).decode() == SRT
    # Up's sidecar is Up (2009).en.srt, which minidlna does not serve
    assert up["srt"] == ""
    pilot = next(s for s in cat["shows"] if s["title"] == "Bob's Show")["seasons"][0]["eps"][0]
    assert pilot["thumb"].startswith("/MediaItems/")  # the .jpg itself, not 160 px album art
    assert fetch(cat, pilot["thumb"]) == art
    assert fetch(cat, pilot["srt"]).decode() == SRT
    # seeking and resume read from the middle of the file: the server must honour ranges
    req = urllib.request.Request(cat["root"] + pilot["video"], headers={"Range": "bytes=1000-1999"})
    with urllib.request.urlopen(req, timeout=10) as r, open(samples["mkv"], "rb") as f:
        assert r.status == 206 and r.read() == f.read()[1000:2000]


def test_legacy_ids_map_to_the_new_ones(imac, scan):
    aliases = scan["aliases"]
    for mid, w in expected_movies(imac.spec).items():
        if w["video_kind"] != "tagged":  # a title tag hides the file name; the v4 cache covers those
            assert aliases[w["legacy"]] == mid
    assert aliases[sha8("TV/Bob's Show/Season 1/Bob's Show - S01E01 - Pilot.mkv")] == episode_id("Bob's Show", 1, 1)


def test_identity_does_not_depend_on_the_media_root(imac, air, scan):
    small = run_brs("scan", server=air.server(), pageSize=100)
    assert small["state"] == "ok" and small["catalog"]["size"] == 2
    ids = {m["title"]: m["id"] for m in small["catalog"]["movies"]}
    assert ids == {"Up": next(m["id"] for m in scan["catalog"]["movies"] if m["title"] == "Up")}
    assert small["catalog"]["shows"][0]["id"] == sha8("TV/Bob's Show")
    assert small["catalog"]["shows"][0]["seasons"][0]["eps"][0]["id"] == episode_id("Bob's Show", 1, 1)


def test_server_without_a_library(workdir, samples):
    media = f"{workdir}/bare/media"
    build_tree(media, [("Photos/beach.jpg", "jpg"), ("Home Videos/Birthday.mp4", "mp4")], samples)
    bare = MiniDLNA(f"{workdir}/bare", media, "Fixture Bare", 8202, "4d696e69-444c-164e-9d41-000000000003", "mq0")
    bare.start("10.77.0.1")
    try:
        assert run_brs("scan", server=bare.server(), pageSize=100) == {"state": "none"}
    finally:
        bare.stop()


def test_rescan_signature_is_stable_and_tracks_changes(imac, scan):
    again = run_brs("scan", server=imac.server(), pageSize=37)
    assert again["catalog"]["sig"] == scan["catalog"]["sig"]
    cat = again["catalog"]
    cat["shows"][0]["seasons"][0]["eps"][5]["thumb"] = "/AlbumArt/new.jpg"
    assert run_brs("signature", catalog=cat) != scan["catalog"]["sig"]


def test_slow_answer_is_retried_and_the_scan_completes(imac, scan, proxy):
    proxy.set("stall:40:3")
    r = run_brs("scan", server=imac.server(control=proxy.control, timeoutMs=1000), pageSize=100)
    assert r["state"] == "ok" and r["catalog"]["sig"] == scan["catalog"]["sig"]


@pytest.mark.parametrize("mode", ["die-after:150", "hang-after:150"])
def test_scan_that_stops_midway_publishes_nothing(imac, proxy, mode):
    proxy.set(mode)
    r = run_brs("scan", server=imac.server(control=proxy.control, timeoutMs=500), pageSize=100)
    assert r == {"state": "error"}
