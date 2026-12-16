function suite_remote() as object
    return [
        ["which server answered", tRmServerKind],
        ["Tape Machine's catalog: ids from the folders it reports", tRmTapeCatalog],
        ["Marquee's catalog: ids from the titles and years", tRmMarqueeCatalog],
        ["a catalog with part of its library offline is partial", tRmPartial],
        ["an unchanged delta", tRmUnchanged],
        ["times both ways", tRmTimes],
        ["watch state in, newer wins, and out in each dialect", tRmWatch],
        ["the server's maturity makes a title stricter, never looser", tRmKidsGate],
        ["a server profile by name", tRmProfile]
    ]
end function

function tRmTapeJson() as object
    return {
        cursor: "7", full: true, library_available: true, removed: [],
        titles: [
            { id: "m_aaa", kind: "movie", title: "Up", year: 2009, identity: { movie_folder: "Up (2009)" }, category: "Comedy", genres: ["Comedy"], maturity: "family", container: "mp4", modified_at: "2026-12-01T10:00:00Z", artwork: { poster: true, fanart: false, thumb: false }, subtitles: [], story: false },
            { id: "m_bbb", kind: "movie", title: "Old Film", year: invalid, identity: { movie_folder: "Old Film" }, category: "Drama", maturity: "adult", container: "avi", artwork: { poster: false, fanart: false, thumb: false }, subtitles: [{ id: "t0", language: "en" }] },
            { id: "e_s1e2", kind: "episode", title: "Bob's Show", identity: { show_folder: "Bob's Show (2001)", season: 1, episode: 2 }, show: { id: "s_bob", name: "Bob's Show", year: 2001, folder: "Bob's Show (2001)" }, season: 1, episode: 2, episode_title: "Second", maturity: "teen", container: "mkv", artwork: { poster: true, fanart: true, thumb: true }, subtitles: [{ id: "t0" }] },
            { id: "e_s1e1", kind: "episode", title: "Bob's Show", identity: { show_folder: "Bob's Show (2001)", season: 1, episode: 1 }, show: { id: "s_bob", name: "Bob's Show", year: 2001, folder: "Bob's Show (2001)" }, season: 1, episode: 1, episode_title: "", maturity: "teen", container: "mp4", artwork: { poster: true, fanart: true, thumb: false }, subtitles: [] },
            { id: "e_s2e1", kind: "episode", title: "Bob's Show", identity: { show_folder: "Bob's Show (2001)", season: 2, episode: 1 }, show: { id: "s_bob", name: "Bob's Show", year: 2001, folder: "Bob's Show (2001)" }, season: 2, episode: 1, maturity: "adult", container: "mp4", artwork: {}, subtitles: [] },
            { kind: "movie", title: "no id" },
            "junk"
        ]
    }
end function

sub tRmServerKind(t as object)
    tEq(t, rmServerKind({ status: "ok", server: "tape-machine", api_version: 1 }), "tape-machine", "Tape Machine's health")
    tEq(t, rmServerKind({ status: "ok", server: "marquee-server", api: 1 }), "marquee-server", "Marquee's health")
    tEq(t, rmServerKind({ kind: "marquee-server", server: "marquee-server" }), "marquee-server", "Marquee's capabilities")
    tEq(t, rmServerKind({ status: "ok", server: "something-else", api: 1 }), "marquee-server", "another server that speaks the API")
    tEq(t, rmServerKind({ hello: "world" }), "", "not the API")
    tEq(t, rmServerKind(invalid), "", "no answer")
    tEq(t, rmScope("kids"), "kids", "Marquee's kids scope")
    tEq(t, rmScope({ kind: "profile", restricted: true }), "kids", "Tape Machine's restricted profile")
    tEq(t, rmScope({ kind: "admin", restricted: false }), "full", "Tape Machine's owner")
    tEq(t, rmScope("full"), "full", "Marquee's full scope")
end sub

sub tRmTapeCatalog(t as object)
    cat = rmCatalog(tRmTapeJson(), { url: "http://100.64.0.7:8420", name: "Tape", kind: "api" })
    tEq(t, cat.src, "api", "an api catalog")
    tEq(t, cat.root, "http://100.64.0.7:8420", "rooted at the server's address")
    tEq(t, cat.server.udn, "api:http://100.64.0.7:8420", "a server identity of its own")
    tEq(t, cat.cursor, "7", "the cursor kept")
    tFalse(t, cat.partial, "the whole library")
    tEq(t, cat.movies.Count(), 2, "two movies (the broken entries skipped)")
    up = cat.movies[1]
    if cat.movies[0].title = "Up" then up = cat.movies[0]
    tEq(t, up.id, libMovieId("Up (2009)"), "the DLNA scan's id for the folder")
    tEq(t, up.rid, "m_aaa", "the server's id kept")
    tEq(t, up.video, "/api/v1/stream/m_aaa", "the stream path, no credentials")
    tEq(t, up.poster, "mqart:m_aaa:poster", "a picture for ArtTask")
    tEq(t, up.fanart, "", "no fanart")
    tEq(t, up.srt, "", "no subtitles")
    tEq(t, up.genre, "Comedy", "the genre folder")
    tEq(t, up.smat, 1, "family")
    tEq(t, up.mt, 1796119200, "the file date")
    old = cat.movies[0]
    if old.title = "Up" then old = cat.movies[1]
    tEq(t, old.id, libMovieId("Old Film"), "a folder without a year")
    tEq(t, old.year, 0, "no year")
    tEq(t, old.fmt, "hls", "an AVI goes through the server's conversion")
    tEq(t, old.srt, "/api/v1/subtitles/m_bbb", "subtitles to ask for")
    tEq(t, cat.shows.Count(), 1, "one show")
    sh = cat.shows[0]
    tEq(t, sh.id, libShowId("Bob's Show (2001)"), "the DLNA scan's show id")
    tEq(t, sh.title, "Bob's Show", "its title")
    tEq(t, sh.year, 2001, "its year")
    tEq(t, sh.poster, "mqart:s_bob:poster", "the show's own picture")
    tEq(t, sh.smat, 3, "a show is as strict as its strictest episode")
    tEq(t, sh.seasons.Count(), 2, "two seasons")
    tEq(t, sh.seasons[0].eps[0].id, libEpisodeId("Bob's Show (2001)", 1, 1), "episodes in order, DLNA ids")
    tEq(t, sh.seasons[0].eps[0].title, "Episode 1", "an untitled episode")
    tEq(t, sh.seasons[0].eps[1].title, "Second", "a titled one")
    tEq(t, sh.seasons[0].eps[1].fmt, "mkv", "an MKV plays as it is")
    tEq(t, sh.seasons[0].eps[1].thumb, "mqart:e_s1e2:thumb", "its own picture")
    tEq(t, sh.seasons[1].n, 2, "season 2")
    tEq(t, cat.size, 5, "movies and episodes")
end sub

sub tRmMarqueeCatalog(t as object)
    json = {
        cursor: "abc.3", full: true, unavailable_sources: 0,
        titles: [
            { id: "m-1", kind: "movie", title: "Up", year: 2009, genres: ["Animation", "Family"], maturity: "family", maturity_level: 1, available: true, container: "mkv", added_at: "2026-12-01T10:00:00.500Z", artwork: { poster: true, fanart: true, thumb: true } },
            { id: "e-1", kind: "episode", title: "Bob's Show", year: 2001, show_id: "s-1", show_title: "Bob's Show", season: 1, episode: 1, episode_title: "Pilot", maturity_level: 2, container: "mp4", artwork: { thumb: true } },
            { id: "e-2", kind: "episode", title: "Bluey", year: 0, show_id: "s-2", show_title: "Bluey", season: 1, episode: 1, maturity_level: 0, container: "mp4", artwork: {} }
        ],
        shows: [{ id: "s-1", title: "Bob's Show", year: 2001, artwork: { poster: true, fanart: false } }, { id: "s-2", title: "Bluey", year: 0, artwork: { poster: false, fanart: false } }]
    }
    cat = rmCatalog(json, { url: "https://tm.example.com/marquee", name: "Living Room", kind: "api" })
    mv = cat.movies[0]
    tEq(t, mv.id, libMovieId("Up (2009)"), "a movie's folder rebuilt from its title and year")
    tEq(t, mv.genre, "Animation", "its first genre")
    tEq(t, mv.srt, "/api/v1/subtitles/m-1", "Marquee lists subtitles on asking")
    tEq(t, mv.mt, 1796119200, "the time without its fraction")
    tEq(t, cat.shows.Count(), 2, "two shows")
    bob = cat.shows[0]
    bluey = cat.shows[1]
    if bob.title <> "Bob's Show" then
        bob = cat.shows[1]
        bluey = cat.shows[0]
    end if
    tEq(t, bob.id, libShowId("Bob's Show (2001)"), "a show's folder from its title and year")
    tEq(t, bob.seasons[0].eps[0].id, libEpisodeId("Bob's Show (2001)", 1, 1), "an episode's DLNA id")
    tEq(t, bob.poster, "mqart:s-1:poster", "the show's poster")
    tEq(t, bob.fanart, "", "no fanart where the server says so")
    tEq(t, bluey.id, libShowId("Bluey"), "a show folder without a year")
    tEq(t, bluey.smat, 0, "kids")
    tEq(t, cat.root, "https://tm.example.com/marquee", "a tunnel's path kept")
end sub

sub tRmPartial(t as object)
    tTrue(t, rmCatalog({ titles: [], library_available: false }, { url: "u", name: "", kind: "api" }).partial, "Tape Machine's disk is unplugged")
    tTrue(t, rmCatalog({ titles: [], unavailable_sources: 1 }, { url: "u", name: "", kind: "api" }).partial, "a Marquee root is offline")
    tTrue(t, rmCatalog({ titles: [{ id: "m-1", kind: "movie", title: "A", year: 2000, available: false }] }, { url: "u", name: "", kind: "api" }).partial, "a title is unavailable")
    tFalse(t, rmCatalog({ titles: [] }, { url: "u", name: "", kind: "api" }).partial, "nothing missing")
    tEq(t, rmCatalog(invalid, { url: "u", name: "", kind: "api" }).size, 0, "no answer is an empty catalog")
end sub

sub tRmUnchanged(t as object)
    tTrue(t, rmUnchanged({ full: false, titles: [], removed: [] }), "nothing since the cursor")
    tFalse(t, rmUnchanged({ full: false, titles: [{ id: "m-1" }], removed: [] }), "a title changed")
    tFalse(t, rmUnchanged({ full: false, titles: [], removed: ["m-1"] }), "a title left")
    tFalse(t, rmUnchanged({ full: true, titles: [], removed: [] }), "a full answer replaces")
    tFalse(t, rmUnchanged(invalid), "no answer")
end sub

sub tRmTimes(t as object)
    tEq(t, rmIsoSecs("2026-12-15T07:41:08.120Z"), 1797320468, "milliseconds and Z")
    tEq(t, rmIsoSecs("2026-12-15T07:41:08Z"), 1797320468, "seconds and Z")
    tEq(t, rmIsoSecs("2026-12-15T08:41:08+01:00"), 1797320468, "an offset")
    tEq(t, rmIsoSecs("2026-12-15T01:41:08-06:00"), 1797320468, "a negative offset")
    tEq(t, rmIsoSecs(""), 0, "none")
    tEq(t, rmIsoSecs(invalid), 0, "invalid")
    tEq(t, rmIsoSecs(rmIsoText(1797320468)), 1797320468, "there and back")
end sub

sub tRmWatch(t as object)
    byRid = { "m_aaa": "id1", "e_bbb": "id2" }
    json = { entries: [
        { title_id: "m_aaa", position_ms: 754000, duration_ms: 5400000, watched: false, updated_at: "2026-12-15T07:41:08Z" },
        { id: "e_bbb", position_ms: 99000, duration_ms: 1500000, watched: true, updated_at: "2026-12-15T08:00:00.000Z" },
        { id: "unknown", position_ms: 1, updated_at: "2026-12-15T08:00:00Z" },
        { id: "m_aaa", position_ms: 1 }
    ] }
    inn = rmWatchIn(json, byRid)
    tEq(t, inn.Count(), 2, "titles this TV holds, with a time")
    tEq(t, inn.id1.p, 754, "seconds")
    tEq(t, inn.id1.d, 5400, "length")
    tEq(t, inn.id1.w, 0, "not watched")
    tEq(t, inn.id2.w, 1, "watched")
    tEq(t, inn.id2.p, 0, "a watched title starts over")
    ws = { id1: { p: 100, d: 5400, w: 0, t: 1797320468 }, id2: { p: 300, d: 1500, w: 0, t: 1700000000 } }
    changed = rmMergeWatch(ws, inn)
    tEq(t, changed.Count(), 1, "only the newer comes in")
    tEq(t, changed[0], "id2", "the episode")
    tEq(t, ws.id1.p, 100, "a tie keeps the TV's")
    tEq(t, ws.id2.w, 1, "the server's newer watched mark")
    out = rmWatchOut(ws, ["id1", "id2", "nobody"], { id1: "m_aaa", id2: "e_bbb" })
    tEq(t, out.Count(), 2, "two entries")
    tEq(t, out[0].title_id, "m_aaa", "Tape Machine's title_id")
    tEq(t, out[0].id, "m_aaa", "and Marquee's id")
    tEq(t, out[0].position_ms, 100000, "milliseconds")
    tEq(t, out[0].updated_at, "2026-12-15T07:41:08Z", "the time it was played")
    tTrue(t, out[1].watched = true, "watched")
    ' Mark unwatched: a cleared record, newer, goes out and holds off the
    ' server's older watched mark
    wsMarkUnwatched(ws, "id2", 1797400000)
    tFalse(t, wsHasState(ws, "id2"), "untouched to the rows")
    tEq(t, ws.id2.d, 1500, "its length is kept")
    out = rmWatchOut(ws, ["id2"], { id2: "e_bbb" })
    tTrue(t, out[0].watched = false and out[0].position_ms = 0, "goes as cleared")
    changed = rmMergeWatch(ws, inn)
    tEq(t, changed.Count(), 0, "the server's older watched mark stays out")
    tFalse(t, wsWatched(ws, "id2"), "still unwatched")
    ' what goes in a push: titles the server holds, changed since last sent
    lib = { byId: { id1: { rid: "m_aaa" }, id2: { rid: "e_bbb" }, id3: { rid: "" }, id4: { rid: "m_ddd" } } }
    ws.id3 = { p: 400, d: 5400, w: 0, t: 1797400000 }
    ws.id4 = { p: 400, d: 5400, w: 0, t: 1797400000 }
    visible = { id1: true, id2: true, id3: true }
    sent = { id1: ws.id1.t }
    batch = rmPushBatch(ws, lib, visible, sent, 200)
    tEq(t, batch.ids.Count(), 1, "only the unsent one the server holds and the profile sees")
    tEq(t, batch.ids[0], "id2", "the cleared record")
    tEq(t, batch.rids.id2, "e_bbb", "under the server's id")
    tEq(t, sent.id2, 1797400000, "remembered as sent")
    tTrue(t, sent.id4 = invalid, "a title above the profile's level is never sent")
    tEq(t, rmPushBatch(ws, lib, visible, sent, 200).ids.Count(), 0, "nothing again")
end sub

sub tRmKidsGate(t as object)
    tEq(t, libStricter(0, 3), 3, "the server says adult: adult")
    tEq(t, libStricter(3, 0), 3, "the server says kids, the TV's rule says adult: adult")
    tEq(t, libStricter(1, -1), 1, "the server does not say")
    tEq(t, libStricter(1, invalid), 1, "a DLNA title")
    ' through the library: a Kids profile never sees a title the server rates adult
    json = { titles: [
        { id: "m-1", kind: "movie", title: "Cartoon", year: 2010, genres: ["Animation", "Family"], maturity_level: 3, container: "mp4" },
        { id: "m-2", kind: "movie", title: "Cartoon Two", year: 2011, genres: ["Animation", "Family"], maturity_level: 0, container: "mp4" }
    ] }
    cat = rmCatalog(json, { url: "u", name: "", kind: "api" })
    cat.sig = "x"
    lib = libBuild(cat, {})
    vis = libVisible(lib, 0)
    tFalse(t, vis.ids.DoesExist(libMovieId("Cartoon (2010)")), "the server's adult rating keeps it from Kids")
    tTrue(t, vis.ids.DoesExist(libMovieId("Cartoon Two (2011)")), "a kids title shows")
    tEq(t, lib.byRid["m-2"], libMovieId("Cartoon Two (2011)"), "the server's id finds the title")
    tEq(t, lib.src, "api", "the library knows its source")
end sub

sub tRmProfile(t as object)
    json = { profiles: [{ id: "p1", name: "Main" }, { id: "p2", name: "Kids" }] }
    tEq(t, rmProfileFor(json, "main"), "p1", "any case")
    tEq(t, rmProfileFor(json, " Kids "), "p2", "spaces")
    tEq(t, rmProfileFor(json, "Grandma"), "", "none of that name")
    tEq(t, rmProfileFor(invalid, "Main"), "", "no answer")
end sub
