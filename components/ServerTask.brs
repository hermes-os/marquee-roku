' Network work the scene asks for, off the render thread so a dead tunnel or
' a sleeping server never freezes the remote: the connection test, pairing,
' a token typed in, stream tickets with the title's subtitles, and each
' profile's watch state to and from the server.
'
' request (in): { id, kind, ... }; response (out): { id, kind, ok, ... }.
'   test       { url? }               -> probe (Api.brs apiProbe) of the
'                                        given saved server, or the one in use
'   pairstart  { url }                -> { started, pairingId }
'   pairclaim  { url, code, pairingId } -> { ok, error, scope }; the token is
'                                        saved here, never sent to the scene
'   token      { url, tok }           -> { ok, error, scope }; checked against
'                                        the server, saved when it works
'   ticket     { rid, subs }          -> { ok, url, hlsUrl, subtitle, code }
'   pull       { profile, byRid }     -> { ok, entries: { id: {p,d,w,t} } }
'   push       { profile, ws, ids, rids, serverKind } -> { ok, sent }
' The settings are read from the registry for every request, so the scene
' never holds a token.

sub init()
    m.top.functionName = "serverMain"
end sub

sub serverMain()
    port = CreateObject("roMessagePort")
    m.top.observeField("request", port)
    m.profileIds = {}
    m.subSeq = 0
    while true
        msg = Wait(0, port)
        if type(msg) = "roSGNodeEvent" and msg.getField() = "request" then
            req = msg.getData()
            if req <> invalid then
                res = handle(req)
                res.id = req.id
                res.kind = req.kind
                m.top.response = res
            end if
        end if
    end while
end sub

function settingsStore() as object
    return regStore("mq-settings")
end function

function deviceName() as string
    name = "Marquee on Roku"
    info = CreateObject("roDeviceInfo")
    friendly = info.GetFriendlyName()
    if friendly <> invalid and friendly <> "" then name = "Marquee on " + friendly
    return Left(name, 60)
end function

function handle(req as object) as object
    cfg = setLoad(settingsStore())
    if req.kind = "test" then
        rec = setCurrent(cfg)
        if req.url <> invalid and req.url <> "" then rec = setFind(cfg, req.url)
        if rec = invalid then return { ok: false, probe: invalid }
        return { ok: true, url: rec.url, probe: apiProbe(rec) }
    else if req.kind = "pairstart" then
        r = apiPairStart(req.url, deviceName())
        return { ok: r.started, started: r.started, pairingId: r.pairingId, url: req.url }
    else if req.kind = "pairclaim" then
        code = setPairCode(req.code)
        if code = "" then return { ok: false, error: "A pairing code is 6 digits.", url: req.url }
        r = apiPairClaim(req.url, code, req.pairingId, deviceName())
        if not r.ok then return { ok: false, error: r.error, url: req.url }
        saveToken(req.url, r.tok, r.scope)
        return { ok: true, scope: r.scope, url: req.url }
    else if req.kind = "token" then
        if not setTokenOk(req.tok) then return { ok: false, error: "That does not look like a device token.", url: req.url }
        c = apiCall({ url: req.url, tok: req.tok, profile: "" }, "GET", "/capabilities", invalid, 10000)
        if c.code = 401 or c.code = 403 then return { ok: false, error: "The server refused that token.", url: req.url }
        if c.code <> 200 then return { ok: false, error: "No answer from " + setHostLabel(req.url) + ".", url: req.url }
        scope = rmScope(c.json.scope)
        saveToken(req.url, req.tok, scope)
        return { ok: true, scope: scope, url: req.url }
    else if req.kind = "ticket" then
        rec = setCurrent(cfg)
        if rec = invalid or rec.kind <> "api" then return { ok: false, code: 0 }
        srv = { url: rec.url, tok: rec.tok, profile: "" }
        t = apiTicket(srv, req.rid)
        if not t.ok then return { ok: false, code: t.code }
        subtitle = ""
        if req.subs = true then
            ' a new name each time: the player keeps the last file open
            m.subSeq = (m.subSeq + 1) mod 4
            subtitle = apiSubtitle(srv, req.rid, "tmp:/mq-sub-" + m.subSeq.ToStr() + ".srt")
        end if
        return { ok: true, url: t.direct, hlsUrl: t.hls, subtitle: subtitle, code: t.code }
    else if req.kind = "pull" then
        rec = setCurrent(cfg)
        if rec = invalid or rec.kind <> "api" or rec.tok = "" then return { ok: false }
        srv = { url: rec.url, tok: rec.tok, profile: "" }
        pid = serverProfile(srv, req.profile)
        if pid = "" then return { ok: false }
        json = apiWatchGet(srv, pid)
        if json = invalid then return { ok: false }
        return { ok: true, entries: rmWatchIn(json, req.byRid), profile: req.profile }
    else if req.kind = "push" then
        rec = setCurrent(cfg)
        if rec = invalid or rec.kind <> "api" or rec.tok = "" then return { ok: false }
        srv = { url: rec.url, tok: rec.tok, profile: "" }
        pid = serverProfile(srv, req.profile)
        if pid = "" then return { ok: false }
        kind = req.serverKind
        if kind = invalid then kind = ""
        entries = rmWatchOut(req.ws, req.ids, req.rids, kind)
        if entries.Count() = 0 then return { ok: true, sent: 0 }
        ok = apiWatchPut(srv, pid, entries)
        return { ok: ok, sent: entries.Count() }
    end if
    return { ok: false }
end function

' The server profile for a channel profile's name, remembered per server.
function serverProfile(srv as object, name as string) as string
    key = srv.url + "|" + name
    if m.profileIds.DoesExist(key) then return m.profileIds[key]
    pid = apiProfileId(srv, name)
    if pid <> "" then m.profileIds[key] = pid
    return pid
end function

' Stores a token with its server, read fresh so nothing the scene saved in
' the meantime is lost.
sub saveToken(url as string, tok as string, scope as string)
    store = settingsStore()
    cfg = setLoad(store)
    rec = setFind(cfg, url)
    if rec = invalid then
        rec = { url: url, name: "", kind: "api", tok: tok, scope: scope }
        cfg.servers.Unshift(rec)
    else
        rec.tok = tok
        rec.scope = scope
        rec.kind = "api"
    end if
    setSave(store, cfg)
    print "SERVER: paired with "; setHostLabel(url); " scope="; scope
end sub
