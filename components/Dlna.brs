' UPnP/DLNA client: SSDP discovery, device description, ContentDirectory
' Browse with paging. The parsers (ssdpParseReply, dlnaParseDescription,
' dlnaParseBrowse) take plain text so tests can feed them recorded replies.
' Everything here blocks, so it runs on the CatalogTask thread only.

function ssdpSearchText() as string
    crlf = Chr(13) + Chr(10)
    return "M-SEARCH * HTTP/1.1" + crlf + "HOST: 239.255.255.250:1900" + crlf + "MAN: " + Chr(34) + "ssdp:discover" + Chr(34) + crlf + "MX: 2" + crlf + "ST: urn:schemas-upnp-org:device:MediaServer:1" + crlf + crlf
end function

' An M-SEARCH reply -> { location, usn, st }, or invalid when it is not a
' 200 reply with a LOCATION. Header names are case-insensitive.
function ssdpParseReply(text as dynamic) as dynamic
    if text = invalid or text = "" then return invalid
    lines = text.Split(Chr(10))
    first = UCase(lines[0].Trim())
    if Left(first, 5) <> "HTTP/" or first.Instr(" 200") < 0 then return invalid
    out = { location: "", usn: "", st: "" }
    for i = 1 to lines.Count() - 1
        ln = lines[i].Trim()
        c = ln.Instr(":")
        if c > 0 then
            name = LCase(Left(ln, c).Trim())
            if name = "location" or name = "usn" or name = "st" then out[name] = Mid(ln, c + 2).Trim()
        end if
    end for
    if out.location = "" then return invalid
    if out.st <> "" and LCase(out.st).Instr("mediaserver") < 0 then return invalid
    return out
end function

' A UDP socket bound to a local port for the replies (the first free one of a
' few); unbound if none is free, which still works where sending binds.
function ssdpSocket() as object
    for p = 47810 to 47829
        sock = CreateObject("roDatagramSocket")
        local = CreateObject("roSocketAddress")
        local.SetPort(p)
        if sock.SetAddress(local) then return sock
        sock.Close()
    end for
    return CreateObject("roDatagramSocket")
end function

' Multicasts M-SEARCH (twice, UDP is lossy) and collects replies for waitMs.
' Returns the replies, one per LOCATION.
function ssdpDiscover(waitMs as integer) as object
    found = []
    seen = {}
    port = CreateObject("roMessagePort")
    addr = CreateObject("roSocketAddress")
    addr.SetAddress("239.255.255.250:1900")
    sock = ssdpSocket()
    sock.SetMessagePort(port)
    sock.SetSendToAddress(addr)
    sock.NotifyReadable(true)
    msg = ssdpSearchText()
    sock.SendStr(msg)
    resent = false
    clock = CreateObject("roTimespan")
    clock.Mark()
    while clock.TotalMilliseconds() < waitMs
        if not resent and clock.TotalMilliseconds() >= 600 then
            sock.SendStr(msg)
            resent = true
        end if
        ev = Wait(200, port)
        if type(ev) = "roSocketEvent" then
            while sock.IsReadable()
                r = ssdpParseReply(sock.ReceiveStr(8192))
                if r <> invalid and not seen.DoesExist(r.location) then
                    seen[r.location] = true
                    found.Push(r)
                end if
            end while
        end if
    end while
    sock.Close()
    return found
end function

' One HTTP request with a deadline: { code, body }. code is negative when the
' request could not be made (-1) or timed out (-2). body = invalid means GET.
function httpRequest(url as string, body as dynamic, headers as object, timeoutMs as integer) as object
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.RetainBodyOnError(true)
    for each h in headers
        xfer.AddHeader(h[0], h[1])
    end for
    if body = invalid then
        ok = xfer.AsyncGetToString()
    else
        ok = xfer.AsyncPostFromString(body)
    end if
    if not ok then return { code: -1, body: "" }
    ev = Wait(timeoutMs, port)
    if type(ev) = "roUrlEvent" then
        text = ev.GetString()
        if text = invalid then text = ""
        return { code: ev.GetResponseCode(), body: text }
    end if
    xfer.AsyncCancel()
    return { code: -2, body: "" }
end function

' httpRequest with retries for transport failures and server errors.
function httpRetry(url as string, body as dynamic, headers as object, timeoutMs as integer, tries as integer) as object
    r = { code: -1, body: "" }
    for i = 1 to tries
        r = httpRequest(url, body, headers, timeoutMs)
        if r.code >= 200 and r.code < 500 then return r
        if i < tries then Sleep(500 * i)
    end for
    return r
end function

' "http://10.0.0.5:8200/rootDesc.xml" -> "http://10.0.0.5:8200"
function urlOrigin(url as string) as string
    s = url.Instr("://")
    if s < 0 then return ""
    slash = url.Instr(s + 3, "/")
    if slash < 0 then return url
    return Left(url, slash)
end function

' --- XML helpers: match element names by local name, ignoring prefix and case ---

function xmlLocal(name as string) as string
    c = name.Instr(":")
    if c >= 0 then return LCase(Mid(name, c + 2))
    return LCase(name)
end function

function xmlKids(el as object, localName as string) as object
    out = []
    kids = el.GetChildElements()
    if kids = invalid then return out
    want = LCase(localName)
    for each k in kids
        if xmlLocal(k.GetName()) = want then out.Push(k)
    end for
    return out
end function

function xmlChildText(el as object, localName as string) as string
    kids = xmlKids(el, localName)
    if kids.Count() = 0 then return ""
    return kids[0].GetText().Trim()
end function

' Depth-first search for the first element with this local name (el included).
function xmlFind(el as object, localName as string) as dynamic
    if xmlLocal(el.GetName()) = LCase(localName) then return el
    kids = el.GetChildElements()
    if kids = invalid then return invalid
    for each k in kids
        hit = xmlFind(k, localName)
        if hit <> invalid then return hit
    end for
    return invalid
end function

function xmlFindAll(el as object, localName as string, out as object) as object
    if xmlLocal(el.GetName()) = LCase(localName) then out.Push(el)
    kids = el.GetChildElements()
    if kids <> invalid then
        for each k in kids
            xmlFindAll(k, localName, out)
        end for
    end if
    return out
end function

function xmlEscape(s as string) as string
    return s.Replace("&", "&amp;").Replace("<", "&lt;").Replace(">", "&gt;").Replace(Chr(34), "&quot;").Replace("'", "&apos;")
end function

function attrOr(attrs as object, name as string) as string
    if attrs <> invalid and attrs.DoesExist(name) then return attrs[name]
    return ""
end function

' Device description -> { udn, name, location, base, control }, or invalid when
' the device has no ContentDirectory service.
function dlnaParseDescription(xmlText as string, location as string) as dynamic
    x = CreateObject("roXMLElement")
    if xmlText = "" or not x.Parse(xmlText) then return invalid
    dev = xmlFind(x, "device")
    if dev = invalid then return invalid
    base = urlOrigin(location)
    urlBase = xmlChildText(x, "URLBase")
    if urlBase <> "" then base = urlOrigin(urlBase)
    control = ""
    for each svc in xmlFindAll(x, "service", [])
        if control = "" and LCase(xmlChildText(svc, "serviceType")).Instr("contentdirectory") >= 0 then
            control = xmlChildText(svc, "controlURL")
        end if
    end for
    if control = "" or base = "" then return invalid
    if LCase(Left(control, 4)) <> "http" then
        if Left(control, 1) <> "/" then control = "/" + control
        control = base + control
    end if
    udn = xmlChildText(dev, "UDN")
    if udn = "" then udn = location
    return { udn: udn, name: xmlChildText(dev, "friendlyName"), location: location, base: base, control: control }
end function

function dlnaDescribe(location as string) as dynamic
    r = httpRetry(location, invalid, [], 5000, 2)
    if r.code <> 200 then return invalid
    return dlnaParseDescription(r.body, location)
end function

function dlnaBrowseBody(objectId as string, start as integer, count as integer) as string
    return "<?xml version=""1.0"" encoding=""utf-8""?><s:Envelope xmlns:s=""http://schemas.xmlsoap.org/soap/envelope/"" s:encodingStyle=""http://schemas.xmlsoap.org/soap/encoding/""><s:Body><u:Browse xmlns:u=""urn:schemas-upnp-org:service:ContentDirectory:1""><ObjectID>" + xmlEscape(objectId) + "</ObjectID><BrowseFlag>BrowseDirectChildren</BrowseFlag><Filter>*</Filter><StartingIndex>" + start.ToStr() + "</StartingIndex><RequestedCount>" + count.ToStr() + "</RequestedCount><SortCriteria></SortCriteria></u:Browse></s:Body></s:Envelope>"
end function

' A BrowseResponse envelope -> { returned, total, entries }, or invalid when
' the reply is not one. Each entry:
'   { id, folder, title, video, size, srt, art, image, season, episode, date }
' video/srt/art/image are absolute URLs ("" when absent); season/episode are
' -1 unless the server reports them; date is dc:date in epoch seconds (0 when
' absent; minidlna gives a video's file date).
function dlnaParseBrowse(text as string) as dynamic
    env = CreateObject("roXMLElement")
    if text = "" or not env.Parse(text) then return invalid
    resp = xmlFind(env, "BrowseResponse")
    if resp = invalid then return invalid
    entries = []
    didlText = xmlChildText(resp, "Result")
    if didlText <> "" then
        didl = CreateObject("roXMLElement")
        if not didl.Parse(didlText) then return invalid
        kids = didl.GetChildElements()
        if kids <> invalid then
            for each k in kids
                nm = xmlLocal(k.GetName())
                if nm = "container" or nm = "item" then entries.Push(didlEntry(k, nm = "container"))
            end for
        end if
    end if
    return { returned: xmlChildText(resp, "NumberReturned").ToInt(), total: xmlChildText(resp, "TotalMatches").ToInt(), entries: entries }
end function

function didlEntry(el as object, folder as boolean) as object
    e = { id: attrOr(el.GetAttributes(), "id"), folder: folder, title: xmlChildText(el, "title"), video: "", size: 0, srt: "", art: "", image: "", season: -1, episode: -1, date: 0 }
    for each r in xmlKids(el, "res")
        url = r.GetText().Trim()
        ra = r.GetAttributes()
        parts = LCase(attrOr(ra, "protocolInfo")).Split(":")
        mime = ""
        if parts.Count() >= 3 then mime = parts[2]
        if Left(mime, 6) = "video/" then
            if e.video = "" then
                e.video = url
                e.size = Val(attrOr(ra, "size"))
            end if
        else if mime = "text/srt" or mime = "text/x-srt" or mime = "application/x-subrip" then
            if e.srt = "" then e.srt = url
        else if Left(mime, 6) = "image/" then
            if e.image = "" then e.image = url
        end if
    end for
    e.art = xmlChildText(el, "albumArtURI")
    if e.srt = "" then e.srt = xmlChildText(el, "CaptionInfoEx")
    if e.srt = "" then e.srt = xmlChildText(el, "CaptionInfo")
    if e.video <> "" and e.art = "" then e.art = e.image
    s = xmlChildText(el, "episodeSeason")
    if s <> "" then e.season = s.ToInt()
    n = xmlChildText(el, "episodeNumber")
    if n <> "" then e.episode = n.ToInt()
    e.date = dlnaDate(xmlChildText(el, "date"))
    return e
end function

' "2024-05-01T20:15:00" or "2024-05-01" -> epoch seconds (read as UTC); 0 when
' empty or not a date.
function dlnaDate(text as string) as integer
    t = text.Trim()
    rx = CreateObject("roRegex", "^\d{4}-\d{2}-\d{2}", "")
    if not rx.IsMatch(t) then return 0
    if Len(t) = 10 then t = t + "T00:00:00"
    dt = CreateObject("roDateTime")
    dt.FromISO8601String(t)
    secs = dt.AsSeconds()
    if secs < 0 then return 0
    return secs
end function

function dlnaBrowsePage(server as object, objectId as string, start as integer, count as integer) as dynamic
    headers = [["Content-Type", "text/xml; charset=""utf-8"""], ["SOAPACTION", """urn:schemas-upnp-org:service:ContentDirectory:1#Browse"""]]
    timeoutMs = 15000
    if server.DoesExist("timeoutMs") then timeoutMs = server.timeoutMs
    r = httpRetry(server.control, dlnaBrowseBody(objectId, start, count), headers, timeoutMs, 3)
    if r.code <> 200 then return invalid
    return dlnaParseBrowse(r.body)
end function

' Every child of one container across as many Browse pages as it takes, each
' object once. invalid when any page fails: the caller must never treat a
' partial folder as the whole.
function dlnaBrowseAll(server as object, objectId as string, pageSize as integer) as dynamic
    first = dlnaBrowseRun(server, objectId, pageSize)
    if first = invalid then return invalid
    if first.complete then return first.entries
    ' Fewer objects than the server said it holds. Read the folder again: one
    ' that changed under the scan answers differently and fails the scan; a
    ' server that simply over-counts gives the same answer twice.
    again = dlnaBrowseRun(server, objectId, pageSize)
    if again = invalid or again.entries.Count() <> first.entries.Count() then return invalid
    return again.entries
end function

' Pages until the server has nothing more: past TotalMatches only while
' objects are still missing (pages that overlapped), and to an empty page when
' the server does not say how many it holds (it may cap a page below
' pageSize).
function dlnaBrowseRun(server as object, objectId as string, pageSize as integer) as dynamic
    out = []
    seen = {}
    seen.SetModeCaseSensitive()
    start = 0
    total = 0
    for pages = 1 to 2000
        r = dlnaBrowsePage(server, objectId, start, pageSize)
        if r = invalid then return invalid
        n = r.entries.Count()
        total = r.total
        for each e in r.entries
            if not seen.DoesExist(e.id) then
                seen[e.id] = true
                out.Push(e)
            end if
        end for
        start = start + n
        if n = 0 then exit for
        if total > 0 and out.Count() >= total then exit for
    end for
    return { entries: out, complete: total = 0 or out.Count() >= total }
end function
