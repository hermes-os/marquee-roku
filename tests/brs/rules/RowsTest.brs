function suite_rows() as object
    return [
        ["Home rows on a generated library of 650 movies", tRowsHomeBig],
        ["a position saved while playing rebuilds no derived row", tRowsNoRebuildOnProgress],
        ["the hero is kept with the derived rows", tRowsHeroCached],
        ["a title idle 365 days leaves Continue Watching and keeps its state", tRowsIdle],
        ["Continue Watching: one card per started show", tRowsContinueShows],
        ["seasonal rows by month", tRowsSeasonal],
        ["seasonal order holds for the day", tRowsSeasonalDay],
        ["row minimums: Hidden Gems and Short Tonight need two", tRowsSmallMinimum],
        ["Because You Watched needs four, at most three rows", tRowsBecauseYouWatched],
        ["holiday and decade rows need two", tRowsHolidayDecades],
        ["Recently Added keeps watched titles", tRowsRecentlyAdded],
        ["Play Something: movies only, unwatched, weighted", tRowsPlaySomething],
        ["Movies and TV Shows rows", tRowsBrowsePages],
        ["hero carousel", tRowsHero],
        ["More Like This", tRowsSimilar]
    ]
end function

' The 650-movie, 1,200-episode library the big tests share (built once: the
' interpreter is slow).
function tBigLib() as object
    if m.tBig = invalid then
        cat = fxCatalog(650, 12, 100)
        m.tBig = libBuild(cat, fxMeta(cat))
    end if
    return m.tBig
end function

sub tRowsHomeBig(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    ws = {}
    for i = 0 to 9
        ws[lib.movies[i * 13].id] = { p: 0, d: 6000, w: 1, t: 1790000000 + i * 100 }
    end for
    ws[lib.movies[200].id] = { p: 1500, d: 6000, w: 0, t: 1790005000 }
    ws[lib.shows[2].eps[4]] = { p: 0, d: 1500, w: 1, t: 1790006000 }
    clock = fxClock(2026, 7, 4)
    timer = CreateObject("roTimespan")
    rows = rowsHome(fxState(), vis, lib, ws, clock)
    ms = timer.TotalMilliseconds()
    ids = tRowIds(rows)
    print "    home rows over 650 movies: "; ms; " ms: "; ids.Join(", ")
    tEq(t, ids[0], "continue-watching", "Continue Watching first")
    tEq(t, ids[1], "recently-watched", "then Recently Watched")
    tEq(t, ids[2], "play-something", "then Play Something")
    tTrue(t, Left(ids[3], 20) = "because-you-watched-", "then Because You Watched")
    tTrue(t, tContains(ids, "hidden-gems"), "Hidden Gems")
    tTrue(t, tContains(ids, "short-tonight"), "Short Tonight")
    tTrue(t, tContains(ids, "seasonal-summer-blockbusters"), "Summer Blockbusters in July")
    tFalse(t, tContains(ids, "seasonal-october-horror"), "no October Horror in July")
    tTrue(t, tContains(ids, "recently-added"), "Recently Added")
    tTrue(t, tContains(ids, "holiday-movies"), "Holiday Movies")
    tTrue(t, tContains(ids, "decade-2020s"), "decades")
    tEq(t, ids[ids.Count() - 1], "all-movies", "All Movies last")
    byw = 0
    for each r in rows
        tTrue(t, r.cards.Count() <= 8, r.id + " shows at most eight cards")
        if Left(r.id, 20) = "because-you-watched-" then byw = byw + 1
    end for
    tTrue(t, byw <= 3, "at most three Because You Watched rows")
    cw = tFindRow(rows, "continue-watching")
    tEq(t, cw.cards[0].k, "e", "the show's card is an episode card")
    tEq(t, cw.cards[0].id, lib.shows[2].eps[5], "for the up-next episode")
    tEq(t, cw.cards[1].id, lib.movies[200].id, "then the movie")
end sub

sub tRowsHeroCached(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    state = fxState()
    ws = {}
    ws[lib.movies[3].id] = { p: 0, d: 6000, w: 1, t: 1790000000 }
    clock = fxClock(2026, 3, 1)
    rowsHome(state, vis, lib, ws, clock)
    first = heroHome(state, vis, lib, ws, clock)
    tEq(t, state.heroBuilds, 1, "built once")
    timer = CreateObject("roTimespan")
    rowsHome(state, vis, lib, ws, clock)
    again = heroHome(state, vis, lib, ws, clock)
    print "    Home again (rows and hero) over 650 movies: "; timer.TotalMilliseconds(); " ms"
    tEq(t, state.heroBuilds, 1, "a return to Home keeps the hero")
    tEq(t, again[0].id, first[0].id, "the same spotlights")
    id = lib.movies[40].id
    wsRecord(ws, id, 600, 6010, 1790000000)
    rowsHome(state, vis, lib, ws, clock)
    hero = heroHome(state, vis, lib, ws, clock)
    tEq(t, state.heroBuilds, 2, "a film started rebuilds it")
    tEq(t, hero[0].cat, "Continue Watching", "and leads with it")
    tEq(t, hero[0].id, id, "the film started")
    for i = 1 to 5
        wsRecord(ws, id, 600 + i * 10, 6010, 1790000000 + i * 10)
        rowsHome(state, vis, lib, ws, clock)
        heroHome(state, vis, lib, ws, clock)
    end for
    tEq(t, state.heroBuilds, 2, "positions saved while it plays rebuild nothing")
    rowsHome(state, vis, lib, ws, fxClock(2026, 3, 2))
    heroHome(state, vis, lib, ws, fxClock(2026, 3, 2))
    tEq(t, state.heroBuilds, 3, "a new day rebuilds it")
end sub

sub tRowsNoRebuildOnProgress(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    state = fxState()
    ws = {}
    ws[lib.movies[3].id] = { p: 0, d: 6000, w: 1, t: 1790000000 }
    clock = fxClock(2026, 3, 1)
    rowsHome(state, vis, lib, ws, clock)
    tEq(t, state.derivedBuilds, 1, "built once")
    id = lib.movies[40].id
    wsRecord(ws, id, 600, 6010, 1790000000)
    rowsHome(state, vis, lib, ws, clock)
    tEq(t, state.derivedBuilds, 2, "the first record makes the film's length known")
    for i = 1 to 5
        wsRecord(ws, id, 600 + i * 10, 6010, 1790000000 + i * 10)
        rowsHome(state, vis, lib, ws, clock)
    end for
    tEq(t, state.derivedBuilds, 2, "positions saved while it plays rebuild nothing")
    wsRecord(ws, id, 6000, 6010, 1790001000)
    rowsHome(state, vis, lib, ws, clock)
    tEq(t, state.derivedBuilds, 3, "finishing the film rebuilds")
    rowsHome(state, vis, lib, ws, fxClock(2026, 3, 2))
    tEq(t, state.derivedBuilds, 4, "a new day rebuilds")
    ' A length crossing a row's threshold rebuilds; drift inside it does not.
    id2 = lib.movies[41].id
    wsRecord(ws, id2, 300, 5990, 1790002000)
    rowsHome(state, vis, lib, ws, fxClock(2026, 3, 2))
    builds = state.derivedBuilds
    wsRecord(ws, id2, 310, 5995, 1790002010)
    rowsHome(state, vis, lib, ws, fxClock(2026, 3, 2))
    tEq(t, state.derivedBuilds, builds, "a length drifting inside its bucket")
    wsRecord(ws, id2, 320, 6001, 1790002020)
    rowsHome(state, vis, lib, ws, fxClock(2026, 3, 2))
    tEq(t, state.derivedBuilds, builds + 1, "a length crossing 100 minutes")
end sub

sub tRowsIdle(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    clock = fxClock(2026, 3, 1)
    id = lib.movies[5].id
    ws = {}
    ws[id] = { p: 900, d: 6000, w: 0, t: clock.now - 365 * 86400 }
    tEq(t, rowsContinueWatching(vis, lib, ws, clock.now).Count(), 0, "365 days idle: gone")
    tEq(t, wsResumeAt(ws, id), 900, "its resume point stays")
    ws[id].t = clock.now - 365 * 86400 + 1
    tEq(t, rowsContinueWatching(vis, lib, ws, clock.now).Count(), 1, "a second less: still there")
    sh = lib.shows[0]
    ws = {}
    ws[sh.eps[0]] = { p: 0, d: 1500, w: 1, t: clock.now - 400 * 86400 }
    tEq(t, rowsContinueWatching(vis, lib, ws, clock.now).Count(), 0, "an idle show leaves too")
    tEq(t, rowsRecentlyWatched(vis, ws).Count(), 1, "Recently Watched has no idle window")
end sub

sub tRowsContinueShows(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    sh = lib.shows[1]
    ws = {}
    ws[sh.eps[0]] = { p: 0, d: 1500, w: 1, t: 100 }
    ws[sh.eps[1]] = { p: 0, d: 1500, w: 1, t: 200 }
    ws[sh.eps[2]] = { p: 400, d: 1500, w: 0, t: 300 }
    cards = rowsContinueWatching(vis, lib, ws, 1000)
    tEq(t, cards.Count(), 1, "one card for the show")
    tEq(t, cards[0].id, sh.eps[2], "the part-way episode")
    ws.Delete(sh.eps[2])
    cards = rowsContinueWatching(vis, lib, ws, 1000)
    tEq(t, cards[0].id, sh.eps[2], "the next one even before it is started")
end sub

sub tRowsSeasonal(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    expect = { "1": "", "5": "", "6": "seasonal-summer-blockbusters", "7": "seasonal-summer-blockbusters", "8": "seasonal-summer-blockbusters", "9": "", "10": "seasonal-october-horror", "11": "", "12": "" }
    for each month in expect
        rows = rowsSeasonal(vis.movies, {}, fxClock(2026, Val(month), 15))
        got = ""
        if rows.Count() > 0 then got = rows[0].id
        tEq(t, got, expect[month], "month " + month)
    end for
    ' The row needs two titles.
    one = [lib.movies[4]]
    tEq(t, rowsSeasonal(one, {}, fxClock(2026, 10, 1)).Count(), 0, "one horror title is not a row")
end sub

sub tRowsSeasonalDay(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    a = rowsSeasonal(vis.movies, {}, fxClock(2026, 10, 3))[0].ids
    b = rowsSeasonal(vis.movies, {}, fxClock(2026, 10, 3))[0].ids
    c = rowsSeasonal(vis.movies, {}, fxClock(2026, 10, 4))[0].ids
    tEq(t, a.Join(","), b.Join(","), "same day, same order")
    tTrue(t, a.Join(",") <> c.Join(","), "the next day moves it")
end sub

function tSmallLib(n as integer, va as double, vc as integer, rt as integer) as object
    cat = { root: "r/", sig: "s", movies: [], shows: [] }
    meta = {}
    for i = 1 to n
        title = "Quiet Film " + i.toStr()
        cat.movies.Push(fxMovie("q" + i.toStr(), title, 2001, "Drama", false, i))
        meta[metaKey("m", title, 2001)] = { g: ["Drama"], va: va, vc: vc, rt: rt, c: [], kw: [] }
    end for
    cat.movies.Push(fxMovie("seen", "Seen", 2001, "Drama", false, 0))
    return libBuild(cat, meta)
end function

sub tRowsSmallMinimum(t as object)
    ws = { seen: { p: 0, d: 7000, w: 1, t: 5 } }
    lib = tSmallLib(1, 7.5, 50, 100)
    ids = tRowIds(rowsHome(fxState(), libVisible(lib, 3), lib, ws, fxClock(2026, 3, 1)))
    tFalse(t, tContains(ids, "hidden-gems"), "one gem is not a row")
    tFalse(t, tContains(ids, "short-tonight"), "one short film is not a row")
    lib = tSmallLib(2, 7.5, 50, 100)
    ids = tRowIds(rowsHome(fxState(), libVisible(lib, 3), lib, ws, fxClock(2026, 3, 1)))
    tTrue(t, tContains(ids, "hidden-gems"), "7.5 by 50 people, two of them")
    tTrue(t, tContains(ids, "short-tonight"), "100 minutes, two of them")
    lib = tSmallLib(2, 7.4, 50, 101)
    ids = tRowIds(rowsHome(fxState(), libVisible(lib, 3), lib, ws, fxClock(2026, 3, 1)))
    tFalse(t, tContains(ids, "hidden-gems"), "7.4 is not a gem")
    tFalse(t, tContains(ids, "short-tonight"), "101 minutes is not short")
    lib = tSmallLib(2, 7.5, 49, 100)
    ids = tRowIds(rowsHome(fxState(), libVisible(lib, 3), lib, ws, fxClock(2026, 3, 1)))
    tFalse(t, tContains(ids, "hidden-gems"), "49 votes is not enough")
    ids = tRowIds(rowsHome(fxState(), libVisible(lib, 3), lib, {}, fxClock(2026, 3, 1)))
    tFalse(t, tContains(ids, "short-tonight"), "no taste rows before anything is finished")
end sub

function tFamilyLib(similar as integer) as object
    cat = { root: "r/", sig: "f" + similar.toStr(), movies: [], shows: [] }
    meta = {}
    cat.movies.Push(fxMovie("seed", "Rocket Saga", 1990, "Action", false, 10))
    meta[metaKey("m", "Rocket Saga", 1990)] = { g: ["Action"], dr: "Zed", c: ["Lead One"], kw: [], va: 7 }
    for i = 1 to similar
        title = "Rocket Saga " + (i + 1).toStr()
        cat.movies.Push(fxMovie("fam" + i.toStr(), title, 1990 + i, "Action", false, 1))
        meta[metaKey("m", title, 1990 + i)] = { g: ["Action"], dr: "Zed", c: ["Lead One"], kw: [], va: 6 }
    end for
    for i = 1 to 20
        title = "Unrelated Tale " + i.toStr()
        cat.movies.Push(fxMovie("u" + i.toStr(), title, 1950, "Western", false, 1))
    end for
    return libBuild(cat, meta)
end function

sub tRowsBecauseYouWatched(t as object)
    ws = { seed: { p: 0, d: 7000, w: 1, t: 5 } }
    lib = tFamilyLib(3)
    vis = libVisible(lib, 3)
    rows = rowsTaste(vis, ws, tasteBuild(vis, ws))
    tFalse(t, tContains(tRowIds(rows), "because-you-watched-seed"), "three like it is not a row")
    lib = tFamilyLib(4)
    vis = libVisible(lib, 3)
    rows = rowsTaste(vis, ws, tasteBuild(vis, ws))
    row = tFindRow(rows, "because-you-watched-seed")
    tTrue(t, row <> invalid, "four make a row")
    if row <> invalid then
        tEq(t, row.title, "Because You Watched Rocket Saga", "titled by the seed")
        tEq(t, row.ids[0], "fam1", "the nearest sequel first")
    end if
    big = tBigLib()
    vis = libVisible(big, 3)
    ws = {}
    for i = 0 to 7
        ws[big.movies[i * 50 + 49].id] = { p: 0, d: 7000, w: 1, t: 5 }
    end for
    n = 0
    for each r in rowsTaste(vis, ws, tasteBuild(vis, ws))
        if Left(r.id, 20) = "because-you-watched-" then
            n = n + 1
            tTrue(t, r.ids.Count() <= 12, "at most twelve")
            for each id in r.ids
                tFalse(t, wsWatched(ws, id), "unwatched only")
            end for
        end if
    end for
    tEq(t, n, 3, "three seeds of eight finished")
end sub

sub tRowsHolidayDecades(t as object)
    cat = { root: "r/", sig: "h", movies: [], shows: [] }
    cat.movies.Push(fxMovie("x1", "A Christmas Story", 1983, "Comedy", false, 1))
    cat.movies.Push(fxMovie("x2", "Heat", 1995, "Comedy", false, 1))
    lib = libBuild(cat, {})
    vr = rowsLibraryRows(libVisible(lib, 3))
    tEq(t, vr.holiday.Count(), 0, "one holiday film is not a row")
    tEq(t, vr.decades.Count(), 0, "one film per decade is not a row")
    cat.movies.Push(fxMovie("x3", "Elf", 1989, "Comedy", false, 1))
    cat.sig = "h2"
    lib = libBuild(cat, {})
    vr = rowsLibraryRows(libVisible(lib, 3))
    tEq(t, vr.holiday.Join(","), "x1,x3", "the title word (100) before the named film (86)")
    tEq(t, vr.decades.Count(), 1, "two films of the 1980s")
    tEq(t, vr.decades[0].id, "decade-1980s", "decade row id")
    tEq(t, vr.decades[0].ids.Join(","), "x1,x3", "title order")
end sub

sub tRowsRecentlyAdded(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    newest = lib.movies[649]
    ws = {}
    ws[newest.id] = { p: 0, d: 6000, w: 1, t: 100 }
    cards = rowsRecentlyAdded(vis)
    tEq(t, cards[0].id, newest.id, "the newest file first, watched or not")
    shows = 0
    for each c in cards
        if c.k = "s" then shows = shows + 1
    end for
    tEq(t, shows, lib.shows.Count(), "one card per show")
end sub

sub tRowsPlaySomething(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    ws = {}
    ws[lib.movies[0].id] = { p: 0, d: 6000, w: 1, t: 1 }
    ws[lib.movies[1].id] = { p: 900, d: 6000, w: 0, t: 1 }
    a = psCandidates(vis, ws, "one", invalid)
    tEq(t, a.Count(), vis.movies.Count() - 1, "every unwatched movie, part-way ones included")
    tFalse(t, tContains(a, lib.movies[0].id), "never a watched one")
    tTrue(t, tContains(a, lib.movies[1].id), "a part-way one is offered")
    for each id in a
        tEq(t, lib.byId[id].k, "m", "movies only")
    end for
    b = psCandidates(vis, ws, "one", invalid)
    tEq(t, a.Join(","), b.Join(","), "the same salt, the same order")
    c = psCandidates(vis, ws, "two", invalid)
    tTrue(t, a[0] <> c[0] or a[1] <> c[1], "another press, another order")
    ' The weight favours rated, popular titles with artwork: over many presses
    ' a well-rated film with a backdrop comes first more often.
    good = lib.movies[2]
    plain = lib.movies[6]
    tTrue(t, psWeight(good, invalid) > psWeight(plain, invalid), "weights differ: " + Str(psWeight(good, invalid)) + " vs " + Str(psWeight(plain, invalid)))
end sub

sub tRowsBrowsePages(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    rows = rowsMovies(vis)
    ids = tRowIds(rows)
    tEq(t, ids[0], "holiday-movies", "Holiday Movies first")
    tEq(t, ids[ids.Count() - 1], "all-movies", "All Movies last")
    titles = []
    for i = 1 to rows.Count() - 2
        titles.Push(LCase(rows[i].title))
    end for
    sorted = []
    sorted.Append(titles)
    sorted.Sort()
    tEq(t, titles.Join(","), sorted.Join(","), "genre rows alphabetical")
    all = rows[rows.Count() - 1]
    tEq(t, all.cards.Count(), 650, "All Movies holds every movie")
    prev = ""
    inOrder = true
    for each c in all.cards
        k = lib.byId[c.id].bk
        if k < prev then inOrder = false
        prev = k
    end for
    tTrue(t, inOrder, "All Movies in browse order")
    srows = rowsShows(vis)
    tEq(t, srows[srows.Count() - 1].id, "all-shows", "All Shows last")
end sub

sub tRowsHero(t as object)
    lib = tBigLib()
    vis = libVisible(lib, 3)
    ws = {}
    ws[lib.movies[100].id] = { p: 1200, d: 6000, w: 0, t: 1790009000 }
    clock = fxClock(2026, 3, 1)
    timer = CreateObject("roTimespan")
    hero = heroBuild(vis, lib, ws, clock, invalid)
    print "    hero over 650 movies: "; timer.TotalMilliseconds(); " ms"
    tEq(t, hero.Count(), 5, "five spotlights")
    tEq(t, hero[0].cat, "Continue Watching", "the title you were last in")
    tEq(t, hero[0].play, lib.movies[100].id, "plays it")
    seen = {}
    for each h in hero
        tFalse(t, seen.DoesExist(h.key), "no title twice")
        seen[h.key] = true
    end for
    cats = []
    for each h in hero
        cats.Push(h.cat)
    end for
    tTrue(t, tContains(cats, "Featured"), "Featured")
    tTrue(t, tContains(cats, "Holiday Pick"), "Holiday Pick")
end sub

sub tRowsSimilar(t as object)
    lib = tFamilyLib(5)
    vis = libVisible(lib, 3)
    ids = simSimilarIds(rowsSim(vis), "seed", 12)
    tEq(t, ids.Count(), 5, "the five that share anything with it")
    tEq(t, ids[0], "fam1", "the closest sequel")
    tFalse(t, tContains(ids, "seed"), "never itself")
end sub
