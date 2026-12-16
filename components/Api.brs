' The network side of Marquee's media API (/api/v1): requests with the
' device token, pairing, the connection test, stream tickets, subtitles,
' artwork and watch state. Everything here blocks, so it runs on Task threads
' only (CatalogTask, ServerTask, ArtTask); the rules for what comes back are
' components/lib/Remote.brs.
'
' The token travels only in the Authorization header. Nothing here prints a
' token, a ticket or a URL with a query: the console gets the method, the
' path without its query, the status and the time.
'
' srv: { url, tok, profile } — url as Settings keeps it (it may carry a path
' prefix for a tunnel or reverse proxy), tok "" before pairing, profile the
' server profile a request acts for ("" for none).

function apiTimeoutMs() as integer
    return 15000
end function

' One request: { code, json, body, ms }. code is -1 when it could not be
' made and -2 when it timed out. json is the parsed body or invalid.
function apiCall(srv as object, method as string, path as string, body as dynamic, timeoutMs as integer) as object
    url = srv.url + "/api/v1" + path
    headers = { "Accept": "application/json" }
    if srv.tok <> invalid and srv.tok <> "" then headers["Authorization"] = "Bearer " + srv.tok
    if srv.profile <> invalid and srv.profile <> "" then headers["X-Marquee-Profile"] = srv.profile
    text = invalid
    if body <> invalid then
        headers["Content-Type"] = "application/json"
        text = FormatJson(body)
    end if
    r = apiHttp(url, method, text, headers, timeoutMs, "")
    q = path.Instr("?")
    shown = path
    if q >= 0 then shown = Left(path, q)
    print "API: "; method; " "; shown; " -> "; r.code; " ms="; r.ms
    r.json = invalid
    if r.body <> "" then
        first = Left(r.body.Trim(), 1)
        if first = "{" or first = "[" then r.json = ParseJson(r.body)
    end if
    ' A gateway's error without the API's own answer (a tunnel or proxy whose
    ' server is down, or the transport's refused connection) is "could not
    ' reach"; the server's own 503 (still reading its library) says so in JSON.
    if (r.code = 502 or r.code = 503 or r.code = 504) and not rmIsAA(r.json) then r.code = -1
    return r
end function

' The transport: roUrlTransfer with a deadline. toFile <> "" saves the body
' there (artwork, subtitles) instead of returning it.
function apiHttp(url as string, method as string, body as dynamic, headers as object, timeoutMs as integer, toFile as string) as object
    clock = CreateObject("roTimespan")
    port = CreateObject("roMessagePort")
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(port)
    xfer.SetUrl(url)
    xfer.RetainBodyOnError(true)
    if LCase(Left(url, 8)) = "https://" then
        xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        xfer.InitClientCertificates()
    end if
    xfer.SetHeaders(headers)
    if method <> "GET" and method <> "POST" then xfer.SetRequest(method)
    if toFile <> "" then
        ok = xfer.AsyncGetToFile(toFile)
    else if body = invalid and method = "GET" then
        ok = xfer.AsyncGetToString()
    else
        if body = invalid then body = ""
        ok = xfer.AsyncPostFromString(body)
    end if
    if not ok then return { code: -1, body: "", ms: clock.TotalMilliseconds() }
    ev = Wait(timeoutMs, port)
    if type(ev) = "roUrlEvent" then
        text = ev.GetString()
        if text = invalid then text = ""
        code = ev.GetResponseCode()
        ' the transport's own failures (no route, refused, DNS, TLS) are
        ' negative codes: all of them are "could not reach"
        if code < 0 then code = -1
        return { code: code, body: text, ms: clock.TotalMilliseconds() }
    end if
    xfer.AsyncCancel()
    return { code: -2, body: "", ms: clock.TotalMilliseconds() }
end function

function apiReached(code as integer) as boolean
    return code > 0
end function

' The server's own sentence for an error, without anything secret in it.
function apiErrorText(r as object, cfg as dynamic) as string
    msg = ""
    if rmIsAA(r.json) then
        err = r.json.error
        if rmIsAA(err) then
            msg = rmStr(err.message)
            if msg = "" then msg = rmStr(err.code)
        else
            msg = rmStr(r.json.message)
            if msg = "" then msg = rmStr(err)
        end if
    end if
    secrets = []
    if cfg <> invalid then secrets = setSecrets(cfg)
    return setRedact(msg, secrets)
end function

' ---------- the connection test ----------

' What Settings shows for a server: can the TV reach it, what is it, is the
' TV paired, how big is its library, and how quickly it answered.
'   { reach, kind ("api"|"dlna"|""), server, name, version, auth ("ok",
'     "needed", "refused", ""), scope, movies, shows, episodes, ms, error }
function apiProbe(rec as object) as object
    out = { reach: false, kind: "", server: "", name: "", version: "", auth: "", scope: "", movies: -1, shows: -1, episodes: -1, ms: -1, error: "" }
    srv = { url: rec.url, tok: rec.tok, profile: "" }
    if LCase(Right(rec.url, 4)) <> ".xml" then
        h = apiCall({ url: rec.url, tok: "", profile: "" }, "GET", "/health", invalid, 8000)
        if apiReached(h.code) then
            out.reach = true
            out.ms = h.ms
        end if
        kind = rmServerKind(h.json)
        if h.code = 200 and kind <> "" then
            out.kind = "api"
            out.server = kind
            out.version = rmStr(h.json.version)
            if rec.tok = "" then
                out.auth = "needed"
                return out
            end if
            c = apiCall(srv, "GET", "/capabilities", invalid, 8000)
            if c.code = 401 then
                out.auth = "refused"
                return out
            end if
            if c.code <> 200 then
                out.error = apiErrorText(c, invalid)
                if out.error = "" then out.error = "The server answered " + c.code.ToStr() + "."
                return out
            end if
            out.auth = "ok"
            out.name = rmStr(c.json.name)
            if rmStr(c.json.version) <> "" then out.version = rmStr(c.json.version)
            out.scope = rmScope(c.json.scope)
            cat = apiCall(srv, "GET", "/catalog", invalid, 30000)
            if cat.code = 200 then
                counts = rmCounts(cat.json)
                out.movies = counts.movies
                out.shows = counts.shows
                out.episodes = counts.episodes
            else if cat.code = 503 then
                out.error = "The server is still reading its library."
            end if
            return out
        end if
    end if
    ' Not /api/v1: a DLNA server reached by its address?
    clock = CreateObject("roTimespan")
    d = dlnaDescribe(setDlnaLocation(rec.url))
    if d <> invalid then
        out.reach = true
        out.kind = "dlna"
        out.server = "dlna"
        out.name = d.name
        out.ms = clock.TotalMilliseconds()
        out.auth = "ok"
        return out
    end if
    if not out.reach then out.error = "No answer from " + setHostLabel(rec.url) + "."
    if out.reach and out.error = "" then out.error = setHostLabel(rec.url) + " answered, but it is not a Marquee or DLNA media server."
    return out
end function

' ---------- pairing ----------

' Asks the server for a pairing code. Marquee's server shows the code on its
' console (or on an already-paired phone); Tape Machine makes codes only
' for its owner, in its own app, so there the code is simply typed in.
'   { started, pairingId, message }
function apiPairStart(url as string, device as string) as object
    r = apiCall({ url: url, tok: "", profile: "" }, "POST", "/pair/start", { device_name: device, scope: "full" }, 10000)
    if r.code = 200 and rmIsAA(r.json) then
        return { started: true, pairingId: rmStr(r.json.pairing_id), code: r.code }
    end if
    return { started: false, pairingId: "", code: r.code }
end function

' Trades a 6-digit code for the device token.
'   { ok, tok, scope, error }
function apiPairClaim(url as string, code as string, pairingId as string, device as string) as object
    body = { code: code, device_name: device }
    if pairingId <> "" then body["pairing_id"] = pairingId
    r = apiCall({ url: url, tok: "", profile: "" }, "POST", "/pair/claim", body, 10000)
    if r.code = 200 and rmIsAA(r.json) and setTokenOk(r.json.token) then
        return { ok: true, tok: r.json.token, scope: rmScope(r.json.scope), error: "" }
    end if
    msg = "That code did not work."
    if r.code = 401 or r.code = 400 then msg = "That code is wrong or has expired."
    if r.code = 410 then msg = "That code has expired. Start pairing again."
    if r.code = 429 then msg = "Too many tries. Wait a minute, then try again."
    if not apiReached(r.code) then msg = "No answer from " + setHostLabel(url) + "."
    return { ok: false, tok: "", scope: "", error: msg }
end function

' ---------- playback ----------

' A signed stream ticket for a title, so the Video node needs no header:
'   { ok, direct, hls, code } (absolute URLs).
function apiTicket(srv as object, rid as string) as object
    r = apiCall(srv, "POST", "/stream/" + rid + "/ticket", {}, 10000)
    if r.code <> 200 or not rmIsAA(r.json) or rmStr(r.json.ticket) = "" then return { ok: false, direct: "", hls: "", code: r.code }
    direct = rmStr(r.json.direct_url)
    if direct = "" then direct = rmStr(r.json.stream_url)
    if direct = "" then direct = "/api/v1/stream/" + rid + "?ticket=" + r.json.ticket
    hls = rmStr(r.json.hls_url)
    if hls = "" then hls = "/api/v1/stream/" + rid + "/hls/master.m3u8?ticket=" + r.json.ticket
    return { ok: true, direct: apiAbsolute(srv.url, direct), hls: apiAbsolute(srv.url, hls), code: r.code }
end function

' A path the server handed out ("/api/v1/...") on the configured address,
' which may carry a tunnel's path prefix.
function apiAbsolute(base as string, path as string) as string
    if LCase(Left(path, 7)) = "http://" or LCase(Left(path, 8)) = "https://" then return path
    at = path.Instr("/api/v1/")
    if at > 0 then path = Mid(path, at + 1)
    return base + path
end function

' Downloads the title's subtitles (English first, else the first that is not
' forced-only) to `dest`; "" when it has none or they did not come.
function apiSubtitle(srv as object, rid as string, dest as string) as string
    r = apiCall(srv, "GET", "/subtitles/" + rid, invalid, 10000)
    if r.code <> 200 or not rmIsAA(r.json) or not rmIsArr(r.json.subtitles) then return ""
    best = invalid
    for each s in r.json.subtitles
        if rmIsAA(s) then
            lang = LCase(rmStr(s.language))
            english = lang = "en" or lang = "eng" or Left(lang, 3) = "en-"
            if best = invalid or (english and not best.english) or (best.forced and s.forced <> true) then
                best = { s: s, english: english, forced: s.forced = true }
            end if
        end if
    end for
    if best = invalid then return ""
    track = rmStr(best.s.id)
    if track = "" then track = rmInt(best.s.index).ToStr()
    headers = { "Authorization": "Bearer " + srv.tok }
    got = apiHttp(srv.url + "/api/v1/subtitles/" + rid + "/" + track + ".srt", "GET", invalid, headers, 15000, dest)
    print "API: GET /subtitles/"; rid; "/"; track; ".srt -> "; got.code
    if got.code = 200 then return dest
    return ""
end function

' ---------- watch state ----------

' The server profile that keeps `profileName`'s progress, "" when none.
function apiProfileId(srv as object, profileName as string) as string
    r = apiCall(srv, "GET", "/profiles", invalid, 10000)
    if r.code <> 200 then return ""
    return rmProfileFor(r.json, profileName)
end function

function apiWatchGet(srv as object, profileId as string) as dynamic
    r = apiCall(srv, "GET", "/profiles/" + profileId + "/watch-state", invalid, 15000)
    if r.code <> 200 then return invalid
    return r.json
end function

function apiWatchPut(srv as object, profileId as string, entries as object) as boolean
    r = apiCall(srv, "PUT", "/profiles/" + profileId + "/watch-state", { entries: entries }, 15000)
    return r.code = 200
end function
