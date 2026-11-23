' Test driver for the catalog logic: tests/brs_runner.py runs it under
' brs-cli together with the channel's own Utils/Dlna/Library/WatchState files.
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
        ' a long viewing history: every episode touched, some finished
        for i = 1 to inp.count
            id = sha8("ep" + i.ToStr())
            if i mod 3 = 0 then
                wsStore(id, 0, 1, 1)
            else
                wsStore(id, 1234 + i, 2700 + i, 0)
            end if
            if i mod 25 = 0 then wsPrune(wsBudget())
        end for
        wsPrune(wsBudget())
        newest = sha8("ep" + inp.count.ToStr())
        out = { bytes: wsBytes(), budget: wsBudget(), entries: CreateObject("roRegistrySection", "marquee").GetKeyList().Count(), newestKept: wsLoadAll().DoesExist(newest) }
    else if t = "watch_migrate" then
        sec = CreateObject("roRegistrySection", "marquee")
        for each k in inp.seed
            sec.Write(k, inp.seed[k])
        end for
        sec.Flush()
        moved = wsMigrate(inp.aliases)
        state = {}
        for each k in sec.GetKeyList()
            state[k] = sec.Read(k)
        end for
        out = { moved: moved, state: state }
    else if t = "task" then
        ' CatalogTask's steps, with m.top standing in for the Task node
        m.top = { catalog: invalid, status: { state: "", name: "" } }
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
    else if t = "signature" then
        out = libSignature(inp.catalog)
    end if
    print "RESULT:" + FormatJson(out)
end sub

function taskStep(label as string) as object
    published = invalid
    c = m.top.catalog
    if c <> invalid then published = { udn: c.server.udn, size: c.size, sig: c.sig, root: c.root, fromCache: c.fromCache }
    return { label: label, published: published, status: m.top.status }
end function
