function suite_policy() as object
    return [
        ["the US certification decides", tPolicyCert],
        ["NR and Unrated are adult unless the genres say family", tPolicyUnrated],
        ["empty or foreign certification falls back to the genres", tPolicyFallback],
        ["Educational stays out of Kids", tPolicyEducational],
        ["display genres", tPolicyGenres],
        ["no adult title reaches a Kids profile on any path", tPolicyKidsPaths]
    ]
end function

sub tPolicyCert(t as object)
    tEq(t, plMaturity("G", [], "Drama"), 0, "G is Kids without a genre")
    tEq(t, plMaturity("R", ["Family", "Animation"], "Family"), 3, "R is Adult whatever the folder")
    tEq(t, plMaturity("TV-MA", ["Kids"], invalid), 3, "TV-MA")
    tEq(t, plMaturity("PG", ["Family", "Animation"], invalid), 0, "PG with a kids signal")
    tEq(t, plMaturity("PG", ["Comedy"], invalid), 2, "PG alone is Teen")
    tEq(t, plMaturity("PG-13", ["Family"], invalid), 2, "PG-13")
    tEq(t, plMaturity("Rated G", [], invalid), 0, "'Rated ' prefix")
    tTrue(t, plAllows(0, 1), "Kids sees Family")
    tFalse(t, plAllows(0, 2), "Kids does not see Teen")
    tTrue(t, plAllows(3, 3), "Adult sees all")
end sub

sub tPolicyUnrated(t as object)
    tEq(t, plMaturity("NR", ["Drama"], invalid), 3, "NR drama")
    tEq(t, plMaturity("NR", ["Family"], invalid), 1, "NR family")
    tEq(t, plMaturity("Unrated", ["Horror"], invalid), 3, "Unrated horror")
    tEq(t, plMaturity("Unrated", ["Kids"], invalid), 0, "Unrated kids")
end sub

sub tPolicyFallback(t as object)
    tEq(t, plMaturity("", ["Family"], "Family"), 1, "Family folder")
    tEq(t, plMaturity("", [], invalid), 3, "nothing known is Adult")
    tEq(t, plMaturity("", ["Comedy"], invalid), 2, "a plain genre is Teen")
    tEq(t, plMaturity("12A", ["Family"], invalid), 1, "a foreign rating reads the genres")
    tEq(t, plMaturity("12A", ["Drama"], invalid), 3, "a foreign rating with no family genre is Adult")
end sub

sub tPolicyEducational(t as object)
    tEq(t, plMaturity("G", ["Documentary"], "Educational"), 2, "a G documentary in Educational")
    tFalse(t, plAllows(0, plMaturity("", ["Family"], "Educational")), "never Kids")
end sub

sub tPolicyGenres(t as object)
    tEq(t, plFolderGenre("sci-fi"), "Sci-Fi", "hyphen starts a word")
    tEq(t, plFolderGenre("Educational"), "", "not a known genre")
    local = plLocalGenres("movie", "Toy Story 3", "Family")
    tEq(t, local.Join(","), "Family,Animation", "folder then title")
    tEq(t, plDisplayGenres(local, { g: ["Comedy"] }).Join(","), "Comedy", "TMDB wins")
    tEq(t, plDisplayGenres(local, { g: ["Family"] }).Join(","), "Family,Animation", "generic TMDB labels lead the local ones")
    tEq(t, plLocalGenres("show", "Bluey Minisodes", invalid).Join(","), "Kids,Animation,Family", "the old Kids allowlist survives")
end sub

sub tPolicyKidsPaths(t as object)
    lib = tBigLib()
    kids = libVisible(lib, 0)
    adultIds = {}
    for each mv in lib.movies
        if not plAllows(0, mv.mat) then adultIds[mv.id] = true
    end for
    for each sh in lib.shows
        if not plAllows(0, sh.mat) then
            adultIds[sh.id] = true
            for each id in sh.eps
                adultIds[id] = true
            end for
        end if
    end for
    tTrue(t, kids.movies.Count() > 0, "Kids sees some movies")
    tTrue(t, kids.movies.Count() < lib.movies.Count(), "and not all of them")
    tTrue(t, kids.shows.Count() = 1, "Kids sees Bluey only")
    ' Watch state that names adult titles (as if left by the shared history).
    ws = {}
    for each mv in lib.movies
        ws[mv.id] = { p: 1000, d: 6000, w: 0, t: 1790000000 }
    end for
    for each sh in lib.shows
        ws[sh.eps[3]] = { p: 300, d: 1300, w: 0, t: 1790000500 }
        ws[sh.eps[0]] = { p: 0, d: 1300, w: 1, t: 1790000400 }
    end for
    clock = fxClock(2026, 10, 15)
    rows = rowsHome(fxState(), kids, lib, ws, clock)
    leaks = 0
    for each r in rows
        for each c in r.cards
            if adultIds.DoesExist(c.id) then leaks = leaks + 1
        end for
    end for
    tEq(t, leaks, 0, "no adult card in any Home row")
    for each h in heroBuild(kids, lib, ws, clock, tasteBuild(kids, lib, ws))
        tFalse(t, adultIds.DoesExist(h.id) or adultIds.DoesExist(h.play), "hero spotlight " + h.title)
    end for
    for each id in psCandidates(kids, ws, "press", invalid)
        tFalse(t, adultIds.DoesExist(id), "Play Something " + id)
    end for
    res = searchLibrary(kids, lib, "number")
    for each list in [res.movies, res.shows, res.episodes]
        for each id in list
            tFalse(t, adultIds.DoesExist(id), "search " + id)
        end for
    end for
    for each r in rowsMovies(kids)
        for each c in r.cards
            tFalse(t, adultIds.DoesExist(c.id), "Movies row " + r.title)
        end for
    end for
    for each r in rowsShows(kids)
        for each c in r.cards
            tFalse(t, adultIds.DoesExist(c.id), "TV row " + r.title)
        end for
    end for
    for each id in adultIds
        tFalse(t, kids.ids.DoesExist(id), "direct lookup " + id)
    end for
end sub

function suite_library() as object
    return [
        ["up next: the last episode with state decides", tLibUpNext],
        ["continue: a part-way episode wins", tLibContinue],
        ["next episode in aired order, across seasons, copies skipped", tLibNextEpisode],
        ["online art fills only what the folder lacks", tLibArt]
    ]
end function

function tShowLib(withCopy as boolean) as object
    eps1 = [
        { id: "e1", file: "Season 1/x S01E01.mp4", s: 1, e: 1, title: "One", srt: "", ord: 1001, th: 0 },
        { id: "e2", file: "Season 1/x S01E02.mp4", s: 1, e: 2, title: "Two", srt: "", ord: 1002, th: 0 }
    ]
    if withCopy then eps1.Push({ id: "e2b", file: "Season 1/x S01E02 copy.mp4", s: 1, e: 2, title: "Two", srt: "", ord: 1002, th: 0 })
    eps2 = [{ id: "e3", file: "Season 2/x S02E01.mp4", s: 2, e: 1, title: "Three", srt: "", ord: 2001, th: 0 }]
    cat = { root: "r/", sig: "x", movies: [], shows: [{ id: "sh", dir: "TV/X", title: "X", year: 2000, fanart: false, seasons: [{ n: 1, eps: eps1 }, { n: 2, eps: eps2 }] }] }
    return libBuild(cat, {})
end function

sub tLibUpNext(t as object)
    lib = tShowLib(true)
    sh = lib.shows[0]
    tEq(t, showUpNextIndex(lib, sh, {}), 0, "untouched: the first")
    ws = { e1: { p: 0, d: 1300, w: 1, t: 10 } }
    tEq(t, sh.eps[showUpNextIndex(lib, sh, ws)], "e2", "after the first")
    ws.e2 = { p: 0, d: 1300, w: 1, t: 20 }
    tEq(t, sh.eps[showUpNextIndex(lib, sh, ws)], "e3", "the copy of a watched episode is skipped")
    ws.e3 = { p: 0, d: 1300, w: 1, t: 30 }
    tEq(t, showUpNextIndex(lib, sh, ws), -1, "watched through")
    tEq(t, showContinueIndex(lib, sh, ws), -1, "no Continue Watching card")
end sub

sub tLibContinue(t as object)
    lib = tShowLib(false)
    sh = lib.shows[0]
    tEq(t, showContinueIndex(lib, sh, {}), -1, "nobody started it")
    ws = { e1: { p: 500, d: 1300, w: 0, t: 50 }, e2: { p: 0, d: 1300, w: 1, t: 60 } }
    tEq(t, sh.eps[showContinueIndex(lib, sh, ws)], "e1", "part-way wins over the one after the last watched")
    ws.e3 = { p: 200, d: 1300, w: 0, t: 40 }
    tEq(t, sh.eps[showContinueIndex(lib, sh, ws)], "e1", "the most recently played part-way episode")
end sub

sub tLibNextEpisode(t as object)
    lib = tShowLib(true)
    sh = lib.shows[0]
    tEq(t, sh.eps[showNextIndexAfter(lib, sh, 0)], "e2", "next")
    tEq(t, sh.eps[showNextIndexAfter(lib, sh, 1)], "e3", "the copy is skipped, into season 2")
    tEq(t, showNextIndexAfter(lib, sh, 3), -1, "the last has none")
end sub

sub tLibArt(t as object)
    cat = fxCatalog(4, 0, 0)
    meta = fxMeta(cat)
    lib = libBuild(cat, meta)
    m3 = lib.byId["m00003"]
    tEq(t, m3.backdrop, "ext1:/Tape/" + cat.movies[2].dir + "/fanart.jpg", "local fanart wins")
    m1 = lib.byId["m00001"]
    tEq(t, m1.backdrop, "https://image.tmdb.org/t/p/w1280/b1.jpg", "online backdrop without local fanart")
    tEq(t, m1.poster, "ext1:/Tape/" + cat.movies[0].dir + "/poster.jpg", "local poster always")
end sub
