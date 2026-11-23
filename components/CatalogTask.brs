' Keeps the catalog in step with the media server, off the render thread.
'
' A cold start publishes the cached catalog at once. Then, in a loop: find the
' media servers (SSDP, plus the remembered address), scan each, choose the
' library to show (libChooseServer) and publish it only when it changed. A
' scan that does not finish publishes nothing. An unreachable server leaves the
' cached catalog and the watch state alone and is tried again after a pause,
' or at once when the scene sets `kick` (a video would not load).
'
' status: { state, name }. state is "searching" (no answer yet), "ok" or
' "offline" (the chosen library cannot be reached); name is the server's
' friendly name when known.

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
    m.top.status = { state: state, name: name }
end sub

sub scanLoop()
    port = CreateObject("roMessagePort")
    m.top.observeField("kick", port)
    migrateLegacy()
    shown = publishCache()
    while true
        shown = scanOnce(shown)
        ' drop kicks that arrived during the scan, then rest
        while port.GetMessage() <> invalid
        end while
        ' offline: try again soon; changed: the server may still be indexing,
        ' look again shortly; settled: every half hour
        restMs = 20000
        if m.top.status.state = "ok" then
            restMs = 30 * 60 * 1000
            if m.changed then restMs = 2 * 60 * 1000
        end if
        Wait(restMs, port)
    end while
end sub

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
        shown.fromCache = true
        name = shown.server.name
        m.top.catalog = shown
        print "CATALOG: cache published sig="; shown.sig; " size="; shown.size
    end if
    setStatus("searching", name)
    return shown
end function

function scanOnce(shown as dynamic) as dynamic
    sec = CreateObject("roRegistrySection", "libraryserver")
    remembered = ""
    if sec.Exists("udn") then remembered = sec.Read("udn")
    rememberedLoc = ""
    if sec.Exists("location") then rememberedLoc = sec.Read("location")
    name = ""
    cachedSize = 0
    if shown <> invalid then
        name = shown.server.name
        cachedSize = shown.size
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
    m.changed = false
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

    m.changed = shown = invalid or cat.sig <> shown.sig or cat.server.udn <> shown.server.udn
    if m.changed or cat.root <> shown.root then
        cat.fromCache = false
        m.top.catalog = cat
        ok = WriteAsciiFile(cachePath(), FormatJson(cat))
        print "CATALOG: published sig="; cat.sig; " size="; cat.size; " cached="; ok
    else
        print "CATALOG: unchanged"
        cat = shown
    end if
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
