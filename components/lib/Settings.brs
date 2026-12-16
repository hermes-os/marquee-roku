' Configuration settings: where the library comes from, how it plays, and the
' credentials of the servers the TV has paired with. Plain rules over a store
' object (regStore in Registry.brs, or a fake in tests), like Profiles.brs.
'
' Registry section "mq-settings", key "cfg", one JSON object:
'   { v: 1, mode: "auto" | "custom", cur: <url of the custom server>,
'     servers: [{ url, name, kind, tok, scope }], cc: "last" | "on" | "off",
'     audio: "original" | "stereo" }
'   mode   "auto": the home network's media server, found by itself (SSDP);
'          "custom": the saved server `cur` (a Tailscale address, a
'          subnet-routed LAN address, an HTTPS tunnel, or a DLNA server's
'          own address).
'   kind   "api" (Marquee's /api/v1: marquee-server or tape-machined),
'          "dlna" (a media server reached by its address), "" (not known yet).
'   tok    the device token from pairing or typed in; never printed.
'   cc     subtitles when a title opens: "on" (when it has some), "off", or
'          "last": as the TV last had them (the track menu sets that).
'   audio  "stereo" plays through the server's stereo conversion (HLS with
'          AAC), for TV speakers that cannot take DTS or surround audio.
'
' The section is apart from the watch state, which keeps its own 11,000
' bytes (Profiles.brs): settings never take room from progress, and the two
' never share a write. Settings are held to setBudget() bytes; a value that
' cannot be read starts over from the defaults and leaves the watch state
' alone.

function setBudget() as integer
    return 2000
end function

function setMaxServers() as integer
    return 4
end function

function setDefaults() as object
    return { v: 1, mode: "auto", cur: "", servers: [], cc: "last", audio: "original" }
end function

function setIsStr(v as dynamic) as boolean
    return type(v) = "String" or type(v) = "roString"
end function

' A stored value -> settings; anything that is not a valid object (an old or
' damaged value) gives the defaults, field by field where it can.
function setParse(raw as dynamic) as object
    cfg = setDefaults()
    cfg.recovered = false
    if raw = invalid or raw = "" then return cfg
    data = invalid
    if setIsStr(raw) and Left(raw.Trim(), 1) = "{" then data = ParseJson(raw)
    if data = invalid or type(data) <> "roAssociativeArray" then
        cfg.recovered = true
        return cfg
    end if
    if data.mode = "custom" or data.mode = "auto" then cfg.mode = data.mode
    if data.cc = "on" or data.cc = "off" or data.cc = "last" then cfg.cc = data.cc
    if data.audio = "stereo" or data.audio = "original" then cfg.audio = data.audio
    if type(data.servers) = "roArray" then
        for each s in data.servers
            rec = setServerFrom(s)
            if rec = invalid then
                cfg.recovered = true
            else if cfg.servers.Count() < setMaxServers() and setFind(cfg, rec.url) = invalid then
                cfg.servers.Push(rec)
            end if
        end for
    end if
    if setIsStr(data.cur) and setFind(cfg, data.cur) <> invalid then cfg.cur = data.cur
    if cfg.mode = "custom" and cfg.cur = "" then cfg.mode = "auto"
    return cfg
end function

function setServerFrom(s as dynamic) as dynamic
    if s = invalid or type(s) <> "roAssociativeArray" or not setIsStr(s.url) then return invalid
    norm = setNormalizeUrl(s.url)
    if not norm.ok or norm.url <> s.url then return invalid
    rec = { url: s.url, name: "", kind: "", tok: "", scope: "" }
    if setIsStr(s.name) then rec.name = Left(s.name, 40)
    if s.kind = "api" or s.kind = "dlna" then rec.kind = s.kind
    if setIsStr(s.tok) and setTokenOk(s.tok) then rec.tok = s.tok
    if s.scope = "full" or s.scope = "kids" then rec.scope = s.scope
    return rec
end function

function setLoad(store as object) as object
    return setParse(store.read("cfg"))
end function

function setEncode(cfg as object) as string
    servers = []
    for each s in cfg.servers
        servers.Push({ url: s.url, name: s.name, kind: s.kind, tok: s.tok, scope: s.scope })
    end for
    return FormatJson({ v: 1, mode: cfg.mode, cur: cfg.cur, servers: servers, cc: cfg.cc, audio: cfg.audio })
end function

' Writes the settings within the budget: saved servers other than the one in
' use go first, the oldest saved first, then long names are cut. Returns the
' text written.
function setSave(store as object, cfg as object) as string
    text = setEncode(cfg)
    i = cfg.servers.Count() - 1
    while Len("cfg") + Len(text) > setBudget() and i >= 0
        if cfg.servers[i].url <> cfg.cur then
            cfg.servers.Delete(i)
            text = setEncode(cfg)
        end if
        i = i - 1
    end while
    if Len("cfg") + Len(text) > setBudget() then
        for each s in cfg.servers
            s.name = Left(s.name, 12)
        end for
        text = setEncode(cfg)
    end if
    store.write("cfg", text)
    store.flush()
    return text
end function

' ---------- servers ----------

function setFind(cfg as object, url as string) as dynamic
    for each s in cfg.servers
        if s.url = url then return s
    end for
    return invalid
end function

' The custom server in use, or invalid in automatic mode.
function setCurrent(cfg as object) as dynamic
    if cfg.mode <> "custom" then return invalid
    return setFind(cfg, cfg.cur)
end function

' Adds or refreshes a saved server and makes it the one in use. The newest
' is first; past setMaxServers() the oldest goes. Its token stays unless
' `rec` brings one.
sub setUse(cfg as object, rec as object)
    old = setFind(cfg, rec.url)
    kept = [rec]
    if old <> invalid then
        if rec.tok = "" then
            rec.tok = old.tok
            rec.scope = old.scope
        end if
        if rec.name = "" then rec.name = old.name
        if rec.kind = "" then rec.kind = old.kind
    end if
    for each s in cfg.servers
        if s.url <> rec.url and kept.Count() < setMaxServers() then kept.Push(s)
    end for
    cfg.servers = kept
    cfg.cur = rec.url
    cfg.mode = "custom"
end sub

' Forgets a saved server and its token; automatic mode when it was in use.
sub setForget(cfg as object, url as string)
    kept = []
    for each s in cfg.servers
        if s.url <> url then kept.Push(s)
    end for
    cfg.servers = kept
    if cfg.cur = url then
        cfg.cur = ""
        cfg.mode = "auto"
    end if
end sub

' A device token as a server hands it out: printable ASCII with no spaces,
' 16 to 512 characters.
function setTokenOk(tok as dynamic) as boolean
    if not setIsStr(tok) then return false
    if Len(tok) < 16 or Len(tok) > 512 then return false
    rx = CreateObject("roRegex", "^[\x21-\x7e]+$", "")
    return rx.IsMatch(tok)
end function

' A 6-digit pairing code, as typed: spaces and dashes are dropped.
function setPairCode(text as dynamic) as string
    if not setIsStr(text) then return ""
    code = text.Replace(" ", "").Replace("-", "")
    rx = CreateObject("roRegex", "^[0-9]{6}$", "")
    if rx.IsMatch(code) then return code
    return ""
end function

' ---------- addresses ----------

' What a person types on the remote -> the address the channel keeps:
'   "100.101.102.103:8420"            -> "http://100.101.102.103:8420"
'   "HTTPS://Living.tail1234.ts.net/" -> "https://living.tail1234.ts.net"
'   "https://example.com/marquee/api/v1/catalog" -> "https://example.com/marquee"
'   "http://10.0.0.5:8200/rootDesc.xml" stays (a DLNA server's description)
' { ok, url } or { ok: false, error }. An address with a user name or
' password, a query or a fragment is refused: credentials go through pairing
' or the token entry, never into an address.
function setNormalizeUrl(text as dynamic) as object
    if not setIsStr(text) then return { ok: false, error: "Enter the server's address." }
    t = text.Trim()
    if t = "" then return { ok: false, error: "Enter the server's address." }
    if CreateObject("roRegex", "\s", "").IsMatch(t) then return { ok: false, error: "An address has no spaces." }
    scheme = "http"
    rest = t
    sep = t.Instr("://")
    if sep >= 0 then
        scheme = LCase(Left(t, sep))
        rest = Mid(t, sep + 4)
        if scheme <> "http" and scheme <> "https" then return { ok: false, error: "Use an http:// or https:// address." }
    end if
    if rest.Instr("?") >= 0 or rest.Instr("#") >= 0 then return { ok: false, error: "Leave out anything after ? or #." }
    slash = rest.Instr("/")
    authority = rest
    path = ""
    if slash >= 0 then
        authority = Left(rest, slash)
        path = Mid(rest, slash + 1)
    end if
    if authority.Instr("@") >= 0 then return { ok: false, error: "Pair or enter a token instead of a name and password." }
    rx = CreateObject("roRegex", "^([A-Za-z0-9.\-]+|\[[0-9A-Fa-f:.]+\])(:([0-9]{1,5}))?$", "")
    match = rx.Match(authority)
    if match.Count() < 2 or match[1] = "" then return { ok: false, error: "That is not a server address." }
    host = LCase(match[1])
    port = ""
    if match.Count() > 3 and match[3] <> "" then
        if Val(match[3]) < 1 or Val(match[3]) > 65535 then return { ok: false, error: "The port is 1 to 65535." }
        port = ":" + Val(match[3]).ToStr()
    end if
    ' A pasted API address keeps only the part before /api/v1.
    api = LCase(path).Instr("/api/v1")
    if api >= 0 then path = Left(path, api)
    while Right(path, 1) = "/"
        path = Left(path, Len(path) - 1)
    end while
    return { ok: true, url: scheme + "://" + host + port + path }
end function

' "http://100.101.102.103:8420/x" -> "100.101.102.103:8420"
function setHostLabel(url as string) as string
    rest = url
    sep = url.Instr("://")
    if sep >= 0 then rest = Mid(url, sep + 4)
    slash = rest.Instr("/")
    if slash >= 0 then rest = Left(rest, slash)
    return rest
end function

' A DLNA server's description address: the one typed when it ends in .xml,
' else minidlna's own (/rootDesc.xml at the address's origin).
function setDlnaLocation(url as string) as string
    if LCase(Right(url, 4)) = ".xml" then return url
    sep = url.Instr("://")
    rest = Mid(url, sep + 4)
    slash = rest.Instr("/")
    if slash >= 0 then return Left(url, sep + 3 + slash) + "/rootDesc.xml"
    return url + "/rootDesc.xml"
end function

' How the header names a server: its own name and its address.
function setServerLabel(rec as dynamic) as string
    if rec = invalid then return "the media server"
    host = setHostLabel(rec.url)
    if rec.name <> "" and rec.name <> host then return rec.name + " (" + host + ")"
    return host
end function

' ---------- keeping secrets out of the console and the screen ----------

' Text that may hold a token (a server's error body, a URL with a ticket)
' with every credential replaced by "[redacted]": the tokens in `secrets`,
' any Bearer value, any ticket= or token= query value, and any JSON "token"
' or "ticket" field.
function setRedact(text as dynamic, secrets as object) as string
    if not setIsStr(text) then return ""
    out = text
    for each s in secrets
        if setIsStr(s) and Len(s) >= 6 then out = out.Replace(s, "[redacted]")
    end for
    out = CreateObject("roRegex", "(Bearer\s+)[^\s" + Chr(34) + "',;]+", "i").ReplaceAll(out, "\1[redacted]")
    out = CreateObject("roRegex", "((ticket|token)=)[^&\s" + Chr(34) + "']+", "i").ReplaceAll(out, "\1[redacted]")
    out = CreateObject("roRegex", "(" + Chr(34) + "(token|ticket)" + Chr(34) + "\s*:\s*" + Chr(34) + ")[^" + Chr(34) + "]*", "i").ReplaceAll(out, "\1[redacted]")
    return out
end function

' Every token the settings hold, for setRedact.
function setSecrets(cfg as object) as object
    out = []
    for each s in cfg.servers
        if s.tok <> "" then out.Push(s.tok)
    end for
    return out
end function
