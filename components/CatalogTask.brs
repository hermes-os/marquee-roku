' Keeps the catalog in step with the library, off the render thread.
'
' A cold start publishes the cached catalog at once. Then, in a loop, from
' the source the settings name (components/lib/Settings.brs):
'   automatic   find the home network's media servers (SSDP, plus the
'               remembered address), scan each, choose the library to show
'               (libChooseServer) and publish it only when it changed;
'   custom      the one configured server: Marquee's media API (/api/v1, a
'               Marquee server or Tape Machine over Tailscale, a subnet route
'               or an HTTPS tunnel), or a DLNA server reached by its address.
' A scan that does not finish publishes nothing. An unreachable server leaves
' the cached catalog and the watch state alone and is tried again after a
' pause, at once when the scene sets `kick` (a video would not load) or
' `config` (the settings changed). `refresh` (Refresh Catalog Cache) reads
' the whole library again and republishes it even when nothing changed;
' watch progress is never touched.
'
' status: { state, name, mode }. state is "searching" (no answer yet), "ok",
' "offline" (the chosen library cannot be reached), "unauthorized" (the
' server wants pairing), "partial" (part of the server's library is offline;
' a smaller view of it never replaces the cached catalog), or "empty" (the
' server answered with no titles; nothing is replaced). name says which
' server; mode is "auto" or "custom".

sub init()
    m.top.functionName = "scanLoop"
end sub

function cachePath() as string
    return "cachefs:/marquee-catalog-v5.json"
end function

function legacyCachePath() as string
    return "cachefs:/marquee-catalog.json"
end function

function readJson(path as string) as dynamic
    if not CreateObject("roFileSystem").Exists(path) then return invalid
    text = ReadAsciiFile(path)
    if text = invalid or text = "" then return invalid
    return ParseJson(text)
end function

sub setStatus(state as string, name as string)
    m.top.status = { state: state, name: name, mode: m.mode }
end sub

sub scanLoop()
    port = CreateObject("roMessagePort")
    m.top.observeField("kick", port)
    m.top.observeField("config", port)
    m.top.observeField("refresh", port)
    m.mode = "auto"
    m.src = ""
    m.force = false
    m.cursor = ""
    m.cursorUrl = ""
    migrateLegacy()
    shown = publishCache()
    if shown <> invalid and shown.src = "api" and shown.cursor <> invalid then
        m.cursor = shown.cursor
        m.cursorUrl = shown.root
    end if
    while true
        shown = scanFromSettings(shown)
        ' kicks that arrived during the scan are dropped; a settings change
        ' or a refresh is not: it scans again at once
        again = false
        msg = port.GetMessage()
        while msg <> invalid
            if noteMessage(msg) then again = true
            msg = port.GetMessage()
        end while
        if not again then
            ' offline: try again soon; changed: the server may still be
            ' indexing, look again shortly; settled: every half hour (a media
            ' API answers "unchanged" cheaply, so every five minutes)
            restMs = 20000
            st = m.top.status.state
            if st = "ok" or st = "partial" or st = "empty" then
                restMs = 30 * 60 * 1000
                if m.src = "api" then restMs = 5 * 60 * 1000
                if m.changed then restMs = 2 * 60 * 1000
            end if
            msg = Wait(restMs, port)
            if msg <> invalid then noteMessage(msg)
        end if
    end while
end sub

' True for a message that asks for a scan at once.
function noteMessage(msg as dynamic) as boolean
    if type(msg) <> "roSGNodeEvent" then return false
    f = msg.getField()
    if f = "refresh" then
        m.force = true
        m.cursor = ""
        return true
    end if
    return f = "config"
end function

function scanFromSettings(shown as dynamic) as dynamic
    cfg = setLoad(regStore("mq-settings"))
    rec = setCurrent(cfg)
    m.changed = false
    if rec = invalid then
        m.mode = "auto"
        m.src = "dlna"
        return scanOnce(shown)
    end if
    m.mode = "custom"
    if rec.kind = "dlna" then
        m.src = "dlna"
        return scanDlnaAt(shown, rec)
    end if
    m.src = "api"
    return scanApi(shown, rec)
end function

' Watch state saved by the USB build is keyed by drive paths; move it to the
' path-free ids once, using the USB build's own catalog cache. This runs
' before any catalog is published, and every scan re-keys again before it
' publishes: the scene moves that state into the first adult profile only
' once a catalog is here (Legacy.brs).
sub migrateLegacy()
    legacy = readJson(legacyCachePath())
    if legacy = invalid then return
    moved = legacyRekey(regStore("marquee"), libLegacyAliases(legacy))
    print "CATALOG: migrated "; moved; " USB watch entries"
    DeleteFile(legacyCachePath())
end sub

' Cold start: the cached catalog goes on screen before any network work.
function publishCache() as dynamic
    shown = readJson(cachePath())
    if shown <> invalid and (shown.v <> 5 or shown.movies = invalid or shown.shows = invalid or shown.server = invalid) then shown = invalid
    name = ""
    if shown <> invalid then
        if shown.src = invalid then shown.src = "dlna"
        shown.fromCache = true
        name = shown.server.name
        m.top.catalog = shown
        print "CATALOG: cache published sig="; shown.sig; " size="; shown.size
    end if
    rec = setCurrent(setLoad(regStore("mq-settings")))
    if rec <> invalid then
        m.mode = "custom"
        name = setServerLabel(rec)
    end if
    setStatus("searching", name)
    return shown
end function

' Publishes `cat` when it differs from what is on screen (or a refresh asked
' for it) and writes it to the cache. Returns what is on screen after.
function publish(shown as dynamic, cat as object) as object
    m.changed = shown = invalid
    if not m.changed then m.changed = cat.sig <> shown.sig or cat.server.udn <> shown.server.udn
    if m.changed or m.force or cat.root <> shown.root then
        cat.fromCache = false
        m.top.catalog = cat
        ok = WriteAsciiFile(cachePath(), FormatJson(cat))
        print "CATALOG: published sig="; cat.sig; " size="; cat.size; " cached="; ok
    else
        print "CATALOG: unchanged"
        cat = shown
    end if
    m.force = false
    return cat
end function

' ---------- automatic: the home network's media server ----------

function scanOnce(shown as dynamic) as dynamic
    sec = CreateObject("roRegistrySection", "libraryserver")
    remembered = ""
    if sec.Exists("udn") then remembered = sec.Read("udn")
    rememberedLoc = ""
    if sec.Exists("location") then rememberedLoc = sec.Read("location")
    name = ""
    cachedSize = 0
    if shown <> invalid then
        ' a library shown from a configured server never keeps the home
        ' network's own off the screen
        if shown.src <> "api" then
            name = shown.server.name
            cachedSize = shown.size
        end if
    end if

    scans = {}
    results = []
    clock = CreateObject("roTimespan")
    for each srv in findServers(rememberedLoc)
        clock.Mark()
        r = libScan(srv, 100)
        print "CATALOG: scan "; srv.name; " "; srv.location; " -> "; r.state; " ms="; clock.TotalMilliseconds()
        if r.state = "ok" then
            scans[srv.udn] = r
            results.Push({ udn: srv.udn, size: r.catalog.size })
        end if
    end for

    pick = libChooseServer(results, remembered, cachedSize)
    if pick = "" then
        setStatus("offline", name)
        return shown
    end if
    r = scans[pick]
    cat = r.catalog
    if cat.server.udn <> remembered or cat.server.location <> rememberedLoc then
        sec.Write("udn", cat.server.udn)
        sec.Write("location", cat.server.location)
        sec.Flush()
    end if
    legacyRekey(regStore("marquee"), r.aliases)
    cat.src = "dlna"
    cat = publish(shown, cat)
    setStatus("ok", cat.server.name)
    return cat
end function

' Media servers on the network, one per device. The remembered address is
' asked directly too, for a server that missed the multicast; one that moved
' to a new address is found by SSDP under the same udn.
function findServers(rememberedLoc as string) as object
    locations = []
    for each reply in ssdpDiscover(3000)
        locations.Push(reply.location)
    end for
    if rememberedLoc <> "" then
        known = false
        for each loc in locations
            if loc = rememberedLoc then known = true
        end for
        if not known then locations.Push(rememberedLoc)
    end if
    servers = []
    seen = {}
    for each loc in locations
        d = dlnaDescribe(loc)
        if d <> invalid and not seen.DoesExist(d.udn) then
            seen[d.udn] = true
            servers.Push(d)
        end if
    end for
    return servers
end function

' ---------- custom: a DLNA server by its address ----------

function scanDlnaAt(shown as dynamic, rec as object) as dynamic
    label = setServerLabel(rec)
    d = dlnaDescribe(setDlnaLocation(rec.url))
    if d = invalid then
        print "CATALOG: no answer from "; setHostLabel(rec.url)
        setStatus("offline", label)
        return shown
    end if
    clock = CreateObject("roTimespan")
    r = libScan(d, 100)
    print "CATALOG: scan "; d.name; " "; d.location; " -> "; r.state; " ms="; clock.TotalMilliseconds()
    if r.state = "error" then
        setStatus("offline", label)
        return shown
    end if
    if r.state <> "ok" then
        setStatus("empty", label)
        return shown
    end if
    legacyRekey(regStore("marquee"), r.aliases)
    cat = r.catalog
    cat.src = "dlna"
    cat = publish(shown, cat)
    setStatus("ok", label)
    return cat
end function

' ---------- custom: Marquee's media API ----------

function scanApi(shown as dynamic, rec as object) as dynamic
    label = setServerLabel(rec)
    srv = { url: rec.url, tok: rec.tok, profile: "" }
    if rec.kind <> "api" then
        ' not known yet: a media API, or a DLNA server by its address?
        h = apiCall({ url: rec.url, tok: "", profile: "" }, "GET", "/health", invalid, 10000)
        if not apiReached(h.code) then
            setStatus("offline", label)
            return shown
        end if
        if h.code <> 200 or rmServerKind(h.json) = "" then
            m.src = "dlna"
            return scanDlnaAt(shown, rec)
        end if
    end if
    if rec.tok = "" then
        setStatus("unauthorized", label)
        return shown
    end if
    sameServer = shown <> invalid
    if sameServer then sameServer = shown.src = "api" and shown.root = rec.url
    if m.cursorUrl <> rec.url then m.cursor = ""
    path = "/catalog"
    if sameServer and m.cursor <> "" and not m.force then path = "/catalog?cursor=" + m.cursor.EncodeUriComponent()
    r = apiCall(srv, "GET", path, invalid, 60000)
    if r.code = 200 and rmUnchanged(r.json) then
        setStatus("ok", label)
        return shown
    end if
    if r.code = 200 and rmIsAA(r.json) and r.json.full = false then
        ' something changed: read the whole catalog again
        r = apiCall(srv, "GET", "/catalog", invalid, 60000)
    end if
    if not apiReached(r.code) then
        setStatus("offline", label)
        return shown
    end if
    if r.code = 401 or r.code = 403 then
        setStatus("unauthorized", label)
        return shown
    end if
    if r.code = 503 then
        ' still reading its library: soon again
        setStatus("searching", label)
        return shown
    end if
    if r.code <> 200 or not rmIsAA(r.json) then
        print "CATALOG: "; setHostLabel(rec.url); " answered "; r.code
        setStatus("offline", label)
        return shown
    end if
    name = rec.name
    if name = "" then name = setHostLabel(rec.url)
    cat = rmCatalog(r.json, { url: rec.url, name: name, kind: rec.kind })
    m.cursor = cat.cursor
    m.cursorUrl = rec.url
    print "CATALOG: api "; setHostLabel(rec.url); " movies="; cat.movies.Count(); " shows="; cat.shows.Count(); " size="; cat.size; " partial="; cat.partial
    if cat.size = 0 then
        ' nothing to show is never a reason to empty the screen
        setStatus("empty", label)
        return shown
    end if
    if cat.partial and shown <> invalid then
        if cat.size < shown.size then
            ' part of the library is offline: keep the fuller catalog
            setStatus("partial", label)
            return shown
        end if
    end if
    cat.sig = libSignature(cat)
    cat = publish(shown, cat)
    if cat.partial = true then
        setStatus("partial", label)
    else
        setStatus("ok", label)
    end if
    return cat
end function
