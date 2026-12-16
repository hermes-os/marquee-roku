"""CatalogTask's loop: cold start, choosing a server, publishing, migration.

Each run is a fresh TV (empty registry and cache) prepared by the test, then
the task's own steps run against the live fixture servers.
"""
import copy

import pytest

from brs_runner import run_brs
from expect import episode_id, movie_id, sha8


def task(scans, remember=None, cache=None, legacy=None, watch=None, flags=None):
    return run_brs("task", scans=scans, remember=remember or {}, cache=cache, legacy=legacy, watch=watch or {},
                   flags=flags or {})


def decoded(raw):
    """A registry value "pos|dur|watched|touched" as the profile store holds it."""
    p, d, w, t = (int(x) for x in raw.split("|"))
    return {"p": 0 if w == 1 else p, "d": d, "w": w, "t": t // 60 * 60}


@pytest.fixture(scope="module")
def imac_catalog(imac):
    return run_brs("scan", server=imac.server(), pageSize=100)["catalog"]


def test_first_launch_picks_the_larger_library_then_publishes_only_changes(imac, air):
    legacy_up = sha8("MOVIES/Comedy/Up (2009)/Up (2009).mp4")
    legacy_tagged = sha8("MOVIES/Comedy/Tagged Film (2015)/Tagged Film (2015).mp4")
    legacy_ep = sha8("TV/Bob's Show/Season 1/Bob's Show S01E03.mp4")
    v4 = {"v": 4, "movies": [
        {"id": legacy_up, "dir": "MOVIES/Comedy/Up (2009)"},
        {"id": legacy_tagged, "dir": "MOVIES/Comedy/Tagged Film (2015)"},
    ], "shows": [{"dir": "TV/Bob's Show", "seasons": [{"n": 1, "eps": [{"id": legacy_ep, "s": 1, "e": 3}]}]}]}
    watch = {legacy_up: "3600|5400|0|1790000000", legacy_tagged: "0|1|1|1790000001",
             legacy_ep: "300|1300|0|1790000002"}
    r = task(2, legacy=v4, watch=watch, flags={"kidsmode": "1"})
    cold, first, second = r["steps"]
    assert cold["published"] is None and cold["status"]["state"] == "searching"
    assert first["published"]["udn"] == imac.server()["udn"]
    assert first["published"]["fromCache"] is False and first["published"]["root"] == imac.base
    assert first["status"] == {"state": "ok", "name": "Fixture iMac", "mode": "auto"}
    assert second["published"] is None and second["status"]["state"] == "ok"  # nothing changed
    assert r["remembered"] == {"udn": imac.server()["udn"], "location": imac.location}
    # USB-era watch state now sits under the path-free ids. (brs-cli also
    # lists section "marqueeflags" under "marquee": its keys have a dot.)
    assert {k: v for k, v in r["watch"].items() if "." not in k} == {movie_id("Up (2009)"): watch[legacy_up],
                          movie_id("Tagged Film (2015)"): watch[legacy_tagged],
                          episode_id("Bob's Show", 1, 3): watch[legacy_ep]}
    assert r["legacyLeft"] is False
    # then the profiles open: that history is the first adult profile's, under
    # the new ids, and the TV left in Kids mode starts on the Kids profile
    profiles = r["profiles"]
    assert [p["name"] for p in profiles["list"]] == ["Main", "Kids"]
    assert profiles["active"] == "b"
    assert profiles["watch"]["a"] == {movie_id("Up (2009)"): decoded(watch[legacy_up]),
                                      movie_id("Tagged Film (2015)"): decoded(watch[legacy_tagged]),
                                      episode_id("Bob's Show", 1, 3): decoded(watch[legacy_ep])}
    assert profiles["watch"]["b"] == {}
    assert r["legacyKeys"] == 0 and r["flagsLeft"] == 0


def test_cold_start_shows_the_cache_and_follows_a_moved_server(imac, imac_catalog):
    cache = copy.deepcopy(imac_catalog)
    cache["root"] = "http://10.77.0.99:8200"          # the address it had before DHCP moved it
    cache["server"]["location"] = "http://10.77.0.99:8200/rootDesc.xml"
    r = task(1, remember={"udn": imac.server()["udn"], "location": cache["server"]["location"]}, cache=cache)
    cold, scan = r["steps"]
    assert cold["published"] == {"udn": imac.server()["udn"], "size": cache["size"], "sig": cache["sig"],
                                 "root": "http://10.77.0.99:8200", "fromCache": True}
    assert cold["status"] == {"state": "searching", "name": "Fixture iMac", "mode": "auto"}
    assert scan["published"]["root"] == imac.base and scan["published"]["sig"] == cache["sig"]
    assert r["remembered"]["location"] == imac.location


def test_unreachable_library_keeps_the_cache_even_with_a_smaller_server_up(imac, imac_catalog):
    cache = copy.deepcopy(imac_catalog)
    cache["server"] = {"udn": "uuid:the-imac-is-off", "name": "iMac", "location": "http://10.77.0.1:8999/rootDesc.xml"}
    cache["size"] = 5000
    r = task(1, remember={"udn": "uuid:the-imac-is-off", "location": cache["server"]["location"]}, cache=cache)
    cold, scan = r["steps"]
    assert cold["published"]["fromCache"] is True
    assert scan["published"] is None
    assert scan["status"] == {"state": "offline", "name": "iMac", "mode": "auto"}
    assert r["remembered"]["udn"] == "uuid:the-imac-is-off"


def test_a_larger_library_replaces_the_remembered_small_one(imac, air):
    r = task(1, remember={"udn": air.server()["udn"], "location": air.location})
    assert r["steps"][1]["published"]["udn"] == imac.server()["udn"]
    assert r["remembered"]["udn"] == imac.server()["udn"]


def test_server_choice_rules():
    cases = [
        ({"results": [], "remembered": "", "cachedSize": 0}, ""),
        ({"results": [{"udn": "air", "size": 30}, {"udn": "imac", "size": 2900}], "remembered": "", "cachedSize": 0}, "imac"),
        ({"results": [{"udn": "air", "size": 30}, {"udn": "imac", "size": 2900}], "remembered": "imac", "cachedSize": 2900}, "imac"),
        # the library shrank (titles deleted): still the remembered server
        ({"results": [{"udn": "air", "size": 30}, {"udn": "imac", "size": 100}], "remembered": "imac", "cachedSize": 2900}, "imac"),
        ({"results": [{"udn": "air", "size": 30}, {"udn": "imac", "size": 2900}], "remembered": "air", "cachedSize": 30}, "imac"),
        # iMac off, Air on: keep showing the cached iMac catalog
        ({"results": [{"udn": "air", "size": 30}], "remembered": "imac", "cachedSize": 2900}, ""),
        ({"results": [{"udn": "nas", "size": 4000}], "remembered": "imac", "cachedSize": 2900}, "nas"),
        ({"results": [{"udn": "a", "size": 10}, {"udn": "b", "size": 10}], "remembered": "b", "cachedSize": 10}, "b"),
    ]
    assert run_brs("choose", cases=[c for c, _ in cases]) == [want for _, want in cases]
