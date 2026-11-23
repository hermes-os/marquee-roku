' Fetches TMDB facts for the catalog's titles in the background, one title at
' a time, and keeps them in cachefs so browsing never waits for the network
' and works without it. The key comes from pkg:/config/tmdb.key, which only a
' sideload package built by tools/rokudev.py carries; with no key the task
' does nothing. Nothing here prints a URL or the key.
'
' Fields: catalog (in), version (out: bumped whenever new facts are saved).

sub init()
    m.top.functionName = "taskMain"
end sub

function readKey() as string
    fs = CreateObject("roFileSystem")
    path = "pkg:/config/tmdb.key"
    if not fs.Exists(path) then return ""
    k = ReadAsciiFile(path)
    if k = invalid then return ""
    return k.Trim()
end function

function cachePath() as string
    return "cachefs:/marquee-tmdb.json"
end function

function loadCache() as object
    fs = CreateObject("roFileSystem")
    if fs.Exists(cachePath()) then
        text = ReadAsciiFile(cachePath())
        if text <> invalid and text <> "" then
            c = ParseJson(text)
            if c <> invalid and c.e <> invalid then return c
        end if
    end if
    return { e: {} }
end function

sub saveCache(cache as object)
    WriteAsciiFile(cachePath(), FormatJson(cache))
end sub

' The network transport tmdbGetJson reads: roUrlTransfer over HTTPS with a
' 15 s timeout per request.
function realTransport() as object
    return {
        timer: CreateObject("roTimespan"),
        get: function(url as string) as object
            xfer = CreateObject("roUrlTransfer")
            port = CreateObject("roMessagePort")
            xfer.SetMessagePort(port)
            xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
            xfer.InitClientCertificates()
            xfer.RetainBodyOnError(true)
            xfer.SetUrl(url)
            if not xfer.AsyncGetToString() then return { code: 0, body: "", retryAfter: invalid }
            msg = wait(15000, port)
            if type(msg) <> "roUrlEvent" then
                xfer.AsyncCancel()
                return { code: 0, body: "", retryAfter: invalid }
            end if
            code = msg.GetResponseCode()
            retry = invalid
            headers = msg.GetResponseHeaders()
            if headers <> invalid and headers["retry-after"] <> invalid then retry = Val(headers["retry-after"])
            if code < 0 then code = 0
            return { code: code, body: msg.GetString(), retryAfter: retry }
        end function,
        sleep: sub(ms as dynamic)
            if ms > 0 then sleep(ms)
        end sub,
        nowMs: function() as dynamic
            return m.timer.TotalMilliseconds()
        end function
    }
end function

sub taskMain()
    port = CreateObject("roMessagePort")
    m.top.observeField("catalog", port)
    key = readKey()
    if key = "" then
        print "METADATA: no TMDB key in this package; online facts are off"
        return
    end if
    cache = loadCache()
    if m.top.catalog <> invalid then runOnce(key, cache)
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent" and msg.getField() = "catalog" then runOnce(key, cache)
    end while
end sub

sub runOnce(key as string, cache as object)
    cat = m.top.catalog
    if cat = invalid or cat.movies = invalid then return
    now = CreateObject("roDateTime").AsSeconds()
    targets = tmdbTargets(cat, cache, now)
    if targets.Count() = 0 then return
    print "METADATA: run over "; targets.Count(); " titles"
    client = tmdbClient(realTransport(), key)
    saved = 0
    unsaved = 0
    unannounced = 0
    for each target in targets
        result = tmdbFetch(client, target.kind, target.title, target.year)
        if tmdbEndsRun(result.status) then
            ' What was fetched is kept; the rest waits for the next run.
            print "METADATA: run stopped ("; result.status; "); "; saved; " titles saved"
            exit for
        end if
        tmdbStore(cache, target.key, result, now)
        if result.status = "ok" then saved = saved + 1
        unsaved = unsaved + 1
        unannounced = unannounced + 1
        ' Kept every 25 titles; the library is rebuilt every 100, since each
        ' rebuild costs the TV a pass over the whole catalog.
        if unsaved >= 25 then
            saveCache(cache)
            unsaved = 0
        end if
        if unannounced >= 100 then
            unannounced = 0
            m.top.version = m.top.version + 1
        end if
    end for
    saveCache(cache)
    m.top.version = m.top.version + 1
    print "METADATA: run finished; "; saved; " titles matched"
end sub
