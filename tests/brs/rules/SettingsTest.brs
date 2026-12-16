function suite_settings() as object
    return [
        ["addresses as typed on a remote", tSetNormalize],
        ["credentials never go into an address", tSetNoCredentials],
        ["defaults, and a damaged value starts over without touching the rest", tSetCorrupt],
        ["saved servers: newest first, at most four, the token kept", tSetServers],
        ["the settings keep to their registry budget", tSetBudget],
        ["forgetting the server in use goes back to automatic", tSetForget],
        ["tokens and tickets are redacted", tSetRedact],
        ["pairing codes and tokens", tSetCodes],
        ["how the header names a server", tSetLabels],
        ["a damaged watch string keeps every record it can read", tSetWatchCorrupt]
    ]
end function

sub tSetNormalize(t as object)
    cases = [
        ["100.101.102.103:8420", "http://100.101.102.103:8420"],
        [" HTTP://100.64.0.7:8420/ ", "http://100.64.0.7:8420"],
        ["HTTPS://Living.tail1234.ts.net/", "https://living.tail1234.ts.net"],
        ["https://example.com/marquee/api/v1/catalog", "https://example.com/marquee"],
        ["https://example.com/marquee/API/V1", "https://example.com/marquee"],
        ["http://192.168.1.20:8200/rootDesc.xml", "http://192.168.1.20:8200/rootDesc.xml"],
        ["tape.local", "http://tape.local"],
        ["http://[fd7a:115c:a1e0::1]:8420", "http://[fd7a:115c:a1e0::1]:8420"]
    ]
    for each c in cases
        r = setNormalizeUrl(c[0])
        tTrue(t, r.ok, c[0] + " is an address")
        tEq(t, r.url, c[1], c[0])
    end for
    for each bad in ["", "   ", "ftp://x.example", "http://", "http://a b", "http://host:99999", "http://bad_host!"]
        tFalse(t, setNormalizeUrl(bad).ok, Chr(34) + bad + Chr(34) + " is refused")
    end for
    tFalse(t, setNormalizeUrl(invalid).ok, "invalid is refused")
    tEq(t, setDlnaLocation("http://10.0.0.5:8200"), "http://10.0.0.5:8200/rootDesc.xml", "minidlna's description")
    tEq(t, setDlnaLocation("http://10.0.0.5:8200/dlna"), "http://10.0.0.5:8200/rootDesc.xml", "at the origin")
    tEq(t, setDlnaLocation("http://10.0.0.5:8200/desc.xml"), "http://10.0.0.5:8200/desc.xml", "an address of a description stays")
end sub

sub tSetNoCredentials(t as object)
    tFalse(t, setNormalizeUrl("https://user:secret@tunnel.example.com").ok, "a password in the address")
    tFalse(t, setNormalizeUrl("https://tunnel.example.com/?token=abc").ok, "a token in the query")
    tFalse(t, setNormalizeUrl("https://tunnel.example.com/#x").ok, "a fragment")
end sub

sub tSetCorrupt(t as object)
    d = setParse(invalid)
    tEq(t, d.mode, "auto", "automatic by default")
    tEq(t, d.cc, "last", "subtitles as last set")
    tEq(t, d.audio, "original", "original audio")
    tEq(t, d.servers.Count(), 0, "no servers")
    tFalse(t, d.recovered, "nothing to recover")
    for each raw in ["{not json", "[1,2]", "42", Chr(34) + "x" + Chr(34)]
        c = setParse(raw)
        tTrue(t, c.recovered, "damaged " + raw + " is noticed")
        tEq(t, c.mode, "auto", "damaged " + raw + " starts over")
    end for
    ' one bad server among good ones: the good ones stay
    good = { url: "http://100.64.0.7:8420", name: "Den", kind: "api", tok: "mq_0123456789abcdefghij", scope: "full" }
    raw = FormatJson({ v: 1, mode: "custom", cur: good.url, cc: "sideways", audio: 7, servers: [good, { url: "not a url" }, { name: "no url" }, "junk"] })
    c = setParse(raw)
    tTrue(t, c.recovered, "the bad entries are noticed")
    tEq(t, c.servers.Count(), 1, "the good server stays")
    tEq(t, c.servers[0].tok, good.tok, "with its token")
    tEq(t, c.mode, "custom", "and stays in use")
    tEq(t, c.cc, "last", "an unknown subtitles value is the default")
    tEq(t, c.audio, "original", "an unknown audio value is the default")
    ' custom with no server it names: automatic
    c = setParse(FormatJson({ mode: "custom", cur: "http://gone.example", servers: [] }))
    tEq(t, c.mode, "auto", "a missing server means automatic")
    ' a token that is not one is dropped, the server kept
    c = setParse(FormatJson({ mode: "auto", servers: [{ url: "http://a.example", tok: "short" }] }))
    tEq(t, c.servers[0].tok, "", "a token too short to be one is dropped")
    ' a damaged value in the store reads as the defaults; writing then mends it
    store = tFakeStore()
    store.write("cfg", "{broken")
    cfg = setLoad(store)
    tEq(t, cfg.mode, "auto", "the store's damaged value reads as defaults")
    setSave(store, cfg)
    tFalse(t, setLoad(store).recovered, "saved again, it reads clean")
end sub

sub tSetServers(t as object)
    cfg = setDefaults()
    for i = 1 to 6
        setUse(cfg, { url: "http://100.64.0." + i.ToStr() + ":8420", name: "S" + i.ToStr(), kind: "api", tok: "", scope: "" })
    end for
    tEq(t, cfg.servers.Count(), setMaxServers(), "at most four saved")
    tEq(t, cfg.servers[0].url, "http://100.64.0.6:8420", "the newest first")
    tEq(t, cfg.cur, "http://100.64.0.6:8420", "and in use")
    tEq(t, cfg.mode, "custom", "custom mode")
    rec = setFind(cfg, "http://100.64.0.4:8420")
    rec.tok = "mq_token-of-the-fourth-server"
    rec.scope = "kids"
    ' choosing it again (no token in the choice) keeps its token
    setUse(cfg, { url: "http://100.64.0.4:8420", name: "", kind: "", tok: "", scope: "" })
    cur = setCurrent(cfg)
    tEq(t, cur.tok, "mq_token-of-the-fourth-server", "its token kept")
    tEq(t, cur.scope, "kids", "and its scope")
    tEq(t, cur.name, "S4", "and its name")
    tEq(t, cfg.servers[0].url, "http://100.64.0.4:8420", "moved to the front")
    ' round trip
    store = tFakeStore()
    setSave(store, cfg)
    back = setLoad(store)
    tEq(t, back.servers.Count(), 4, "four come back")
    tEq(t, setCurrent(back).tok, "mq_token-of-the-fourth-server", "the token comes back")
    cfg.mode = "auto"
    tTrue(t, setCurrent(cfg) = invalid, "automatic has no current server")
end sub

sub tSetBudget(t as object)
    cfg = setDefaults()
    long = "mq_"
    for i = 1 to 50
        long = long + "0123456789"
    end for
    for i = 1 to 4
        setUse(cfg, { url: "https://server-" + i.ToStr() + ".a-long-tunnel-name.example.com/marquee/library", name: "A long server name number " + i.ToStr(), kind: "api", tok: long + i.ToStr(), scope: "full" })
    end for
    store = tFakeStore()
    text = setSave(store, cfg)
    tTrue(t, Len("cfg") + Len(text) <= setBudget(), "within " + setBudget().ToStr() + " bytes: " + Len(text).ToStr())
    back = setLoad(store)
    cur = setCurrent(back)
    tTrue(t, cur <> invalid, "the server in use is never dropped")
    tEq(t, cur.tok, long + "4", "nor its token")
    tTrue(t, back.servers.Count() < 4, "older saved servers went")
end sub

sub tSetForget(t as object)
    cfg = setDefaults()
    setUse(cfg, { url: "http://a.example", name: "", kind: "api", tok: "mq_0123456789abcdefghij", scope: "full" })
    setUse(cfg, { url: "http://b.example", name: "", kind: "dlna", tok: "", scope: "" })
    setForget(cfg, "http://a.example")
    tEq(t, cfg.mode, "custom", "forgetting another server keeps the one in use")
    tEq(t, cfg.servers.Count(), 1, "one left")
    setForget(cfg, "http://b.example")
    tEq(t, cfg.mode, "auto", "forgetting the one in use: automatic")
    tEq(t, cfg.cur, "", "no current server")
    tEq(t, setEncode(cfg).Instr("mq_0123456789"), -1, "the token is gone")
end sub

sub tSetRedact(t as object)
    tok = "mq_9f8e7d6c5b4a39281706"
    cfg = setDefaults()
    setUse(cfg, { url: "http://a.example", name: "", kind: "api", tok: tok, scope: "full" })
    secrets = setSecrets(cfg)
    tEq(t, setRedact("token " + tok + " refused", secrets), "token [redacted] refused", "a known token")
    tEq(t, setRedact("Authorization: Bearer abc.def-ghi", []), "Authorization: Bearer [redacted]", "a Bearer value")
    tEq(t, setRedact("http://h/api/v1/stream/m_1?ticket=XYZ123&a=1", []), "http://h/api/v1/stream/m_1?ticket=[redacted]&a=1", "a ticket in a URL")
    tEq(t, setRedact("{" + Chr(34) + "token" + Chr(34) + ": " + Chr(34) + "secret-value" + Chr(34) + "}", []), "{" + Chr(34) + "token" + Chr(34) + ": " + Chr(34) + "[redacted]" + Chr(34) + "}", "a JSON token")
    tEq(t, setRedact("http://10.0.0.5:8200/MediaItems/35.mkv", []), "http://10.0.0.5:8200/MediaItems/35.mkv", "a plain URL stays")
    tEq(t, setRedact(invalid, []), "", "nothing stays nothing")
end sub

sub tSetCodes(t as object)
    tEq(t, setPairCode("123456"), "123456", "six digits")
    tEq(t, setPairCode(" 123 456 "), "123456", "spaces dropped")
    tEq(t, setPairCode("123-456"), "123456", "a dash dropped")
    tEq(t, setPairCode("12345"), "", "five digits")
    tEq(t, setPairCode("12345a"), "", "a letter")
    tTrue(t, setTokenOk("mq_AbCdEf0123456789-_"), "a device token")
    tFalse(t, setTokenOk("short"), "too short")
    tFalse(t, setTokenOk("mq_has a space in it ok"), "a space")
    tFalse(t, setTokenOk(invalid), "invalid")
end sub

sub tSetLabels(t as object)
    tEq(t, setHostLabel("http://100.101.102.103:8420/marquee"), "100.101.102.103:8420", "host and port")
    tEq(t, setServerLabel({ url: "http://100.101.102.103:8420", name: "Living Room" }), "Living Room (100.101.102.103:8420)", "name and address")
    tEq(t, setServerLabel({ url: "https://tm.example.com", name: "" }), "tm.example.com", "address alone")
    tEq(t, setServerLabel(invalid), "the media server", "none")
end sub

sub tSetWatchCorrupt(t as object)
    good = wsEncodeRecord("cafe0001", { p: 754, d: 5400, w: 0, t: 1797320460 })
    raw = "junk;:;" + good + ";cafe0002:w;no-colon|bad=;=1.f;x=zz"
    ws = wsDecode(raw, invalid)
    tTrue(t, ws.cafe0001 <> invalid, "the good record stays")
    tEq(t, ws.cafe0001.p, 754, "with its position")
    tEq(t, ws.cafe0002.w, 1, "a watched mark with nothing else")
    tEq(t, ws.Count(), 2, "nothing made up from the rest")
    tEq(t, wsDecode("|||", invalid).Count(), 0, "separators alone")
    tEq(t, wsDecode(invalid, invalid).Count(), 0, "nothing")
end sub
