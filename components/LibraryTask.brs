' Builds the browse content off the render thread: the library from the
' catalog and the cached TMDB facts, then, on request, Home's rows and hero,
' the Movies and TV Shows rows, search results and More Like This, as
' ContentNode trees ready for a RowList. Caches what depends on the library
' alone, and the rows that depend on the watched set and the day
' (rowsDerived), so a request after a film plays recomputes only what moved.
'
' Fields: catalog (in), metaVersion (in: re-read the TMDB cache), request (in:
' { id, kind, maturity, ws, now, query, itemId, profileId }), lib (out),
' response (out: { id, kind, content, ... }; each row node carries its rowId).

sub init()
    m.top.functionName = "taskMain"
end sub

sub taskMain()
    port = CreateObject("roMessagePort")
    m.top.observeField("catalog", port)
    m.top.observeField("metaVersion", port)
    m.top.observeField("request", port)
    m.cat = invalid
    m.lib = invalid
    m.visByMat = {}
    m.derivedByProfile = {}
    m.pending = invalid
    if m.top.catalog <> invalid then rebuildLibrary()
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent" then
            f = msg.getField()
            if f = "catalog" or f = "metaVersion" then
                rebuildLibrary()
                if m.pending <> invalid then
                    req = m.pending
                    m.pending = invalid
                    answer(req)
                end if
            else if f = "request" then
                req = msg.getData()
                if m.lib = invalid then
                    m.pending = req
                else
                    answer(req)
                end if
            end if
        end if
    end while
end sub

function readMeta() as object
    fs = CreateObject("roFileSystem")
    path = "cachefs:/marquee-tmdb.json"
    if not fs.Exists(path) then return {}
    text = ReadAsciiFile(path)
    if text = invalid or text = "" then return {}
    cache = ParseJson(text)
    if cache = invalid or cache.e = invalid then return {}
    return tmdbFacts(cache)
end function

sub rebuildLibrary()
    cat = m.top.catalog
    if cat = invalid or cat.movies = invalid then return
    clock = CreateObject("roTimespan")
    meta = readMeta()
    meta.__version = m.top.metaVersion
    m.lib = libBuild(cat, meta)
    m.lib.root = cat.root
    m.visByMat = {}
    m.derivedByProfile = {}
    print "LIBRARY: built movies="; m.lib.movies.Count(); " shows="; m.lib.shows.Count(); " facts="; meta.Count() - 1; " ms="; clock.TotalMilliseconds()
    m.top.lib = m.lib
end sub

function visFor(maturity as integer) as object
    key = maturity.toStr()
    if m.visByMat[key] = invalid then m.visByMat[key] = libVisible(m.lib, maturity)
    return m.visByMat[key]
end function

sub answer(req as object)
    clock = CreateObject("roTimespan")
    vis = visFor(req.maturity)
    ws = req.ws
    if ws = invalid then ws = {}
    res = { id: req.id, kind: req.kind }
    if req.kind = "home" then
        state = m.derivedByProfile[req.profileId]
        if state = invalid then
            state = { derived: invalid, derivedSig: "", derivedBuilds: 0 }
            m.derivedByProfile[req.profileId] = state
        end if
        c = makeClock(req.now)
        rows = rowsHome(state, vis, m.lib, ws, c)
        hero = heroBuild(vis, m.lib, ws, c, state.derived.taste)
        res.content = contentRows(rows, hero, m.lib, ws)
    else if req.kind = "movies" then
        rows = rowsMovies(vis)
        res.content = contentRows(rows, [], m.lib, ws)
    else if req.kind = "shows" then
        rows = rowsShows(vis)
        res.content = contentRows(rows, [], m.lib, ws)
    else if req.kind = "search" then
        found = searchLibrary(vis, m.lib, req.query)
        rows = []
        rowsAppend(rows, rowsMake("search-movies", "Movies", rowsIdsToCards(found.movies, "m"), 0))
        rowsAppend(rows, rowsMake("search-shows", "Shows", rowsIdsToCards(found.shows, "s"), 0))
        rowsAppend(rows, rowsMake("search-episodes", "Episodes", rowsIdsToCards(found.episodes, "e"), 40))
        res.total = found.movies.Count() + found.shows.Count() + found.episodes.Count()
        res.query = req.query
        res.content = contentRows(rows, [], m.lib, ws)
    else if req.kind = "similar" then
        item = m.lib.byId[req.itemId]
        ids = []
        if item <> invalid and item.k = "m" and vis.ids.DoesExist(item.id) then
            for each id in simSimilarIds(rowsSim(vis), item.id, 12)
                if vis.ids.DoesExist(id) then ids.Push(id)
            end for
            res.content = contentRows([rowsMake("more-like-this", "More Like This", rowsIdsToCards(ids, "m"), 0)], [], m.lib, ws)
        else if item <> invalid and item.k = "s" and vis.ids.DoesExist(item.id) then
            ids = simSimilarShows(vis.shows, item, 12)
            res.content = contentRows([rowsMake("more-like-this", "More Like This", rowsIdsToCards(ids, "s"), 0)], [], m.lib, ws)
        end if
        res.itemId = req.itemId
        res.count = ids.Count()
    else if req.kind = "playsomething" then
        state = m.derivedByProfile[req.profileId]
        taste = invalid
        if state <> invalid and state.derived <> invalid then taste = state.derived.taste
        if taste = invalid then taste = tasteBuild(vis, m.lib, ws)
        res.ids = psCandidates(vis, ws, req.salt, taste)
    end if
    print "LIBRARY: "; req.kind; " ms="; clock.TotalMilliseconds()
    m.top.response = res
end sub
