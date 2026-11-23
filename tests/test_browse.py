"""Browsing folders: paging, escaping, misbehaving servers."""
import pytest

from brs_runner import run_brs
from proxy import ControlProxy


def folder_id(server, *path):
    """Object id of a folder below the library root, found with the channel's code."""
    root = run_brs("findroot", server=server, pageSize=100)
    assert root["state"] == "ok"
    oid = root["movies"] if path[0] == "MOVIES" else root["tv"]
    for name in path[1:]:
        kids = run_brs("browse", server=server, objectId=oid, pageSize=100)
        oid = next(k["id"] for k in kids if k["folder"] and k["title"] == name)
    return oid


@pytest.fixture(scope="module")
def action(imac):
    return folder_id(imac.server(), "MOVIES", "Action")


@pytest.fixture(scope="module")
def proxy(imac):
    p = ControlProxy("10.77.0.1", 8300, imac.control)
    yield p
    p.close()


def action_names(imac):
    return {rel.split("/")[3] for rel, _ in imac.spec if rel.startswith("Tape-Machine/MOVIES/Action/")}


@pytest.mark.parametrize("page", [7, 100, 1000])
def test_large_folder_every_object_once(imac, action, page):
    kids = run_brs("browse", server=imac.server(), objectId=action, pageSize=page)
    assert len(kids) == 600
    assert len({k["id"] for k in kids}) == 600
    assert {k["title"] for k in kids} == action_names(imac)


def test_large_season_every_episode_once(imac):
    season = folder_id(imac.server(), "TV", "Big Show (2005)", "Season 1")
    kids = run_brs("browse", server=imac.server(), objectId=season, pageSize=13)
    assert sorted(k["title"] for k in kids) == sorted(f"Big Show - S01E{e:03d} - Part {e}" for e in range(1, 201))


def test_overlapping_pages_lose_nothing(imac, action, proxy):
    proxy.set("overlap")
    kids = run_brs("browse", server=imac.server(control=proxy.control), objectId=action, pageSize=50)
    assert len(kids) == 600 and {k["title"] for k in kids} == action_names(imac)


def test_server_capping_pages_without_totals(imac, action, proxy):
    proxy.set("cap:30")
    kids = run_brs("browse", server=imac.server(control=proxy.control), objectId=action, pageSize=100)
    assert len(kids) == 600 and {k["title"] for k in kids} == action_names(imac)


def test_server_dying_mid_folder_is_a_failure_not_a_short_folder(imac, action, proxy):
    proxy.set("die-after:3")
    assert run_brs("browse", server=imac.server(control=proxy.control), objectId=action, pageSize=50) is None


def test_names_escape_both_ways(imac):
    from fixture import ODD_MOVIES
    comedy = folder_id(imac.server(), "MOVIES", "Comedy")
    titles = {k["title"] for k in run_brs("browse", server=imac.server(), objectId=comedy, pageSize=100)}
    assert set(ODD_MOVIES) <= titles

    body = run_brs("browse_body", objectId='64$1&2<3>"4\'')
    assert "<ObjectID>64$1&amp;2&lt;3&gt;&quot;4&apos;</ObjectID>" in body

    didl = ('<DIDL-Lite xmlns="urn:schemas-upnp-org:metadata-1-0/DIDL-Lite/" xmlns:dc="http://purl.org/dc/elements/1.1/">'
            '<container id="a&amp;b" childCount="1"><dc:title>Rock &amp; Roll &lt;Live&gt; Café 🎸</dc:title></container>'
            '</DIDL-Lite>')
    escaped = didl.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
    envelope = ('<?xml version="1.0"?><s:Envelope xmlns:s="http://schemas.xmlsoap.org/soap/envelope/"><s:Body>'
                '<u:BrowseResponse xmlns:u="urn:schemas-upnp-org:service:ContentDirectory:1"><Result>' + escaped +
                '</Result><NumberReturned>1</NumberReturned><TotalMatches>1</TotalMatches></u:BrowseResponse></s:Body></s:Envelope>')
    parsed = run_brs("parse_browse", text=envelope)
    assert parsed["entries"][0]["title"] == "Rock & Roll <Live> Café 🎸"
    assert parsed["entries"][0]["id"] == "a&b"
    # CDATA-wrapped Result, as some servers send it
    cdata = envelope.replace(escaped, "<![CDATA[" + didl + "]]>")
    assert run_brs("parse_browse", text=cdata)["entries"][0]["title"] == "Rock & Roll <Live> Café 🎸"
    assert run_brs("parse_browse", text="<html>busy</html>") is None
