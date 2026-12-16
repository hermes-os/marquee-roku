' Test driver for the catalog logic: tests/brs_runner.py runs it under
' brs-cli together with the channel's own Dlna/Library/CatalogTask/Api
' files and the rule libraries (components/lib).
' Input: ext1:/input.json { test, ... }. Output: one "RESULT:" line of JSON.

sub main()
    inp = ParseJson(ReadAsciiFile("ext1:/input.json"))
    t = inp.test
    out = invalid
    if t = "discover" then
        out = []
        for each reply in ssdpDiscover(inp.waitMs)
            out.Push({ reply: reply, server: dlnaDescribe(reply.location) })
        end for
    else if t = "ssdp_parse" then
        out = []
        for each text in inp.replies
            out.Push(ssdpParseReply(text))
        end for
    else if t = "describe" then
        out = dlnaParseDescription(inp.xml, inp.location)
    else if t = "browse_body" then
        out = dlnaBrowseBody(inp.objectId, 0, 10)
    else if t = "browse" then
        out = dlnaBrowseAll(inp.server, inp.objectId, inp.pageSize)
    else if t = "parse_browse" then
        out = dlnaParseBrowse(inp.text)
    else if t = "findroot" then
        out = libFindRoot(inp.server, inp.pageSize)
    else if t = "scan" then
        out = libScan(inp.server, inp.pageSize)
    else if t = "choose" then
        out = []
        for each c in inp.cases
            out.Push(libChooseServer(c.results, c.remembered, c.cachedSize))
        end for
    else if t = "titles" then
        out = []
        for each name in inp.names
            tok = libEpisodeToken(name)
            e = 0
            if tok <> invalid then e = tok.e
            out.Push({ token: tok, title: epTitleFrom(name, e), season: libSeasonNumber(name) })
        end for
    else if t = "ids" then
        out = {
            movie: libMovieId(inp.folder), show: libShowId(inp.show),
            episode: libEpisodeId(inp.show, inp.s, inp.e), legacy: libLegacyAliases(inp.v4)
        }
    else if t = "watch_fill" then
        ' A long viewing history for several profiles, saved through the real
        ' registry: every profile finished `count` titles, some left part-way.
        store = regStore("mq-watch")
        state = { list: [], active: "a" }
        for each pid in ["a", "b", "c", "d"]
            state.list.Push({ id: pid, name: pid, mat: 3 })
        end for
        for each pid in ["a", "b", "c", "d"]
            ws = {}
            for i = 1 to inp.count
                id = sha8(pid + "ep" + i.ToStr())
                if i mod 3 = 0 then
                    ws[id] = { p: 1234 + i, d: 2700 + i, w: 0, t: 1790000000 + i * 60 }
                else
                    ws[id] = { p: 0, d: 2700 + i, w: 1, t: 1790000000 + i * 60 }
                end if
            end for
            profSaveWatch(store, state, pid, ws, invalid, true)
        end for
        sec = CreateObject("roRegistrySection", "mq-watch")
        bytes = 0
        for each key in sec.GetKeyList()
            bytes = bytes + Len(key) + Len(sec.Read(key))
        end for
        newest = sha8("d" + "ep" + inp.count.ToStr())
        out = { bytes: bytes, budget: wsBudget(), entries: profLoadWatch(store, "d", invalid).Count(), newestKept: profLoadWatch(store, "d", invalid).DoesExist(newest) }
    else if t = "watch_migrate" then
        sec = CreateObject("roRegistrySection", "marquee")
        for each k in inp.seed
            sec.Write(k, inp.seed[k])
        end for
        sec.Flush()
        moved = legacyRekey(regStore("marquee"), inp.aliases)
        state = {}
        for each k in sec.GetKeyList()
            state[k] = sec.Read(k)
        end for
        out = { moved: moved, state: state }
    else if t = "task" then
        ' CatalogTask's steps, with m.top standing in for the Task node
        m.top = { catalog: invalid, status: { state: "", name: "" } }
        m.mode = "auto"
        m.force = false
        reg = CreateObject("roRegistrySection", "libraryserver")
        for each k in inp.remember
            reg.Write(k, inp.remember[k])
        end for
        if inp.cache <> invalid then WriteAsciiFile(cachePath(), FormatJson(inp.cache))
        if inp.legacy <> invalid then WriteAsciiFile(legacyCachePath(), FormatJson(inp.legacy))
        sec = CreateObject("roRegistrySection", "marquee")
        for each k in inp.watch
            sec.Write(k, inp.watch[k])
        end for
        flags = CreateObject("roRegistrySection", "marqueeflags")
        for each k in inp.flags
            flags.Write(k, inp.flags[k])
        end for
        out = { steps: [] }
        migrateLegacy()
        shown = publishCache()
        out.steps.Push(taskStep("cold start"))
        for i = 1 to inp.scans
            m.top.catalog = invalid
            shown = scanOnce(shown)
            out.steps.Push(taskStep("scan"))
        end for
        out.remembered = { udn: reg.Read("udn"), location: reg.Read("location") }
        out.watch = {}
        for each k in sec.GetKeyList()
            out.watch[k] = sec.Read(k)
        end for
        out["legacyLeft"] = CreateObject("roFileSystem").Exists(legacyCachePath())
        ' The scene's step once the catalog is here: the profiles open and the
        ' re-keyed state moves into the first adult profile.
        profiles = profOpen(regStore("mq-profiles"), regStore("mq-watch"), regStore("marquee"), regStore("marqueeflags"), invalid)
        out.profiles = { list: profiles.list, active: profiles.active, watch: {} }
        for each p in profiles.list
            out.profiles.watch[p.id] = profLoadWatch(regStore("mq-watch"), p.id, invalid)
        end for
        out["legacyKeys"] = 0
        for each k in sec.GetKeyList()
            if k.Instr(".") < 0 then out["legacyKeys"] = out["legacyKeys"] + 1
        end for
        out["flagsLeft"] = flags.GetKeyList().Count()
    else if t = "signature" then
        out = libSignature(inp.catalog)
    else if t = "api_task" then
        ' CatalogTask's steps with the settings, cache and USB-free registry
        ' a test prepares: the cold start, then `scans` scans from settings.
        m.top = { catalog: invalid, status: { state: "", name: "" } }
        m.mode = "auto"
        m.src = ""
        m.force = false
        m.cursor = ""
        m.cursorUrl = ""
        if inp.settings <> invalid then
            sec = CreateObject("roRegistrySection", "mq-settings")
            sec.Write("cfg", inp.settings)
            sec.Flush()
        end if
        if inp.cache <> invalid then WriteAsciiFile(cachePath(), FormatJson(inp.cache))
        out = { steps: [] }
        shown = publishCache()
        out.steps.Push(apiStep("cold start", inp.full = true))
        for i = 1 to inp.scans
            m.top.catalog = invalid
            if inp.refreshAt = i then
                m.force = true
                m.cursor = ""
            end if
            shown = scanFromSettings(shown)
            out.steps.Push(apiStep("scan", inp.full = true))
        end for
        out.cached = readJson(cachePath()) <> invalid
    else if t = "probe" then
        out = apiProbe(inp.rec)
    else if t = "pair" then
        start = apiPairStart(inp.url, "Marquee test")
        code = inp.code
        if code = invalid then code = ""
        claim = apiPairClaim(inp.url, code, start.pairingId, "Marquee test")
        ' as ServerTask keeps it: in the settings, never printed
        store = regStore("mq-settings")
        cfg = setLoad(store)
        if claim.ok then
            setUse(cfg, { url: inp.url, name: "", kind: "api", tok: claim.tok, scope: claim.scope })
            setSave(store, cfg)
        end if
        out = { started: start.started, ok: claim.ok, scope: claim.scope, error: claim.error, tokLen: Len(claim.tok), saved: setLoad(store).servers.Count() }
    else if t = "wrong_code" then
        out = apiPairClaim(inp.url, "000000", "", "Marquee test")
    else if t = "ticket" then
        srv = { url: inp.url, tok: inp.tok, profile: "" }
        tk = apiTicket(srv, inp.rid)
        subtitle = apiSubtitle(srv, inp.rid, "tmp:/test-sub.srt")
        text = ""
        if subtitle <> "" then text = ReadAsciiFile(subtitle)
        out = { ticket: tk, subtitle: subtitle, text: text, redacted: setRedact(tk.direct, []) }
    else if t = "watch_sync" then
        srv = { url: inp.url, tok: inp.tok, profile: "" }
        pid = apiProfileId(srv, inp.profile)
        ok = apiWatchPut(srv, pid, rmWatchOut(inp.ws, inp.ids, inp.rids))
        back = rmWatchIn(apiWatchGet(srv, pid), inp.byRid)
        local = inp.local
        changed = rmMergeWatch(local, back)
        out = { pid: pid, ok: ok, back: back, merged: local, changed: changed }
    else if t = "watch_roundtrip" then
        ' One title's progress the way the TV keeps it in step with a /api/v1
        ' server: the catalog from the server the settings name, the library
        ' built from it, then each act as the scene does it (Details' marks,
        ' pushWatch's batch for ServerTask's push, the pull's merge).
        m.top = { catalog: invalid, status: { state: "", name: "" } }
        m.mode = "auto"
        m.src = ""
        m.force = false
        m.cursor = ""
        m.cursorUrl = ""
        sec = CreateObject("roRegistrySection", "mq-settings")
        sec.Write("cfg", inp.settings)
        sec.Flush()
        lib = libBuild(scanFromSettings(invalid), invalid)
        rec = setCurrent(setLoad(regStore("mq-settings")))
        srv = { url: rec.url, tok: rec.tok, profile: "" }
        pid = apiProfileId(srv, inp.profile)
        id = inp.id
        ws = {}
        sent = {}
        out = { pid: pid, rid: lib.byId[id].rid, steps: [] }
        now = inp.now
        ' titles the profile watched before (at home, from the DLNA server)
        if inp.before <> invalid then
            for each bid in inp.before
                wsMarkWatched(ws, bid, now)
            end for
        end if
        for each act in inp.acts
            now = now + 60
            st = { act: act }
            if act = "watch" then
                wsMarkWatched(ws, id, now)
            else if act = "unwatch" then
                wsMarkUnwatched(ws, id, now)
            else if act = "push" then
                batch = rmPushBatch(ws, lib, libVisible(lib, inp.maturity).ids, sent, 200)
                st.sent = batch.ids.Count()
                st.ok = true
                if batch.ids.Count() > 0 then st.ok = apiWatchPut(srv, pid, rmWatchOut(batch.ws, batch.ids, batch.rids))
            else if act = "pull" then
                st.changed = rmMergeWatch(ws, rmWatchIn(apiWatchGet(srv, pid), lib.byRid))
                ' as onWatchPulled: what came from the server is not sent back
                for each cid in st.changed
                    sent[cid] = ws[cid].t
                end for
            end if
            st.ws = ws[id]
            st.watched = wsWatched(ws, id)
            st.state = wsHasState(ws, id)
            out.steps.Push(st)
        end for
    else if t = "registry_budget" then
        ' Settings at their fullest beside a full watch history: each keeps to
        ' its own budget, and the settings never squeeze the progress.
        sstore = regStore("mq-settings")
        cfg = setDefaults()
        for i = 1 to 6
            tok = "mq_"
            for j = 1 to 40
                tok = tok + "abcdefghij"
            end for
            setUse(cfg, { url: "https://server-" + i.ToStr() + ".example-tunnel-name.ts.net/marquee/library", name: "A long server name number " + i.ToStr(), kind: "api", tok: tok + i.ToStr(), scope: "full" })
        end for
        setSave(sstore, cfg)
        store = regStore("mq-watch")
        state = { list: [], active: "a" }
        for each pid in ["a", "b", "c", "d", "e"]
            state.list.Push({ id: pid, name: pid, mat: 3 })
        end for
        for each pid in ["a", "b", "c", "d", "e"]
            ws = {}
            for i = 1 to inp.count
                ws[sha8(pid + "m" + i.ToStr())] = { p: 1234 + i, d: 5400 + i, w: 0, t: 1790000000 + i * 60 }
            end for
            profSaveWatch(store, state, pid, ws, invalid, true)
        end for
        out = { settings: sectionBytes("mq-settings"), watch: sectionBytes("mq-watch"), settingsBudget: setBudget(), watchBudget: wsBudget(), servers: setLoad(sstore).servers.Count(), current: setCurrent(setLoad(sstore)) <> invalid }
    end if
    print "RESULT:" + FormatJson(out)
end sub

function sectionBytes(name as string) as integer
    sec = CreateObject("roRegistrySection", name)
    bytes = 0
    for each key in sec.GetKeyList()
        bytes = bytes + Len(key) + Len(sec.Read(key))
    end for
    return bytes
end function

function apiStep(label as string, full as boolean) as object
    published = invalid
    c = m.top.catalog
    if c <> invalid then
        published = { udn: c.server.udn, size: c.size, sig: c.sig, root: c.root, fromCache: c.fromCache, src: c.src }
        if full then published.catalog = c
    end if
    return { label: label, published: published, status: m.top.status }
end function

function taskStep(label as string) as object
    published = invalid
    c = m.top.catalog
    if c <> invalid then published = { udn: c.server.udn, size: c.size, sig: c.sig, root: c.root, fromCache: c.fromCache }
    return { label: label, published: published, status: m.top.status }
end function
