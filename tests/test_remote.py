"""Streaming from a media server away from home: Marquee's media API
(/api/v1) at a Tailscale address, in both servers' dialects (Tape Machine's
tape-machined and Marquee's own server), and a DLNA server reached by its
address. The channel's own CatalogTask, Api and rule code runs under
brs-cli against tests/mock_api.py, which serves the iMac's fixture library.
"""
import copy
import json
import urllib.request

import pytest

from brs_runner import ART_SOURCES, run_brs, run_brs_out
from expect import episode_id, movie_id, sha8


def settings(url, tok="", kind="api", name="", mode="custom", **extra):
    cfg = {"v": 1, "mode": mode, "cur": url if mode == "custom" else "",
           "servers": [{"url": url, "name": name, "kind": kind, "tok": tok, "scope": "full"}],
           "cc": "last", "audio": "original"}
    cfg.update(extra)
    return json.dumps(cfg)


def api_task(scans, cfg, cache=None, full=False, refresh_at=0):
    return run_brs_out("api_task", scans=scans, settings=cfg, cache=cache, full=full, refreshAt=refresh_at)


def ids_of(cat):
    eps = {e["id"]: (e["s"], e["e"]) for s in cat["shows"] for season in s["seasons"] for e in season["eps"]}
    return ({m["id"]: (m["title"], m["year"]) for m in cat["movies"]},
            {s["id"]: (s["title"], s["year"]) for s in cat["shows"]}, eps)


@pytest.fixture(scope="module")
def dlna_catalog(imac):
    return run_brs("scan", server=imac.server(), pageSize=100)["catalog"]


@pytest.mark.parametrize("dialect", ["tape", "marquee"])
def test_a_remote_server_publishes_the_same_titles_under_the_same_ids(dialect, tape_api, marquee_api, dlna_catalog):
    """Watch progress follows a title between the home DLNA server and the
    same library over Tailscale: every movie, show and episode has the id the
    DLNA scan gives it."""
    api = tape_api if dialect == "tape" else marquee_api
    tok = api.add_token()
    before = len(api.requests)
    r, out = api_task(2, settings(api.url, tok, name="Living Room"), full=True)
    cold, first, second = r["steps"]
    assert cold["published"] is None
    assert cold["status"] == {"state": "searching", "name": f"Living Room (100.101.102.103:{api.port})", "mode": "custom"}
    pub = first["published"]
    assert pub["src"] == "api" and pub["root"] == api.url and pub["fromCache"] is False
    assert first["status"]["state"] == "ok"
    cat = pub["catalog"]
    assert ids_of(cat) == ids_of(dlna_catalog)
    # a second look asks for what changed since (the cursor): nothing, so
    # nothing is published again
    assert second["published"] is None and second["status"]["state"] == "ok"
    assert any("cursor=" in path for _, path, _ in api.requests[-3:])
    assert r["cached"]
    # the server's own ids are kept for its URLs; pictures come through ArtTask
    up = next(m for m in cat["movies"] if m["title"] == "Up")
    assert up["rid"] == api.titles[up["rid"]]["id"] and up["video"] == "/api/v1/stream/" + up["rid"]
    assert up["poster"] == f"mqart:{up['rid']}:poster" and up["fanart"] == f"mqart:{up['rid']}:fanart"
    pilot = next(e for s in cat["shows"] if s["title"] == "Bob's Show" for season in s["seasons"] for e in season["eps"]
                 if (e["s"], e["e"]) == (1, 1))
    assert pilot["fmt"] == "mkv" and pilot["srt"] == "/api/v1/subtitles/" + pilot["rid"]
    assert pilot["thumb"] == f"mqart:{pilot['rid']}:thumb"
    # the token went only in the Authorization header, never in a URL or the console
    assert tok not in out
    mine = api.requests[before:]
    assert all(tok not in path for _, path, _ in mine)
    assert all(h.get("Authorization") == "Bearer " + tok for _, p, h in mine if "/catalog" in p)


def test_an_unreachable_server_keeps_the_cached_library(tape_api):
    """Tailscale down or the tunnel dropped: the cached catalog stays on
    screen, the header names the server, nothing is published or deleted."""
    tok = tape_api.add_token()
    r, _ = api_task(1, settings(tape_api.url, tok, name="Tape Machine"), full=True)
    cache = r["steps"][1]["published"]["catalog"]
    dead = "http://100.101.102.103:8499"
    cache = copy.deepcopy(cache)
    cache["root"] = dead
    cache["server"] = {"udn": "api:" + dead, "name": "Tape Machine", "location": dead, "kind": "api"}
    r, _ = api_task(2, settings(dead, tok, name="Tape Machine"), cache=cache)
    cold, scan, again = r["steps"]
    assert cold["published"]["fromCache"] is True and cold["published"]["size"] == cache["size"]
    want = {"state": "offline", "name": "Tape Machine (100.101.102.103:8499)", "mode": "custom"}
    assert scan["published"] is None and scan["status"] == want
    assert again["published"] is None and again["status"] == want
    assert r["cached"]


def test_a_server_with_part_of_its_library_offline_never_shrinks_the_library(tape_api, dlna_catalog):
    tok = tape_api.add_token()
    cache = copy.deepcopy(dlna_catalog)
    cache["src"] = "dlna"
    tape_api.offline_half = True
    try:
        r, _ = api_task(1, settings(tape_api.url, tok), cache=cache)
    finally:
        tape_api.offline_half = False
    assert r["steps"][1]["published"] is None
    assert r["steps"][1]["status"]["state"] == "partial"


def test_a_server_still_reading_its_library_is_asked_again(marquee_api):
    tok = marquee_api.add_token()
    marquee_api.loading = True
    try:
        r, _ = api_task(1, settings(marquee_api.url, tok))
    finally:
        marquee_api.loading = False
    assert r["steps"][1]["published"] is None and r["steps"][1]["status"]["state"] == "searching"


def test_an_unpaired_tv_is_told_to_pair_and_keeps_what_it_has(tape_api, dlna_catalog):
    cache = copy.deepcopy(dlna_catalog)
    r, _ = api_task(1, settings(tape_api.url, ""), cache=cache)
    assert r["steps"][1]["published"] is None
    assert r["steps"][1]["status"]["state"] == "unauthorized"
    r, _ = api_task(1, settings(tape_api.url, "mq_not-a-token-this-server-knows"), cache=cache)
    assert r["steps"][1]["published"] is None and r["steps"][1]["status"]["state"] == "unauthorized"


def test_a_kids_device_gets_only_kids_titles(tape_api):
    """A Kids-scoped token: the server sends only Kids titles, so nothing
    else reaches the TV at all (the channel's own Kids gate is on top)."""
    tok = tape_api.add_token("kids")
    r, _ = api_task(1, settings(tape_api.url, tok), full=True)
    cat = r["steps"][1]["published"]["catalog"]
    assert [m["title"] for m in cat["movies"]] == ["Kids Film"]
    assert [s["title"] for s in cat["shows"]] == ["Bluey"]
    # and a grown-up title's stream is refused to it
    adult = next(t for t in tape_api.titles.values() if not t["kids"])
    req = urllib.request.Request(f"{tape_api.url}/api/v1/stream/{adult['id']}/ticket", method="POST", data=b"{}",
                                 headers={"Authorization": "Bearer " + tok})
    with pytest.raises(urllib.error.HTTPError) as err:
        urllib.request.urlopen(req, timeout=5)
    assert err.value.code == 404


def test_refresh_reads_the_whole_library_again_and_republishes(tape_api):
    tok = tape_api.add_token()
    r, _ = api_task(3, settings(tape_api.url, tok), refresh_at=3)
    _, first, unchanged, refreshed = r["steps"]
    assert first["published"] is not None and unchanged["published"] is None
    assert refreshed["published"]["sig"] == first["published"]["sig"]


def test_a_dlna_server_by_its_address(imac):
    """A DLNA server is a custom source too (a remote minidlna at a Tailscale
    or subnet-routed address): no SSDP, no token."""
    r, _ = api_task(1, settings(imac.base, kind=""), full=True)
    pub = r["steps"][1]["published"]
    assert pub["src"] == "dlna" and pub["udn"] == imac.server()["udn"] and pub["size"] > 800
    assert r["steps"][1]["status"]["state"] == "ok"


def test_connection_test_readout(tape_api, marquee_api, imac):
    tok = tape_api.add_token()
    p = run_brs("probe", rec={"url": tape_api.url, "tok": tok})
    assert p["reach"] and p["kind"] == "api" and p["server"] == "tape-machine" and p["auth"] == "ok"
    assert (p["movies"], p["shows"], p["episodes"]) == (607, 3, 206)
    assert p["version"] == "0.9.0" and p["scope"] == "full" and p["ms"] >= 0
    p = run_brs("probe", rec={"url": marquee_api.url, "tok": ""})
    assert p["reach"] and p["server"] == "marquee-server" and p["auth"] == "needed"
    p = run_brs("probe", rec={"url": marquee_api.url, "tok": "mq_wrong-token-for-this-server"})
    assert p["auth"] == "refused"
    p = run_brs("probe", rec={"url": imac.base, "tok": ""})
    assert p["reach"] and p["kind"] == "dlna" and p["name"] == "Fixture iMac"
    p = run_brs("probe", rec={"url": "http://100.101.102.103:8499", "tok": ""})
    assert not p["reach"] and p["error"] == "No answer from 100.101.102.103:8499."


def test_pairing_with_a_code(marquee_api, tape_api):
    """Marquee's server shows a code on its console; Tape Machine's owner
    makes one. Either way the TV trades six digits for its token, keeps it
    in the settings and never prints it."""
    # Marquee: the TV starts the pairing, the code shows on the server's console
    r, out = run_brs_out("pair", url=marquee_api.url, code=None)
    assert r["started"] is True and r["ok"] is False  # no code typed yet
    code = marquee_api.last_code
    r, out = run_brs_out("pair", url=marquee_api.url, code=code)
    assert r["ok"] and r["scope"] == "full" and r["tokLen"] > 20 and r["saved"] == 1
    for tok in marquee_api.tokens:
        assert tok not in out
    # Tape Machine: only the owner starts a pairing; the TV just claims
    code = tape_api.make_code("kids")
    r, out = run_brs_out("pair", url=tape_api.url, code=code)
    assert r["started"] is False and r["ok"] and r["scope"] == "kids"
    for tok in tape_api.tokens:
        assert tok not in out
    bad = run_brs("wrong_code", url=tape_api.url)
    assert bad["ok"] is False and bad["error"] == "That code is wrong or has expired." and bad["tok"] == ""


@pytest.mark.parametrize("dialect", ["tape", "marquee"])
def test_a_stream_ticket_and_subtitles(dialect, tape_api, marquee_api):
    api = tape_api if dialect == "tape" else marquee_api
    tok = api.add_token()
    pilot = next(t for t in api.titles.values() if t["kind"] == "episode" and t.get("srt"))
    r, out = run_brs_out("ticket", url=api.url, tok=tok, rid=pilot["id"])
    tk = r["ticket"]
    assert tk["ok"] and tk["direct"].startswith(f"{api.url}/api/v1/stream/{pilot['id']}?ticket=")
    assert tk["hls"].startswith(f"{api.url}/api/v1/stream/{pilot['id']}/hls/master.m3u8?ticket=")
    assert r["redacted"] == f"{api.url}/api/v1/stream/{pilot['id']}?ticket=[redacted]"
    assert "Hello from the sidecar" in r["text"]
    # the native player's request: no header, the ticket opens the file in ranges
    req = urllib.request.Request(tk["direct"], headers={"Range": "bytes=0-99"})
    with urllib.request.urlopen(req, timeout=5) as resp:
        assert resp.status == 206 and len(resp.read()) == 100
    assert tok not in out


@pytest.mark.parametrize("dialect", ["tape", "marquee"])
def test_watch_state_goes_both_ways_and_the_newer_wins(dialect, tape_api, marquee_api):
    api = tape_api if dialect == "tape" else marquee_api
    tok = api.add_token()
    movies = [t for t in api.titles.values() if t["kind"] == "movie"][:3]
    rids = {sha8("local" + str(i)): t["id"] for i, t in enumerate(movies)}
    by_rid = {v: k for k, v in rids.items()}
    a, b, c = list(rids)
    ws = {a: {"p": 1800, "d": 5400, "w": 0, "t": 1790000000},
          b: {"p": 0, "d": 5000, "w": 1, "t": 1790000100}}
    # this TV has something newer for b and something older for a
    local = {a: {"p": 60, "d": 5400, "w": 0, "t": 1780000000},
             b: {"p": 2500, "d": 5000, "w": 0, "t": 1799000000}}
    r = run_brs("watch_sync", url=api.url, tok=tok, profile="main", ws=ws, ids=[a, b], rids=rids,
                byRid=by_rid, local=local)
    assert r["pid"] == "p1" and r["ok"]
    assert r["back"][a] == {"p": 1800, "d": 5400, "w": 0, "t": 1790000000}
    assert r["back"][b] == {"p": 0, "d": 5000, "w": 1, "t": 1790000100}
    assert r["changed"] == [a]
    assert r["merged"][a]["p"] == 1800 and r["merged"][b]["p"] == 2500
    key = "title_id" if dialect == "tape" else "id"
    stored = api.watch["p1"][rids[a]]
    assert stored[key] == rids[a] and stored["position_ms"] == 1800000


@pytest.mark.parametrize("dialect", ["tape", "marquee"])
def test_progress_from_the_tv_lands_and_mark_unwatched_sticks(dialect, tape_api, marquee_api):
    """The TV's own path, from the server the settings name to the server's
    store: the catalog, the library built from it, Details' marks, the push
    and the pull. Tape Machine refuses an entry without its title_id, so a
    push keyed for the other server would never land."""
    api = tape_api if dialect == "tape" else marquee_api
    tok = api.add_token()
    up = movie_id("Up (2009)")
    r = run_brs("watch_roundtrip", settings=settings(api.url, tok, name="Den"), profile="Main", maturity=3, id=up,
                now=1797400000, acts=["watch", "push", "unwatch", "push", "pull", "push"])
    assert r["pid"] == "p1"
    rid = r["rid"]
    watch, push1, unwatch, push2, pull, push3 = r["steps"]
    assert watch["watched"] is True
    assert push1["sent"] == 1 and push1["ok"] is True
    assert unwatch["watched"] is False and unwatch["state"] is False and unwatch["ws"]["t"] > watch["ws"]["t"]
    # the cleared mark goes out, newer than the watched one, and is stored
    assert push2["sent"] == 1 and push2["ok"] is True
    key = "title_id" if dialect == "tape" else "id"
    stored = api.watch["p1"][rid]
    assert stored[key] == rid and stored["watched"] is False and stored["position_ms"] == 0
    # the server's copy no longer marks it watched again (other titles in this
    # profile's store come from the other tests)
    assert up not in pull["changed"] and pull["watched"] is False and pull["state"] is False
    assert push3["sent"] == 0


def test_a_kids_profile_sends_only_what_it_may_see(tape_api):
    """A record a Kids profile made at home of a title the server rates
    above Kids stays on the TV: Tape Machine refuses a restricted profile's
    whole batch for one such entry, and the Kids title's progress must land."""
    tok = tape_api.add_token()
    kids = movie_id("Kids Film (2010)")
    r = run_brs("watch_roundtrip", settings=settings(tape_api.url, tok), profile="Kids", maturity=0, id=kids,
                before=[movie_id("Up (2009)")], now=1797500000, acts=["watch", "push"])
    assert r["pid"] == "p2"
    _, push = r["steps"]
    assert push["sent"] == 1 and push["ok"] is True
    assert tape_api.watch["p2"][r["rid"]]["watched"] is True
    up_rid = next(t["id"] for t in tape_api.titles.values() if t["kind"] == "movie" and t["folder"] == "Up (2009)")
    assert up_rid not in tape_api.watch["p2"]


def test_a_picture_deleted_from_the_folder_is_fetched_again(tape_api):
    """ArtTask keeps the newest pictures in tmp: and deletes older ones; a
    card scrolled back to one gets it downloaded again, not a deleted file.
    A download cancelled half way leaves nothing to be taken for a picture."""
    tok = tape_api.add_token()
    rids = sorted(t["id"] for t in tape_api.titles.values() if t["kind"] == "movie" and t.get("poster"))[:4]
    assert len(rids) == 4
    keys = [f"mqart:{rid}:poster" for rid in rids]
    r = run_brs("art", sources=ART_SOURCES, settings=settings(tape_api.url, tok), url=tape_api.url, keys=keys,
                maxFiles=3)
    assert all(f["exists"] for f in r["first"]), r["first"]
    assert r["files"] == 3
    assert r["again"] == {"uri": r["first"][0]["uri"], "exists": True}
    assert r["cancelPath"] == r["first"][1]["uri"]
    assert r["leftAfterCancel"] is False
    assert r["afterCancel"] == {"uri": r["first"][1]["uri"], "exists": True}


def test_settings_and_watch_state_keep_to_their_own_registry_budgets():
    r = run_brs("registry_budget", count=400)
    assert r["settings"] <= r["settingsBudget"] == 2000
    assert r["watch"] <= r["watchBudget"] == 11000
    assert r["settings"] + r["watch"] <= 13000
    assert r["current"] and 1 <= r["servers"] <= 4
