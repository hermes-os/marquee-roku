"""Finding the media servers: SSDP search, replies, device descriptions."""
import urllib.request

from brs_runner import run_brs


def test_ssdp_search_finds_every_server(imac, air):
    found = run_brs("discover", waitMs=2500)
    servers = {f["server"]["udn"]: f["server"] for f in found}
    assert servers == {
        imac.server()["udn"]: {k: imac.server()[k] for k in ("udn", "name", "location", "base", "control")},
        air.server()["udn"]: {k: air.server()[k] for k in ("udn", "name", "location", "base", "control")},
    }
    assert len(found) == 2  # one entry per server although each answers twice


def test_ssdp_reply_parsing():
    crlf = "\r\n"
    replies = [
        crlf.join(["HTTP/1.1 200 OK", "CACHE-CONTROL: max-age=1800",
                   "ST: urn:schemas-upnp-org:device:MediaServer:1",
                   "USN: uuid:abc::urn:schemas-upnp-org:device:MediaServer:1",
                   "LOCATION: http://192.168.1.20:53317/rootDesc.xml", "", ""]),
        # lower-case headers, LF line ends, extra spaces
        "HTTP/1.1 200 OK\nlocation:   http://10.0.0.9:8200/desc.xml \nst: urn:schemas-upnp-org:device:MediaServer:1\n\n",
        "NOTIFY * HTTP/1.1\r\nLOCATION: http://x/\r\n\r\n",                       # not a search reply
        "HTTP/1.1 200 OK\r\nST: urn:schemas-upnp-org:device:MediaServer:1\r\n\r\n",  # no location
        "HTTP/1.1 200 OK\r\nST: urn:schemas-upnp-org:device:MediaRenderer:1\r\nLOCATION: http://tv/\r\n\r\n",
        "",
    ]
    got = run_brs("ssdp_parse", replies=replies)
    assert got[0] == {"location": "http://192.168.1.20:53317/rootDesc.xml",
                      "usn": "uuid:abc::urn:schemas-upnp-org:device:MediaServer:1",
                      "st": "urn:schemas-upnp-org:device:MediaServer:1"}
    assert got[1]["location"] == "http://10.0.0.9:8200/desc.xml"
    assert got[2:] == [None, None, None, None]


def test_device_description(imac):
    xml = urllib.request.urlopen(imac.location).read().decode()
    got = run_brs("describe", xml=xml, location=imac.location)
    assert got == {k: imac.server()[k] for k in ("udn", "name", "location", "base", "control")}

    def desc(service_xml, extra=""):
        return ('<?xml version="1.0"?><root xmlns="urn:schemas-upnp-org:device-1-0">' + extra +
                "<device><deviceType>urn:schemas-upnp-org:device:MediaServer:1</deviceType>"
                "<friendlyName>Movie Night</friendlyName><UDN>uuid:1234</UDN><serviceList>" +
                service_xml + "</serviceList></device></root>")

    cd = "<service><serviceType>urn:schemas-upnp-org:service:ContentDirectory:1</serviceType><controlURL>{}</controlURL></service>"
    loc = "http://192.168.1.20:53317/rootDesc.xml"
    assert run_brs("describe", xml=desc(cd.format("ctl/CD")), location=loc)["control"] == "http://192.168.1.20:53317/ctl/CD"
    assert run_brs("describe", xml=desc(cd.format("http://192.168.1.20:9000/cd")), location=loc)["control"] == "http://192.168.1.20:9000/cd"
    based = run_brs("describe", xml=desc(cd.format("/cd"), "<URLBase>http://192.168.1.21:7000/</URLBase>"), location=loc)
    assert (based["base"], based["control"], based["name"], based["udn"]) == (
        "http://192.168.1.21:7000", "http://192.168.1.21:7000/cd", "Movie Night", "uuid:1234")
    renderer = "<service><serviceType>urn:schemas-upnp-org:service:AVTransport:1</serviceType><controlURL>/av</controlURL></service>"
    assert run_brs("describe", xml=desc(renderer), location=loc) is None
    assert run_brs("describe", xml="not xml", location=loc) is None
