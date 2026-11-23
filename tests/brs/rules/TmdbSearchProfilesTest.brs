function suite_tmdb() as object
    return [
        ["initials compare equal with and without dots", tTmdbInitials],
        ["a look-alike symbol reads as the letter", tTmdbCent],
        ["Hustle (2022): the equal title of the file's year wins", tTmdbHustle],
        ["Star Trek The Original Series and The Office US", tTmdbPrefix],
        ["Us (2019) is not Between Us Girls", tTmdbUs],
        ["only the top result is tried by similarity", tTmdbSimilarity],
        ["movie and show details", tTmdbParse],
        ["the search flow with a fake transport", tTmdbFlow],
        ["a rate limit is retried, then ends the run", tTmdbThrottle],
        ["no network keeps a prefix match from the year search", tTmdbPrefixOnFailure],
        ["the cache: retry waits and kept matches", tTmdbCache]
    ]
end function

function tResults(rows as object, titleKey as string, dateKey as string) as object
    out = []
    for each r in rows
        e = { id: r[0] }
        e[titleKey] = r[1]
        if r.Count() > 2 then e[dateKey] = r[2]
        out.Push(e)
    end for
    return out
end function

sub tTmdbInitials(t as object)
    tEq(t, tmdbNormalize("E.T. the Extra-Terrestrial"), "et the extraterrestrial", "dots")
    tEq(t, tmdbNormalize("E T the Extra-Terrestrial"), "et the extraterrestrial", "spaces")
    tEq(t, tmdbNormalize("ET the Extra-Terrestrial"), "et the extraterrestrial", "joined")
    tEq(t, tmdbNormalize("L.A. Confidential"), tmdbNormalize("L A Confidential"), "L.A.")
    tEq(t, tmdbNormalize("L A Confidential"), "la confidential", "la")
    tEq(t, tmdbNormalize("Vitamin C Daily"), "vitamin c daily", "a single letter stays a word")
    tEq(t, tmdbNormalize("A Quiet Place"), "quiet place", "article")
    tEq(t, tmdbNormalize("P.S. I Love You", false), tmdbNormalize("PS I Love You", false), "unjoined forms")
    ps = tResults([[1, "Unrelated Film", "2008-01-01"], [2, "P.S. I Love You", "2007-12-21"]], "title", "release_date")
    tEq(t, tmdbBestMatch(ps, "PS I Love You", "title", "", 0, true), 2, "PS I Love You")
    tEq(t, tmdbBestMatch(ps, "PS I Love You", "title", "release_date", 2007, true), 2, "with the year")
end sub

sub tTmdbCent(t as object)
    tEq(t, tmdbNormalize("Ri¢hie Ri¢h"), tmdbNormalize("Richie Rich"), "cent sign")
    tEq(t, tmdbBestMatch(tResults([[11011, "Ri¢hie Ri¢h"]], "title", "release_date"), "Richie Rich", "title", "", 0, true), 11011, "matched")
end sub

sub tTmdbHustle(t as object)
    rows = tResults([[449562, "The Hustle", "2019-05-09"], [705861, "Hustle", "2022-06-03"], [958502, "Parisian Hustle", "2023-02-01"]], "title", "release_date")
    tEq(t, tmdbBestMatch(rows, "Hustle", "title", "release_date", 2022, true), 705861, "the 2022 film")
    tEq(t, tmdbBestMatch(rows, "Hustle", "title", "", 0, true), 449562, "without a year the order stands")
    tEq(t, tmdbBestMatch(rows, "Hustle", "title", "release_date", 2001, true), 449562, "a year nobody shares")
end sub

sub tTmdbPrefix(t as object)
    trek = tResults([[253, "Star Trek", "1966-09-08"]], "name", "first_air_date")
    tEq(t, tmdbBestMatch(trek, "Star Trek The Original Series", "name", "first_air_date", 1966, true), 253, "Star Trek 1966")
    office = tResults([[2316, "The Office", "2005-03-24"]], "name", "first_air_date")
    tEq(t, tmdbBestMatch(office, "The Office US", "name", "first_air_date", 2005, true), 2316, "The Office 2005")
    tEq(t, tmdbBestMatch(tResults([[5, "Star Trek"]], "title", "release_date"), "Star Trek The Motion Picture", "title", "", 0, true), invalid, "no year, no prefix match")
    tEq(t, tmdbBestMatch(trek, "Star Trek The Original Series", "name", "first_air_date", 1987, true), invalid, "another year's shorter title")
    tEq(t, tmdbBestMatch(tResults([[6, "Star Trek Voyager"]], "name", "first_air_date"), "Star Trek The Original Series", "name", "", 0, true), invalid, "not a subset")
    both = tResults([[253, "Star Trek", "1966-09-08"], [254, "Star Trek The Original Series", "1970-01-01"]], "name", "first_air_date")
    tEq(t, tmdbBestMatch(both, "Star Trek The Original Series", "name", "first_air_date", 1966, true), 254, "an equal title wins over the prefix")
end sub

sub tTmdbUs(t as object)
    short = tResults([[1, "Us", "2019-03-14"], [2, "Home", "2015-03-26"], [3, "It", "2017-09-06"]], "title", "release_date")
    tEq(t, tmdbBestMatch(short, "Between Us Girls", "title", "release_date", 2019, true), invalid, "Us inside the name")
    tEq(t, tmdbBestMatch(short, "Home Alone Again", "title", "release_date", 2017, true), invalid, "Home of another year")
    tEq(t, tmdbBestMatch(short, "Sleep It Off", "title", "release_date", 2017, true), invalid, "It inside")
    tEq(t, tmdbBestMatch(short, "Us Again", "title", "release_date", 2019, true), 1, "at the start it is the film")
end sub

sub tTmdbSimilarity(t as object)
    tEq(t, tmdbBestMatch(tResults([[1, "Red Green Blue"]], "title", ""), "Red Green Yellow", "title", "", 0, true), invalid, "0.5 is not above the bar")
    tEq(t, tmdbBestMatch(tResults([[2, "Red Green Blue Pink"]], "title", ""), "Red Green Blue Gold", "title", "", 0, true), 2, "0.6 is")
    tEq(t, tmdbBestMatch(tResults([[10, "Unrelated Film"], [11, "Synthetic Odyssey Extended Cut"]], "title", ""), "Synthetic Odyssey", "title", "", 0, true), 11, "every query word")
end sub

function tFixture(name as string) as object
    return ParseJson(ReadAsciiFile("pkg:/tests/fixtures/tmdb/" + name))
end function

sub tTmdbParse(t as object)
    f = tmdbParseMovie(tFixture("movie_with_collection.json"), 9001)
    tEq(t, f.ov, "A synthetic crew crosses a synthetic sea.", "overview")
    tEq(t, f.g.Join(","), "Adventure,Science Fiction", "genres")
    tEq(t, f.rt, 128, "runtime")
    tEq(t, f.va, 7.4, "rating")
    tEq(t, f.vc, 3120, "votes")
    tEq(t, f.co, "Synthetic Odyssey Collection", "collection")
    tFalse(t, tContains(f.c, "Actor 3"), "a cast entry without a character is dropped")
    tFalse(t, tContains(f.c, "Actor 5"), "a cast entry without a person id is dropped")
    tTrue(t, tContains(f.c, "Actor 4"), "the others stay")
    bare = tmdbParseMovie(tFixture("movie_bare.json"), 9010)
    tEq(t, bare.ov, "", "a null overview")
    tEq(t, bare.rt, 0, "a null runtime")
    s = tmdbParseShow(tFixture("tv_show.json"), 9101)
    tEq(t, s.dr, "Creator One", "a show's first creator")
    tEq(t, s.rt, 44, "the first episode run time")
    tEq(t, tmdbMostRestrictive(["TV-PG", "TV-14", "TV-Y"]), "TV-14", "the most restrictive US rating")
    tEq(t, tmdbMostRestrictive(["TV-14", "XYZ"]), "XYZ", "an unknown rating counts as NR")
end sub

' A transport that answers from a list of { match, code, body, retryAfter }
' and records every URL.
function tFakeTransport(answers as object) as object
    return {
        answers: answers, urls: [], clock: 0, slept: 0,
        get: function(url as string) as object
            m.urls.Push(url)
            for each a in m.answers
                if url.Instr(a.match) >= 0 and (a.times = invalid or a.times > 0) then
                    if a.times <> invalid then a.times = a.times - 1
                    return { code: a.code, body: a.body, retryAfter: a.retryAfter }
                end if
            end for
            return { code: 0, body: "", retryAfter: invalid }
        end function,
        sleep: sub(ms as dynamic)
            m.slept = m.slept + ms
            m.clock = m.clock + ms
        end sub,
        nowMs: function() as dynamic
            return m.clock
        end function
    }
end function

sub tTmdbFlow(t as object)
    tr = tFakeTransport([
        { match: "/search/movie", code: 200, body: ReadAsciiFile("pkg:/tests/fixtures/tmdb/search_movie.json") },
        { match: "/movie/9001", code: 200, body: ReadAsciiFile("pkg:/tests/fixtures/tmdb/movie_with_collection.json") }
    ])
    client = tmdbClient(tr, "FAKE-KEY-123")
    r = tmdbFetch(client, "m", "Synthetic Odyssey", 2019)
    tEq(t, r.status, "ok", "found")
    tEq(t, r.facts.id, 9001, "the equal title")
    tEq(t, tr.urls.Count(), 2, "a search and the details")
    tTrue(t, tr.urls[0].Instr("query=Synthetic%20Odyssey") >= 0, "query escaped")
    tTrue(t, tr.urls[0].Instr("year=2019") >= 0, "the year narrows the search")
    tTrue(t, tr.urls[0].Instr("api_key=FAKE-KEY-123") >= 0, "the key rides in the request only")
    tTrue(t, tr.slept >= 250, "requests are paced")
    nf = tFakeTransport([{ match: "/search/movie", code: 200, body: "{" + Chr(34) + "results" + Chr(34) + ":[]}" }])
    r = tmdbFetch(tmdbClient(nf, "k"), "m", "Nothing Like It", 2001)
    tEq(t, r.status, "notfound", "nothing found")
    tEq(t, nf.urls.Count(), 2, "asked again without the year")
    tEq(t, nf.urls[1].Instr("year="), -1, "the second search has no year")
end sub

sub tTmdbThrottle(t as object)
    tr = tFakeTransport([
        { match: "/search/movie", code: 429, body: "", retryAfter: 3, times: 1 },
        { match: "/search/movie", code: 200, body: ReadAsciiFile("pkg:/tests/fixtures/tmdb/search_movie.json") },
        { match: "/movie/9001", code: 200, body: ReadAsciiFile("pkg:/tests/fixtures/tmdb/movie_with_collection.json") }
    ])
    r = tmdbFetch(tmdbClient(tr, "k"), "m", "Synthetic Odyssey", 2019)
    tEq(t, r.status, "ok", "retried after the 429")
    tTrue(t, tr.slept >= 3000, "waited as Retry-After said")
    always = tFakeTransport([{ match: "/search/movie", code: 429, body: "", retryAfter: 120 }])
    r = tmdbFetch(tmdbClient(always, "k"), "m", "Synthetic Odyssey", 2019)
    tEq(t, r.status, "throttled", "gave up after two retries")
    tEq(t, always.urls.Count(), 3, "three tries")
    tTrue(t, always.slept <= 61000, "a long Retry-After waits at most 30 s a time")
    tTrue(t, tmdbEndsRun("throttled"), "a rate limit ends the run")
    tTrue(t, tmdbEndsRun("unavailable"), "no network ends the run")
    tTrue(t, tmdbEndsRun("rejected"), "a refused key ends the run")
    tFalse(t, tmdbEndsRun("notfound"), "an unmatched title does not")
end sub

sub tTmdbPrefixOnFailure(t as object)
    trek = "{" + Chr(34) + "results" + Chr(34) + ":[{" + Chr(34) + "id" + Chr(34) + ":253," + Chr(34) + "name" + Chr(34) + ":" + Chr(34) + "Star Trek" + Chr(34) + "," + Chr(34) + "first_air_date" + Chr(34) + ":" + Chr(34) + "1966-09-08" + Chr(34) + "}]}"
    tr = tFakeTransport([
        { match: "first_air_date_year=1966", code: 200, body: trek },
        { match: "/search/tv", code: 503, body: "" }
    ])
    r = tmdbSearch(tmdbClient(tr, "k"), "s", "Star Trek The Original Series", 1966, true, invalid)
    tEq(t, r.status, "ok", "kept")
    tEq(t, r.id, 253, "Star Trek")
end sub

sub tTmdbCache(t as object)
    cache = { e: {} }
    now = 1800000000
    tTrue(t, tmdbDue(invalid, now), "never asked")
    tmdbStore(cache, "k1", { status: "unavailable" }, now)
    tFalse(t, tmdbDue(cache.e.k1, now + 86399), "a failure waits a day")
    tTrue(t, tmdbDue(cache.e.k1, now + 86400), "and is asked again after it")
    tmdbStore(cache, "k2", { status: "notfound" }, now)
    tFalse(t, tmdbDue(cache.e.k2, now + 7 * 86400 - 1), "unmatched waits a week")
    tTrue(t, tmdbDue(cache.e.k2, now + 7 * 86400), "then asks again")
    tmdbStore(cache, "k3", { status: "ok", facts: { id: 5 } }, now)
    tFalse(t, tmdbDue(cache.e.k3, now + 365 * 86400), "a match is kept")
    cache.e.k3.v = 1
    tTrue(t, tmdbDue(cache.e.k3, now), "an older matcher's match is checked again")
    tmdbStore(cache, "k3", { status: "unavailable" }, now)
    tEq(t, cache.e.k3.f.id, 5, "a failed recheck keeps the match")
    tFalse(t, tmdbDue(cache.e.k3, now + 100), "and waits a day")
    tmdbStore(cache, "k3", { status: "notfound" }, now + 90000)
    tEq(t, cache.e.k3.f.id, 5, "nothing better keeps the match")
    tFalse(t, tmdbDue(cache.e.k3, now + 999999), "settled")
    facts = tmdbFacts(cache)
    tEq(t, facts.Count(), 1, "only matches feed the library")
end sub

function suite_search() as object
    return [
        ["titles, shows and episodes in desktop tie order", tSearchKinds],
        ["one character matches title prefixes only", tSearchOneChar],
        ["the fuzzy pass runs only when nothing matched", tSearchFuzzy]
    ]
end function

sub tSearchKinds(t as object)
    cat = { root: "r/", sig: "q", movies: [], shows: [] }
    add = sub(cat as object, id as string, title as string, year as integer)
        cat.movies.Push(fxMovie(id, title, year, "Action", false, 1))
    end sub
    add(cat, "a", "Alien", 1979)
    add(cat, "b", "Aliens", 1986)
    add(cat, "c", "Alien Nation", 1988)
    add(cat, "d", "Romulus Alien", 2024)
    cat.shows.Push(fxShow("s", "Alien Worlds", 2020, false, [{ n: 1, eps: [fxEpisode("e", 1, 1, "The Alien Shore", 0)] }]))
    lib = libBuild(cat, {})
    res = searchLibrary(libVisible(lib, 3), lib, "alien")
    tEq(t, res.movies.Join(","), "a,c,b,d", "the exact title, the alien family, the aliens family, then a word")
    tEq(t, res.shows.Join(","), "s", "shows")
    tEq(t, res.episodes.Join(","), "e", "episodes")
end sub

sub tSearchOneChar(t as object)
    cat = { root: "r/", sig: "q", movies: [], shows: [] }
    cat.movies.Push(fxMovie("a", "Zebra", 1, "Action", false, 1))
    cat.movies.Push(fxMovie("b", "Raze", 1, "Action", false, 1))
    lib = libBuild(cat, {})
    res = searchLibrary(libVisible(lib, 3), lib, "z")
    tEq(t, res.movies.Join(","), "a", "z finds Zebra, not Raze")
end sub

sub tSearchFuzzy(t as object)
    cat = { root: "r/", sig: "q", movies: [], shows: [] }
    cat.movies.Push(fxMovie("a", "Gladiator", 2000, "Action", false, 1))
    lib = libBuild(cat, {})
    res = searchLibrary(libVisible(lib, 3), lib, "gladiater")
    tEq(t, res.movies.Join(","), "a", "one letter off")
end sub

function suite_profiles() as object
    return [
        ["defaults and the move of the old single-viewer state", tProfilesMigrate],
        ["Kids mode carries over as the Kids profile", tProfilesKidsMode],
        ["USB-era state: re-keyed, then moved into the first adult profile", tProfilesAfterRekey],
        ["each profile keeps its own progress", tProfilesSeparate],
        ["add and delete", tProfilesAddDelete]
    ]
end function

sub tProfilesMigrate(t as object)
    ps = tFakeStore()
    ws = tFakeStore()
    legacy = tFakeStore()
    flags = tFakeStore()
    legacy.data["aa11bb22"] = "1500|6000|0|1790000000"
    legacy.data["cc33dd44"] = "0|5000|1|1790000100"
    st = profOpen(ps, ws, legacy, flags, invalid)
    tEq(t, st.list.Count(), 2, "Main and Kids")
    tEq(t, st.list[0].name, "Main", "Main first")
    tEq(t, st.active, "a", "the history's owner is active")
    back = profLoadWatch(ws, "a", invalid)
    tEq(t, back["aa11bb22"].p, 1500, "resume point moved")
    tEq(t, back["cc33dd44"].w, 1, "watched mark moved")
    tEq(t, legacy.data.Count(), 0, "the old keys are gone")
    st2 = profOpen(ps, ws, legacy, flags, invalid)
    tEq(t, st2.list.Count(), 2, "a second launch reads the same profiles")
    tEq(t, profLoadWatch(ws, "b", invalid).Count(), 0, "Kids starts with no history")
end sub

sub tProfilesAfterRekey(t as object)
    ps = tFakeStore()
    ws = tFakeStore()
    legacy = tFakeStore()
    flags = tFakeStore()
    ' The registry a TV running the USB build leaves: path ids, Kids mode on.
    legacy.data["0ld0m0v1"] = "1500|6000|0|1790000000"
    legacy.data["0ld0ep01"] = "0|1400|1|1790000100"
    legacy.data["0ld0ep02"] = "300|1400|0|1790000200"
    legacy.data["n0tmatch"] = "700|5000|0|1790000300"
    flags.data.kidsmode = "1"
    ' CatalogTask re-keys before it publishes; the scene opens the profiles
    ' when the catalog arrives.
    moved = legacyRekey(legacy, { "0ld0m0v1": "newmovie", "0ld0ep01": "newep001", "0ld0ep02": "newep002" })
    tEq(t, moved, 3, "three records re-keyed")
    st = profOpen(ps, ws, legacy, flags, invalid)
    tEq(t, profFind(st.list, st.active).mat, 0, "Kids mode carries over: the Kids profile is active")
    back = profLoadWatch(ws, profFirstAdult(st.list).id, invalid)
    tEq(t, profFirstAdult(st.list).id, "a", "the first adult profile")
    tEq(t, back["newmovie"].p, 1500, "the movie's resume point under its new id")
    tEq(t, back["newep001"].w, 1, "the watched episode under its new id")
    tEq(t, back["newep002"].p, 300, "the episode in progress under its new id")
    tEq(t, back["n0tmatch"].p, 700, "a title the server no longer has keeps its record")
    tFalse(t, back.DoesExist("0ld0m0v1"), "no old id left")
    tEq(t, profLoadWatch(ws, "b", invalid).Count(), 0, "Kids starts with no history")
    tEq(t, legacy.data.Count(), 0, "the old section is empty")
    ' A newer record under the new id wins over an older one under the old id.
    legacy2 = tFakeStore()
    legacy2.data["old"] = "100|6000|0|5"
    legacy2.data["new"] = "200|6000|0|9"
    legacyRekey(legacy2, { "old": "new" })
    tEq(t, legacy2.data["new"], "200|6000|0|9", "the newer record kept")
    tFalse(t, legacy2.data.DoesExist("old"), "the old key removed")
end sub

sub tProfilesKidsMode(t as object)
    ps = tFakeStore()
    flags = tFakeStore()
    flags.data.kidsmode = "1"
    st = profOpen(ps, tFakeStore(), tFakeStore(), flags, invalid)
    tEq(t, profFind(st.list, st.active).mat, 0, "Kids active")
    tFalse(t, flags.data.DoesExist("kidsmode"), "the old flag is gone")
end sub

sub tProfilesSeparate(t as object)
    ps = tFakeStore()
    ws = tFakeStore()
    st = profOpen(ps, ws, tFakeStore(), tFakeStore(), invalid)
    a = { x: { p: 400, d: 6000, w: 0, t: 1 } }
    profSaveWatch(ws, st, "a", a, invalid, true)
    profSaveWatch(ws, st, "b", {}, invalid, true)
    tEq(t, profLoadWatch(ws, "a", invalid).x.p, 400, "Main's point")
    tEq(t, profLoadWatch(ws, "b", invalid).Count(), 0, "Kids has none")
end sub

sub tProfilesAddDelete(t as object)
    ps = tFakeStore()
    ws = tFakeStore()
    st = profOpen(ps, ws, tFakeStore(), tFakeStore(), invalid)
    p = profAdd(ps, st, "Guest", 3)
    tEq(t, p.id, "c", "the next free id")
    profSaveWatch(ws, st, "c", { y: { p: 0, d: 0, w: 1, t: 0 } }, invalid, true)
    tTrue(t, profDelete(ps, ws, st, "c"), "deleted")
    tFalse(t, ws.data.DoesExist("c"), "its progress went with it")
    profAdd(ps, st, "C", 3)
    profAdd(ps, st, "D", 3)
    profAdd(ps, st, "E", 3)
    tEq(t, profAdd(ps, st, "F", 3), invalid, "five at most")
end sub
