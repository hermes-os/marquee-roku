' Home's rows, the Movies and TV Shows rows, Play Something and the taste
' model: the desktop's home_rows, play_something, browse::TasteModel and
' MovieRowsModel over one profile's visible library and watch state.
'
' A row is { id, title, cards: [{ k, id }] } where k is "m" (a movie, opens
' its details), "e" (an episode card standing for its show, opens the show
' at that episode) or "s" (a show card). No rule filters by maturity: the
' caller hands in only what the profile may see.

function ROWS_HOME_CARDS() as dynamic
    return 8
end function
function ROWS_IDLE_DAYS() as dynamic
    return 365
end function
function ROWS_RANKED_LIMIT() as dynamic
    return 12
end function
function ROWS_MIN_SMALL() as dynamic
    return 2
end function
function ROWS_GEM_VOTE() as dynamic
    return 7.5
end function
function ROWS_GEM_COUNT() as dynamic
    return 50
end function
function ROWS_SHORT_TONIGHT_S() as dynamic
    return 6000
end function
function ROWS_SEEDS() as dynamic
    return 3
end function
function ROWS_BYW_LIMIT() as dynamic
    return 12
end function
function ROWS_BYW_MIN() as dynamic
    return 4
end function
function ROWS_PS_LIMIT() as dynamic
    return 12
end function
function ROWS_HERO_LONG_S() as dynamic
    return 4500
end function
function ROWS_HERO_SHORT_S() as dynamic
    return 1200
end function

' The calendar a rule reads, from the injectable clock: `now` epoch seconds
' and the viewer's local year, month and day.
function makeClock(now as integer) as object
    dt = CreateObject("roDateTime")
    dt.FromSeconds(now)
    dt.ToLocalTime()
    return { now: now, year: dt.GetYear(), month: dt.GetMonth(), day: dt.GetDayOfMonth() }
end function

function rowsCard(k as string, id as string) as object
    return { k: k, id: id }
end function

function rowsMake(id as string, title as string, cards as object, cap as integer) as object
    total = cards.Count()
    if cap > 0 and cards.Count() > cap then
        cut = []
        for i = 0 to cap - 1
            cut.Push(cards[i])
        end for
        cards = cut
    end if
    return { id: id, title: title, cards: cards, total: total }
end function

function rowsIdsToCards(ids as object, k as string) as object
    out = []
    for each id in ids
        out.Push(rowsCard(k, id))
    end for
    return out
end function

' ---------- taste ----------

sub tasteAdd(weights as object, key as string, w as double)
    if key = "" then return
    if weights[key] = invalid then weights[key] = 0#
    weights[key] = weights[key] + w
end sub

'' browse::TasteModel::build: invalid while the profile has finished nothing.
' Every finished title adds, an episode as much as a film.
function tasteBuild(vis as object, ws as object) as dynamic
    t = { done: {}, genres: {}, directors: {}, cast: {}, keywords: {} }
    finished = []
    for each mv in vis.movies
        if wsWatched(ws, mv.id) then
            t.done[mv.id] = true
            finished.Push(mv)
        end if
    end for
    for each sh in vis.shows
        for each id in sh.eps
            if wsWatched(ws, id) then
                t.done[id] = true
                finished.Push(sh)
            end if
        end for
    end for
    if finished.Count() = 0 then return invalid
    for each it in finished
        n = it.n
        for each g in n.g
            tasteAdd(t.genres, g, 80)
        end for
        if it.meta <> invalid then
            if n.dr <> "" then tasteAdd(t.directors, n.dr, 90)
            count = n.c.Count()
            if count > 5 then count = 5
            for i = 0 to count - 1
                w = 75 - i * 10
                if w < 30 then w = 30
                tasteAdd(t.cast, n.c[i], w)
            end for
            for each k in n.kw
                tasteAdd(t.keywords, k, 95)
            end for
        end if
    end for
    return t
end function

' Sums the weights of a title's genres, director, cast and keywords.
function tasteAffinity(t as dynamic, it as object) as double
    if t = invalid then return 0
    score = 0#
    n = it.n
    for each g in n.g
        v = t.genres[g]
        if v <> invalid then score = score + v
    end for
    if it.meta = invalid then return score
    if n.dr <> "" then
        v = t.directors[n.dr]
        if v <> invalid then score = score + v
    end if
    for each c in n.c
        v = t.cast[c]
        if v <> invalid then score = score + v
    end for
    for each k in n.kw
        v = t.keywords[k]
        if v <> invalid then score = score + v
    end for
    return score
end function

function tasteClamped(t as dynamic, it as object) as double
    a = tasteAffinity(t, it)
    if a > 260 then a = 260
    return a
end function

function metaNum(f as dynamic, field as string) as double
    if f = invalid then return 0
    v = f[field]
    if v = invalid or v < 0 then return 0
    return v
end function

' Affinity, then rating, then newest file, then browse order; at most `limit`.
function tasteRanked(t as object, items as object, limit as integer) as object
    keyed = []
    for each it in items
        keyed.Push({ id: it.id, k: txDesc(tasteAffinity(t, it)) + txDesc(metaNum(it.meta, "va")) + txPad(2147483647 - it.mt, 10) + it.bk })
    end for
    keyed = txSorted(keyed, "k")
    out = []
    for each e in keyed
        if out.Count() = limit then exit for
        out.Push(e.id)
    end for
    return out
end function

' The finished movies, newest file first, browse order on a tie.
function tasteSeeds(movies as object, ws as object, limit as integer) as object
    seeds = []
    for each mv in movies
        if wsWatched(ws, mv.id) then seeds.Push({ mv: mv, k: txPad(2147483647 - mv.mt, 10) + mv.bk })
    end for
    seeds = txSorted(seeds, "k")
    out = []
    for each s in seeds
        if out.Count() = limit then exit for
        out.Push(s.mv)
    end for
    return out
end function

' ---------- Play Something ----------

' play_something weight: 1, the clamped taste over thirty, half the rating,
' popularity over 25 (at most 4), 1 for a backdrop and half for a poster.
function psWeight(it as object, t as dynamic) as double
    w = 1#
    if t <> invalid then w = w + tasteClamped(t, it) / 30
    if it.meta <> invalid then
        w = w + metaNum(it.meta, "va") / 2
        pop = metaNum(it.meta, "po") / 25
        if pop > 4 then pop = 4
        w = w + pop
    end if
    if it.hasBackdrop then w = w + 1
    if it.hasPoster then w = w + 0.5
    return w
end function

' The unwatched movies in the weighted shuffle of `salt`. Movies only.
function psCandidates(vis as object, ws as object, salt as string, t as dynamic) as object
    keyed = []
    seen = {}
    for each mv in vis.movies
        if not wsWatched(ws, mv.id) and not seen.DoesExist(mv.id) then
            seen[mv.id] = true
            w = psWeight(mv, t)
            if w < 1 then w = 1
            r = stableUnit(mv.id + "|" + salt)
            key = r ^ (1 / w)
            keyed.Push({ id: mv.id, k: txPad(999999999 - Int(key * 999999999), 10) + mv.bk + Chr(1) + mv.id })
        end if
    end for
    keyed = txSorted(keyed, "k")
    out = []
    for each e in keyed
        out.Push(e.id)
    end for
    return out
end function

' ---------- dated rows ----------

' Newest first; an unknown time is the oldest; title then id on a tie.
function rowsNewestFirst(dated as object) as object
    for each d in dated
        d.k = txPad(2147483647 - d.when, 10) + LCase(d.title) + Chr(1) + d.card.id
    end for
    dated = txSorted(dated, "k")
    out = []
    for each d in dated
        out.Push(d.card)
    end for
    return out
end function

' Movies with a resume point, and one card per started show for the episode
' to continue with; most recently played first. A title idle 365 days leaves
' the row (its watch state stays).
function rowsContinueWatching(vis as object, lib as object, ws as object, now as integer) as object
    cutoff = now - ROWS_IDLE_DAYS() * 86400
    dated = []
    for each mv in vis.movies
        if wsHasProgress(ws, mv.id) then
            t = wsLast(ws, mv.id)
            if not (t > 0 and t <= cutoff) then dated.Push({ when: t, title: mv.title, card: rowsCard("m", mv.id) })
        end if
    end for
    for each sh in vis.shows
        idx = showContinueIndex(lib, sh, ws)
        if idx >= 0 then
            last = 0
            for each id in sh.eps
                if wsHasState(ws, id) and wsLast(ws, id) > last then last = wsLast(ws, id)
            end for
            if not (last > 0 and last <= cutoff) then dated.Push({ when: last, title: sh.title, card: rowsCard("e", sh.eps[idx]) })
        end if
    end for
    return rowsNewestFirst(dated)
end function

' Watched movies, and per show its most recently watched episode.
function rowsRecentlyWatched(vis as object, ws as object) as object
    dated = []
    for each mv in vis.movies
        if wsWatched(ws, mv.id) and wsLast(ws, mv.id) > 0 then dated.Push({ when: wsLast(ws, mv.id), title: mv.title, card: rowsCard("m", mv.id) })
    end for
    for each sh in vis.shows
        latest = ""
        latestT = 0
        for each id in sh.eps
            if wsWatched(ws, id) then
                t = wsLast(ws, id)
                if t > 0 and (latest = "" or t > latestT) then
                    latest = id
                    latestT = t
                end if
            end if
        end for
        if latest <> "" then dated.Push({ when: latestT, title: sh.title, card: rowsCard("e", latest) })
    end for
    return rowsNewestFirst(dated)
end function

' Every movie and show by file date, newest first; watched titles stay.
function rowsRecentlyAdded(vis as object) as object
    dated = []
    for each mv in vis.movies
        dated.Push({ when: mv.mt, title: mv.title, card: rowsCard("m", mv.id) })
    end for
    for each sh in vis.shows
        dated.Push({ when: sh.mt, title: sh.title, card: rowsCard("s", sh.id) })
    end for
    return rowsNewestFirst(dated)
end function

function rowsBrowseSorted(items as object) as object
    return txSorted(items, "bk")
end function

' Holiday Movies: the strongest signal first, browse order within a score.
function rowsHolidayIds(movies as object) as object
    keyed = []
    for each mv in movies
        if mv.hol > 0 then keyed.Push({ id: mv.id, k: txDesc(mv.hol) + mv.bk })
    end for
    out = []
    if keyed.Count() < 2 then return out
    for each e in txSorted(keyed, "k")
        out.Push(e.id)
    end for
    return out
end function

' One row per decade of two or more movies, newest decade first, each in
' title order.
function rowsDecades(movies as object) as object
    byDecade = {}
    for each mv in movies
        if mv.year > 0 then
            d = ((mv.year \ 10) * 10).toStr()
            if byDecade[d] = invalid then byDecade[d] = []
            byDecade[d].Push({ id: mv.id, k: LCase(mv.title) })
        end if
    end for
    decades = []
    for each d in byDecade
        if byDecade[d].Count() >= 2 then decades.Push({ d: d, k: txPad(9999 - Val(d), 4) })
    end for
    decades.SortBy("k")
    rows = []
    for each entry in decades
        ids = []
        for each e in txSorted(byDecade[entry.d], "k")
            ids.Push(e.id)
        end for
        rows.Push({ id: "decade-" + entry.d + "s", title: "The " + entry.d + "s", ids: ids })
    end for
    return rows
end function

' ---------- seasonal and hero score ----------

' heroScore: rating x 100, 180 for a backdrop, 50 for a poster, +30 from 75
' minutes and -180 under 20 (a recorded length only), and up to 70 for a
' file as new as the newest.
function heroScore(it as object, dur as integer, date as integer, newest as integer) as double
    score = metaNum(it.meta, "va") * 100
    if it.hasBackdrop then score = score + 180
    if it.k = "s" or it.hasPoster then score = score + 50
    if dur > 0 then
        if dur >= ROWS_HERO_LONG_S() then score = score + 30
        if dur < ROWS_HERO_SHORT_S() then score = score - 180
    end if
    if newest >= 0 then
        age = newest - date
        if age < 0 then age = 0
        bonus = 70 - (age / 2592000.0) * 70
        if bonus > 0 then score = score + bonus
    end if
    return score
end function

function rowsHasGenre(it as object, names as object) as boolean
    for each want in names
        if it.n.gset.DoesExist(want) then return true
    end for
    return false
end function

function isOctoberHorror(it as object) as boolean
    if rowsHasGenre(it, ["horror"]) then return true
    hay = it.n.hay
    return hay.Instr("halloween") >= 0 or hay.Instr("haunted") >= 0 or hay.Instr("ghost") >= 0
end function

function isSummerBlockbuster(it as object) as boolean
    if not rowsHasGenre(it, ["action", "adventure", "science fiction", "sci fi", "fantasy"]) then return false
    return metaNum(it.meta, "vc") >= 100 or metaNum(it.meta, "po") >= 10 or metaNum(it.meta, "va") >= 7.0
end function

' October Horror in October, Summer Blockbusters from June to August, each with
' two or more movies, in an order that holds for the day.
function rowsSeasonal(movies as object, ws as object, clock as object) as object
    rows = []
    if movies.Count() = 0 then return rows
    pick = invalid
    if clock.month = 10 then
        chosen = []
        for each mv in movies
            if isOctoberHorror(mv) then chosen.Push(mv)
        end for
        if chosen.Count() >= 2 then pick = { id: "seasonal-october-horror", title: "October Horror", items: chosen }
    end if
    if pick = invalid and clock.month >= 6 and clock.month <= 8 then
        chosen = []
        for each mv in movies
            if isSummerBlockbuster(mv) then chosen.Push(mv)
        end for
        if chosen.Count() >= 2 then pick = { id: "seasonal-summer-blockbusters", title: "Summer Blockbusters", items: chosen }
    end if
    if pick = invalid then return rows
    newest = -1
    for each mv in pick.items
        if mv.mt > newest then newest = mv.mt
    end for
    salt = pick.id + "-" + clock.year.toStr() + "-" + clock.month.toStr() + "-" + clock.day.toStr()
    keyed = []
    for each mv in pick.items
        sc = heroScore(mv, libDuration(mv, ws), mv.mt, newest) + stableUnit(mv.id + "|" + salt)
        keyed.Push({ id: mv.id, k: txDesc(sc) + mv.bk })
    end for
    ids = []
    for each e in txSorted(keyed, "k")
        ids.Push(e.id)
    end for
    rows.Push({ id: pick.id, title: pick.title, ids: ids })
    return rows
end function

' ---------- taste rows ----------

' The similarity index over the visible movies, made when first asked for.
function rowsSim(vis as object) as object
    if vis.sim = invalid then vis.sim = simBuild(vis.movies)
    return vis.sim
end function

function rowsTaste(vis as object, ws as object, t as dynamic) as object
    rows = []
    if t = invalid then return rows
    movies = vis.movies
    seeds = tasteSeeds(movies, ws, ROWS_SEEDS())
    if seeds.Count() > 0 then
        sim = rowsSim(vis)
        ' Only watched titles are skipped, so this many always fills the row.
        want = ROWS_BYW_LIMIT()
        for each id in ws
            if ws[id].w = 1 then want = want + 1
        end for
        for each seed in seeds
            ids = []
            for each id in simSimilarIds(sim, seed.id, want)
                if vis.ids.DoesExist(id) and not wsWatched(ws, id) then
                    ids.Push(id)
                    if ids.Count() = ROWS_BYW_LIMIT() then exit for
                end if
            end for
            if ids.Count() >= ROWS_BYW_MIN() then rows.Push({ id: "because-you-watched-" + seed.id, title: "Because You Watched " + seed.title, ids: ids })
        end for
    end if
    gems = []
    for each mv in movies
        if not wsWatched(ws, mv.id) and mv.meta <> invalid then
            if metaNum(mv.meta, "va") >= ROWS_GEM_VOTE() and metaNum(mv.meta, "vc") >= ROWS_GEM_COUNT() then gems.Push(mv)
        end if
    end for
    ranked = tasteRanked(t, gems, ROWS_RANKED_LIMIT())
    if ranked.Count() >= ROWS_MIN_SMALL() then rows.Push({ id: "hidden-gems", title: "Hidden Gems", ids: ranked })
    short = []
    for each mv in movies
        if not wsWatched(ws, mv.id) then
            rt = libRuntime(mv, ws)
            if rt > 0 and rt <= ROWS_SHORT_TONIGHT_S() then short.Push(mv)
        end if
    end for
    ranked = tasteRanked(t, short, ROWS_RANKED_LIMIT())
    if ranked.Count() >= ROWS_MIN_SMALL() then rows.Push({ id: "short-tonight", title: "Short Tonight", ids: ranked })
    return rows
end function

' Which side of every length the derived rows read a movie's recorded length
' is on (unknown, the Short Tonight limit, 20 and 75 minutes).
function rowsLengthBucket(d as integer) as integer
    if d <= 0 then return 0
    b = 1
    if d > ROWS_SHORT_TONIGHT_S() then b = b + 1
    if d >= ROWS_HERO_SHORT_S() then b = b + 1
    if d >= ROWS_HERO_LONG_S() then b = b + 1
    return b
end function

' What the taste, seasonal and Play Something rows depend on in `ws`: which
' titles are watched and which length bucket each recorded length is in. A
' position saved while a film plays changes neither, so the rows are kept.
function rowsWatchSignature(ws as object) as string
    parts = []
    for each id in ws
        v = ws[id]
        if v.w = 1 then
            parts.Push(id + "w" + rowsLengthBucket(v.d).toStr())
        else if v.d > 0 then
            parts.Push(id + "b" + rowsLengthBucket(v.d).toStr())
        end if
    end for
    parts.Sort()
    return stableHash(parts.Join(",")).toStr() + "/" + parts.Count().toStr()
end function

' What Home keeps between requests for one profile: the derived rows and the
' hero (heroHome), with their signatures and how often each was built.
function rowsNewState() as object
    return { derived: invalid, derivedSig: "", derivedBuilds: 0, hero: invalid, heroSig: "", heroBuilds: 0 }
end function

' The rows that depend on the library, the watched set and the day, built
' again only when one of those changes (the desktop's DerivedRowsCache).
function rowsDerived(state as object, vis as object, ws as object, clock as object) as object
    day = clock.year.toStr() + "-" + clock.month.toStr() + "-" + clock.day.toStr()
    sig = vis.sig + "|" + rowsWatchSignature(ws) + "|" + day
    if state.derived <> invalid and state.derivedSig = sig then return state.derived
    t = tasteBuild(vis, ws)
    ps = []
    for each id in psCandidates(vis, ws, "home", t)
        if ps.Count() = ROWS_PS_LIMIT() then exit for
        ps.Push(id)
    end for
    derived = { taste: t, ps: ps, tasteRows: rowsTaste(vis, ws, t), seasonal: rowsSeasonal(vis.movies, ws, clock) }
    state.derived = derived
    state.derivedSig = sig
    state.derivedBuilds = state.derivedBuilds + 1
    return derived
end function

' What depends on the visible titles alone (holiday, decades, browse order,
' Recently Added),
' built once per library and profile maturity.
function rowsLibraryRows(vis as object) as object
    if vis.libRows <> invalid then return vis.libRows
    sorted = []
    for each mv in rowsBrowseSorted(vis.movies)
        sorted.Push(mv.id)
    end for
    vis.libRows = { holiday: rowsHolidayIds(vis.movies), decades: rowsDecades(vis.movies), allMovies: sorted, recentlyAdded: rowsRecentlyAdded(vis) }
    return vis.libRows
end function

' Home's rows in the desktop order. `state` carries the derived rows between
' calls ({ derived, derivedSig, derivedBuilds }).
function rowsHome(state as object, vis as object, lib as object, ws as object, clock as object) as object
    libRows = rowsLibraryRows(vis)
    derived = rowsDerived(state, vis, ws, clock)
    rows = []
    rowsAppend(rows, rowsMake("continue-watching", "Continue Watching", rowsContinueWatching(vis, lib, ws, clock.now), ROWS_HOME_CARDS()))
    rowsAppend(rows, rowsMake("recently-watched", "Recently Watched", rowsRecentlyWatched(vis, ws), ROWS_HOME_CARDS()))
    rowsAppend(rows, rowsMake("play-something", "Play Something", rowsIdsToCards(derived.ps, "m"), ROWS_HOME_CARDS()))
    for each r in derived.tasteRows
        rowsAppend(rows, rowsMake(r.id, r.title, rowsIdsToCards(r.ids, "m"), ROWS_HOME_CARDS()))
    end for
    for each r in derived.seasonal
        rowsAppend(rows, rowsMake(r.id, r.title, rowsIdsToCards(r.ids, "m"), ROWS_HOME_CARDS()))
    end for
    rowsAppend(rows, rowsMake("recently-added", "Recently Added", libRows.recentlyAdded, ROWS_HOME_CARDS()))
    rowsAppend(rows, rowsMake("holiday-movies", "Holiday Movies", rowsIdsToCards(libRows.holiday, "m"), ROWS_HOME_CARDS()))
    for each r in libRows.decades
        rowsAppend(rows, rowsMake(r.id, r.title, rowsIdsToCards(r.ids, "m"), ROWS_HOME_CARDS()))
    end for
    rowsAppend(rows, rowsMake("all-movies", "All Movies", rowsIdsToCards(libRows.allMovies, "m"), ROWS_HOME_CARDS()))
    return rows
end function

sub rowsAppend(rows as object, row as object)
    if row.total > 0 then rows.Push(row)
end sub

' Genre rows over `items` (each in browse order): one per genre in
' case-insensitive order, skipping a genre that holds every title.
function rowsByGenre(items as object, k as string, prefix as string) as object
    sorted = rowsBrowseSorted(items)
    byGenre = {}
    names = []
    for each it in sorted
        for each g in it.genres
            if g <> "Other" then
                key = LCase(g)
                if byGenre[key] = invalid then
                    byGenre[key] = { title: g, ids: [] }
                    names.Push({ key: key })
                end if
                byGenre[key].ids.Push(it.id)
            end if
        end for
    end for
    names.SortBy("key")
    rows = []
    for each n in names
        g = byGenre[n.key]
        if g.ids.Count() < sorted.Count() then rows.Push(rowsMake(prefix + g.title, g.title, rowsIdsToCards(g.ids, k), 0))
    end for
    return rows
end function

' Movies: Holiday Movies, a row per genre, All Movies.
function rowsMovies(vis as object) as object
    rows = []
    libRows = rowsLibraryRows(vis)
    rowsAppend(rows, rowsMake("holiday-movies", "Holiday Movies", rowsIdsToCards(libRows.holiday, "m"), 0))
    for each r in rowsByGenre(vis.movies, "m", "genre-")
        rows.Push(r)
    end for
    rowsAppend(rows, rowsMake("all-movies", "All Movies", rowsIdsToCards(libRows.allMovies, "m"), 0))
    return rows
end function

' TV Shows: a row per genre, All Shows.
function rowsShows(vis as object) as object
    rows = rowsByGenre(vis.shows, "s", "tv-genre-")
    all = []
    for each sh in rowsBrowseSorted(vis.shows)
        all.Push(rowsCard("s", sh.id))
    end for
    rowsAppend(rows, rowsMake("all-shows", "All Shows", all, 0))
    return rows
end function
