' The library as every rule reads it: movies, shows and episodes built once
' from the catalog and the cached TMDB facts, with everything that depends on
' the titles alone (genres, maturity, franchise, browse key, holiday score)
' worked out here, so nothing downstream recomputes it per progress record.
'
' Watch state never lives on an item. Rules read it from `ws`, one profile's
' map of id -> { p: position s, d: length s, w: 0/1 watched, t: last played
' epoch s }, so two profiles over one library share every item.

function metaKey(kind as string, title as string, year as integer) as string
    return metaKeyOf(kind, normText(title), year)
end function

function metaKeyOf(kind as string, normalizedTitle as string, year as integer) as string
    return kind + "|" + normalizedTitle + "|" + year.toStr()
end function

function tmdbImage(size as string, path as dynamic) as string
    if path = invalid or path = "" then return ""
    return "https://image.tmdb.org/t/p/" + size + path
end function

' `meta` maps metaKey -> facts ({ g, ov, c, dr, va, vc, ce, rt, po, co, kw,
' pp, bp, rd }); missing titles have none.
function libBuild(cat as object, meta as dynamic) as object
    if meta = invalid then meta = {}
    sig = ""
    if cat.sig <> invalid then sig = cat.sig
    if meta.DoesExist("__version") then sig = sig + "/" + meta.__version.toStr()
    src = "dlna"
    if cat.src = "api" then src = "api"
    lib = { movies: [], shows: [], byId: {}, byRid: {}, root: cat.root, sig: sig, src: src, serverKind: "" }
    if src = "api" and cat.server <> invalid and cat.server.kind <> invalid then lib.serverKind = cat.server.kind
    for each mv in cat.movies
        nt = normText(mv.title)
        facts = meta[metaKeyOf("m", nt, mv.year)]
        local = plLocalGenres("movie", mv.title, mv.genre)
        ' a /api/v1 server's genres stand in for TMDB's when the TV has none
        gfacts = facts
        if gfacts = invalid and mv.gen <> invalid and mv.gen.Count() > 0 then gfacts = { g: mv.gen }
        genres = plDisplayGenres(local, gfacts)
        cert = invalid
        if facts <> invalid then cert = facts.ce
        ' a /api/v1 server's own certification when TMDB has none
        if (cert = invalid or cert = "") and mv.cert <> invalid and mv.cert <> "" then cert = mv.cert
        fam = franchiseKeyOf(nt)
        norm = libNorm(nt, genres, facts)
        backdrop = cuMovieFanart(cat, mv)
        if backdrop = "" and facts <> invalid then backdrop = tmdbImage("w1280", facts.bp)
        ' Local art wins; TMDB's poster fills a folder without one, then the
        ' folder's fanart.
        poster = cuMoviePoster(cat, mv)
        if poster = "" and facts <> invalid then poster = tmdbImage("w342", facts.pp)
        if poster = "" then poster = cuMovieFanart(cat, mv)
        item = {
            id: mv.id, k: "m", title: mv.title, year: mv.year, folder: mv.genre,
            meta: facts, genres: genres, mat: libStricter(plMaturity(cert, genres, mv.genre), mv.smat),
            fam: fam, bk: browseKeyOf(nt, mv.title, mv.year, fam),
            hol: holidayScoreOf(nt, norm.hay), n: norm,
            mt: cuFileDate(mv), poster: poster, backdrop: backdrop,
            hasBackdrop: backdrop <> "", hasPoster: poster <> "",
            video: cuMovieVideo(cat, mv), sub: cuMovieSubtitle(cat, mv),
            fmt: cuFormat(mv), file: libFileName(mv.title, mv.year), rid: libRid(mv)
        }
        lib.movies.Push(item)
        lib.byId[item.id] = item
        if item.rid <> "" then lib.byRid[item.rid] = item.id
    end for
    for each sh in cat.shows
        nt = normText(sh.title)
        facts = meta[metaKeyOf("s", nt, sh.year)]
        local = plLocalGenres("show", sh.title, invalid)
        genres = plDisplayGenres(local, facts)
        cert = invalid
        if facts <> invalid then cert = facts.ce
        fam = franchiseKeyOf(nt)
        norm = libNorm(nt, genres, facts)
        backdrop = cuShowFanart(cat, sh)
        if backdrop = "" and facts <> invalid then backdrop = tmdbImage("w1280", facts.bp)
        poster = cuShowPoster(cat, sh)
        if poster = "" and facts <> invalid then poster = tmdbImage("w342", facts.pp)
        if poster = "" then poster = backdrop
        ' Wide episode cards: the episode's own .jpg, then the show's fanart,
        ' then its poster.
        epFallback = backdrop
        if epFallback = "" then epFallback = poster
        show = {
            id: sh.id, k: "s", title: sh.title, year: sh.year, meta: facts, genres: genres,
            mat: libStricter(plMaturity(cert, genres, invalid), sh.smat), rid: libRid(sh), fam: fam, bk: browseKeyOf(nt, sh.title, sh.year, fam), n: norm,
            hol: holidayScoreOf(nt, norm.hay),
            poster: poster, backdrop: backdrop, hasBackdrop: backdrop <> "",
            eps: [], seasons: [], mt: 0
        }
        episodes = []
        for each season in sh.seasons
            for each ep in season.eps
                e = {
                    id: ep.id, k: "e", showId: sh.id, s: ep.s, e: ep.e, title: ep.title,
                    video: cuEpisodeVideo(cat, ep), sub: cuEpisodeSubtitle(cat, ep),
                    thumb: cuEpisodeThumb(cat, ep), mt: cuFileDate(ep), fmt: cuFormat(ep), rid: libRid(ep)
                }
                if e.thumb = "" then e.thumb = epFallback
                e.sk = txPad(ep.s, 4) + txPad(ep.e, 5)
                episodes.Push(e)
                if e.mt > show.mt then show.mt = e.mt
            end for
        end for
        episodes = txSorted(episodes, "sk")
        for each e in episodes
            show.eps.Push(e.id)
            n = show.seasons.Count()
            if n = 0 or show.seasons[n - 1].n <> e.s then show.seasons.Push({ n: e.s, eps: [] })
            show.seasons[show.seasons.Count() - 1].eps.Push(e.id)
            lib.byId[e.id] = e
            if e.rid <> "" then lib.byRid[e.rid] = e.id
        end for
        if show.eps.Count() > 0 then
            lib.shows.Push(show)
            lib.byId[show.id] = show
        end if
    end for
    return lib
end function

' The server's own id of a title from /api/v1, "" for a DLNA title.
function libRid(entry as object) as string
    if entry.rid <> invalid then return entry.rid
    return ""
end function

' The stricter of the channel's own maturity for a title and the one a
' /api/v1 server gives it (-1 or absent: none): a Kids profile sees a title
' only when both allow it.
function libStricter(level as integer, serverLevel as dynamic) as integer
    if serverLevel <> invalid and serverLevel > level then return serverLevel
    return level
end function

' The normalized names the taste, similarity and seasonal rules compare,
' made once per title: genres, director, cast, keywords, and the haystack of
' title, overview and genres the seasonal words are looked for in.
' `normalizedTitle` is the title through normText already.
function libNorm(normalizedTitle as string, genres as object, facts as dynamic) as object
    n = { g: [], gset: {}, dr: "", c: [], kw: [], hay: "" }
    for each k in normList(genres)
        if k <> "" and not n.gset.DoesExist(k) then
            n.gset[k] = true
            n.g.Push(k)
        end if
    end for
    ov = ""
    if facts <> invalid then
        if facts.dr <> invalid then n.dr = normText(facts.dr)
        if facts.c <> invalid then n.c = normList(facts.c)
        if facts.kw <> invalid then n.kw = normList(facts.kw)
        if facts.ov <> invalid then ov = normText(facts.ov)
    end if
    n.hay = normalizedTitle + " " + ov + " " + n.g.Join(" ")
    return n
end function

' The name the library gives a movie's file ("Title (Year)"); search matches
' it after the title, as the desktop matches the file name.
function libFileName(title as string, year as integer) as string
    if year > 0 then return title + " (" + year.toStr() + ")"
    return title
end function

' The titles a profile of `maturity` may see. Episodes follow their show.
function libVisible(lib as object, maturity as integer) as object
    vis = { movies: [], shows: [], ids: {}, maturity: maturity, sig: lib.sig + "#" + maturity.toStr() }
    for each mv in lib.movies
        if plAllows(maturity, mv.mat) then
            vis.movies.Push(mv)
            vis.ids[mv.id] = true
        end if
    end for
    for each sh in lib.shows
        if plAllows(maturity, sh.mat) then
            vis.shows.Push(sh)
            vis.ids[sh.id] = true
            for each id in sh.eps
                vis.ids[id] = true
            end for
        end if
    end for
    return vis
end function

' ---- watch state reads ----

function wsGet(ws as object, id as string) as dynamic
    return ws[id]
end function

function wsWatched(ws as object, id as string) as boolean
    v = ws[id]
    return v <> invalid and v.w = 1
end function

' In progress: a resume point and not watched.
function wsHasProgress(ws as object, id as string) as boolean
    v = ws[id]
    return v <> invalid and v.w <> 1 and v.p > 0
end function

function wsHasState(ws as object, id as string) as boolean
    v = ws[id]
    return v <> invalid and (v.w = 1 or v.p > 0)
end function

' When the profile last played the title; 0 when unknown.
function wsLast(ws as object, id as string) as integer
    v = ws[id]
    if v = invalid then return 0
    return v.t
end function

' The file's length when the player learned it, else TMDB's runtime; 0 unknown.
function libRuntime(item as object, ws as object) as integer
    v = ws[item.id]
    if v <> invalid and v.d > 0 then return v.d
    if item.meta <> invalid and item.meta.rt <> invalid and item.meta.rt > 0 then return item.meta.rt * 60
    return 0
end function

' The length the player recorded (desktop durationSeconds); 0 unknown.
function libDuration(item as object, ws as object) as integer
    v = ws[item.id]
    if v <> invalid and v.d > 0 then return v.d
    return 0
end function

function libProgressPct(ws as object, id as string) as integer
    v = ws[id]
    if v = invalid then return 0
    if v.w = 1 then return 100
    if v.d <= 0 or v.p <= 0 then return 0
    p = Int(100 * v.p / v.d)
    if p > 100 then p = 100
    return p
end function

' ---- show order ----

' show_order::upNextIndexOf: the last episode with any watch state decides. In
' progress, it is up next itself; watched, the one after it (copies of an
' episode already watched skipped), and a show watched through has none (-1).
' An untouched show starts at its first episode.
function showUpNextIndex(lib as object, show as object, ws as object) as integer
    eps = show.eps
    for i = eps.Count() - 1 to 0 step -1
        id = eps[i]
        if wsHasState(ws, id) then
            if wsHasProgress(ws, id) then return i
            seen = {}
            for each cid in eps
                if wsWatched(ws, cid) then
                    c = lib.byId[cid]
                    seen[c.s.toStr() + "x" + c.e.toStr()] = true
                end if
            end for
            nxt = i + 1
            while nxt < eps.Count()
                c = lib.byId[eps[nxt]]
                if not seen.DoesExist(c.s.toStr() + "x" + c.e.toStr()) then exit while
                nxt = nxt + 1
            end while
            if nxt < eps.Count() then return nxt
            return -1
        end if
    end for
    if eps.Count() = 0 then return -1
    return 0
end function

' home_rows::continueIndexOf: an episode left part-way wins (the most recently
' played, the later one on a tie); a show nobody started has none.
function showContinueIndex(lib as object, show as object, ws as object) as integer
    eps = show.eps
    best = -1
    for i = 0 to eps.Count() - 1
        if wsHasProgress(ws, eps[i]) then
            if best < 0 or wsLast(ws, eps[i]) >= wsLast(ws, eps[best]) then best = i
        end if
    end for
    if best >= 0 then return best
    anyState = false
    for each id in eps
        if wsHasState(ws, id) then
            anyState = true
            exit for
        end if
    end for
    if not anyState then return -1
    return showUpNextIndex(lib, show, ws)
end function

' show_order::nextEpisodeIndexAfter: the next episode in aired order, across
' seasons, skipping another copy of the same season and episode. -1 at the end.
function showNextIndexAfter(lib as object, show as object, index as integer) as integer
    eps = show.eps
    if index < 0 or index >= eps.Count() then return -1
    cur = lib.byId[eps[index]]
    for n = index + 1 to eps.Count() - 1
        c = lib.byId[eps[n]]
        if c.s <> cur.s or c.e <> cur.e then return n
    end for
    return -1
end function

function showIndexOf(show as object, epId as string) as integer
    for i = 0 to show.eps.Count() - 1
        if show.eps[i] = epId then return i
    end for
    return -1
end function

function episodeLabel(ep as object) as string
    return "S" + ep.s.toStr() + " E" + ep.e.toStr()
end function
