' Marquee's media API (/api/v1) as the channel reads it: a server's catalog
' turned into the channel's own catalog (catalog v5, as components/Library.brs
' builds it from a DLNA server), and watch state both ways. Plain rules over
' parsed JSON; components/Api.brs does the network.
'
' Two servers speak /api/v1 and differ in places; both are read:
'   marquee-server   health { server, api }, capabilities { kind, scope },
'                    titles with show_id/show_title and a shows list,
'                    added_at, unavailable_sources, watch entries keyed "id"
'                    (an entry without one is skipped).
'   tape-machine     health { server, api_version }, capabilities { server,
'                    scope: { restricted } }, titles with identity (the
'                    library folders) and show { id, name, year, folder },
'                    modified_at, library_available, watch entries keyed
'                    "title_id" (a batch with an entry without one is
'                    refused whole).
' Which of the two answers is not known for sure everywhere (the settings say
' only "api"), so a watch entry the TV sends carries both keys; each server
' reads its own and ignores the other.
'
' Ids: every title gets the channel's own path-free id (Identity.brs) from
' its folder names, so a title has one id whether it came from the home DLNA
' server or over Tailscale, and its watch progress follows it. The server's
' own id is kept as `rid` for its URLs and its watch state.
'
' A catalog entry from /api/v1 is a DLNA entry plus rid, the server's
' maturity (smat), certification (cert) and genres (gen): video is the
' title's stream path, poster/fanart/thumb are "mqart:<rid>:<kind>" (fetched
' with the device token by ArtTask, never by a Poster node), srt the title's
' subtitle list path ("" when the server says it has none), fmt "mkv",
' "mp4" or "hls" (a container the TV does not open: the server converts it).

function rmIsArr(v as dynamic) as boolean
    return type(v) = "roArray"
end function

function rmIsAA(v as dynamic) as boolean
    return type(v) = "roAssociativeArray"
end function

function rmStr(v as dynamic) as string
    if type(v) = "String" or type(v) = "roString" then return v
    return ""
end function

function rmInt(v as dynamic) as integer
    tp = type(v)
    if tp = "Integer" or tp = "roInt" or tp = "roInteger" or tp = "LongInteger" or tp = "roLongInteger" or tp = "Float" or tp = "roFloat" or tp = "Double" or tp = "roDouble" then return Int(v)
    return 0
end function

' Which server answered a health or capabilities request: "marquee-server",
' "tape-machine", or "" (not /api/v1).
function rmServerKind(json as dynamic) as string
    if not rmIsAA(json) then return ""
    kind = rmStr(json.kind)
    if kind = "" then kind = rmStr(json.server)
    if kind = "marquee-server" or kind = "tape-machine" then return kind
    ' another implementation of the contract: it says which API it speaks
    if rmInt(json.api) = 1 or rmInt(json.api_version) = 1 then return "marquee-server"
    return ""
end function

function rmServerTitle(kind as string) as string
    if kind = "tape-machine" then return "Tape Machine"
    if kind = "marquee-server" then return "Marquee server"
    return "Media server"
end function

' The device's reach: "kids" when the server limits it to Kids titles.
function rmScope(scope as dynamic) as string
    if rmStr(scope) = "kids" then return "kids"
    if rmIsAA(scope) and scope.restricted = true then return "kids"
    return "full"
end function

' ISO 8601 / RFC 3339 -> epoch seconds; 0 when absent or unreadable.
function rmIsoSecs(text as dynamic) as integer
    s = rmStr(text)
    if Len(s) < 19 then return 0
    dt = CreateObject("roDateTime")
    ' fractions and zones the device's parser may not take: whole seconds, UTC
    base = Left(s, 19)
    dt.FromISO8601String(base + "Z")
    secs = dt.AsSeconds()
    rest = Mid(s, 20)
    rx = CreateObject("roRegex", "([+-])(\d\d):?(\d\d)$", "")
    match = rx.Match(rest)
    if match.Count() = 4 then
        off = match[2].ToInt() * 3600 + match[3].ToInt() * 60
        if match[1] = "+" then off = -off
        secs = secs + off
    end if
    if secs < 0 then return 0
    return secs
end function

function rmIsoText(secs as integer) as string
    dt = CreateObject("roDateTime")
    dt.FromSeconds(secs)
    return dt.ToISOString()
end function

' A title's maturity as the server judges it: 0 kids .. 3 adult, -1 unknown.
function rmMaturity(t as object) as integer
    if t.maturity_level <> invalid then
        lvl = rmInt(t.maturity_level)
        if lvl >= 0 and lvl <= 3 then return lvl
    end if
    m = rmStr(t.maturity)
    if m = "kids" then return 0
    if m = "family" then return 1
    if m = "teen" then return 2
    if m = "adult" then return 3
    return -1
end function

' How the TV opens a container: as it is ("mkv", "mp4"), or through the
' server's conversion ("hls").
function rmFormat(container as dynamic) as string
    c = LCase(rmStr(container))
    if c = "mkv" then return "mkv"
    if c = "mp4" or c = "m4v" or c = "mov" or c = "" then return "mp4"
    return "hls"
end function

function rmArt(t as object, rid as string, kind as string) as string
    art = t.artwork
    if rmIsAA(art) and art[kind] = true then return "mqart:" + rid + ":" + kind
    return ""
end function

' The subtitle list path, "" when the server says there is none.
function rmSubs(t as object, rid as string) as string
    if rmIsArr(t.subtitles) and t.subtitles.Count() = 0 then return ""
    return "/api/v1/subtitles/" + rid
end function

' A /api/v1 catalog response -> the channel's catalog (without sig, which
' CatalogTask adds as for a DLNA scan). srv: { url, name }.
' partial: the server says part of its library is offline right now.
function rmCatalog(json as dynamic, srv as object) as object
    movies = []
    seenMovies = {}
    showsById = {}
    showOrder = []
    showInfo = {}
    episodes = 0
    if rmIsAA(json) and rmIsArr(json.shows) then
        for each sh in json.shows
            if rmIsAA(sh) then showInfo[rmStr(sh.id)] = sh
        end for
    end if
    partial = false
    titles = []
    if rmIsAA(json) and rmIsArr(json.titles) then titles = json.titles
    if rmIsAA(json) then
        if json.library_available = false then partial = true
        if rmInt(json.unavailable_sources) > 0 then partial = true
    end if
    for each t in titles
        if rmIsAA(t) and rmStr(t.id) <> "" then
            if t.available = false then partial = true
            rid = rmStr(t.id)
            ident = t.identity
            if not rmIsAA(ident) then ident = {}
            if rmStr(t.kind) = "movie" then
                folder = rmStr(ident.movie_folder)
                if folder = "" then folder = libFolderName(rmStr(t.title), rmInt(t.year))
                ty = parseTitleYear(folder)
                if ty.year = 0 and rmInt(t.year) > 0 then ty = { title: rmStr(t.title), year: rmInt(t.year) }
                id = libMovieId(folder)
                if not seenMovies.DoesExist(id) then
                    seenMovies[id] = true
                    genre = rmStr(t.category)
                    if genre = "" and rmIsArr(t.genres) and t.genres.Count() > 0 then genre = rmStr(t.genres[0])
                    movies.Push({
                        id: id, rid: rid, title: ty.title, year: ty.year, genre: genre,
                        video: "/api/v1/stream/" + rid, fmt: rmFormat(t.container),
                        poster: rmArt(t, rid, "poster"), fanart: rmArt(t, rid, "fanart"),
                        srt: rmSubs(t, rid), mt: rmIsoSecs(rmModified(t)),
                        smat: rmMaturity(t), cert: rmStr(t.certification), gen: rmGenres(t.genres)
                    })
                end if
            else if rmStr(t.kind) = "episode" then
                show = t.show
                if not rmIsAA(show) then show = {}
                showRid = rmStr(show.id)
                if showRid = "" then showRid = rmStr(t.show_id)
                info = showInfo[showRid]
                folder = rmStr(show.folder)
                if folder = "" then folder = rmStr(ident.show_folder)
                if folder = "" then
                    name = rmStr(t.show_title)
                    if name = "" then name = rmStr(show.name)
                    year = rmInt(t.year)
                    if info <> invalid and rmInt(info.year) > 0 then year = rmInt(info.year)
                    if rmInt(show.year) > 0 then year = rmInt(show.year)
                    folder = libFolderName(name, year)
                end if
                s = rmInt(t.season)
                if t.season = invalid then s = rmInt(ident.season)
                e = rmInt(t.episode)
                if t.episode = invalid then e = rmInt(ident.episode)
                sid = libShowId(folder)
                rec = showsById[sid]
                if rec = invalid then
                    ty = parseTitleYear(folder)
                    poster = "mqart:" + showRid + ":poster"
                    fanart = "mqart:" + showRid + ":fanart"
                    if info <> invalid then
                        poster = rmArt(info, showRid, "poster")
                        fanart = rmArt(info, showRid, "fanart")
                    end if
                    if showRid = "" then
                        poster = ""
                        fanart = ""
                    end if
                    rec = { id: sid, rid: showRid, title: ty.title, year: ty.year, poster: poster, fanart: fanart, smat: -1, bySeason: {}, seen: {} }
                    showsById[sid] = rec
                    showOrder.Push(sid)
                end if
                smat = rmMaturity(t)
                if smat > rec.smat then rec.smat = smat
                id = libEpisodeId(folder, s, e)
                if not rec.seen.DoesExist(id) then
                    rec.seen[id] = true
                    title = rmStr(t.episode_title)
                    if title = "" then title = "Episode " + e.ToStr()
                    key = s.ToStr()
                    if rec.bySeason[key] = invalid then rec.bySeason[key] = []
                    rec.bySeason[key].Push({
                        id: id, rid: rid, s: s, e: e, ord: s * 1000 + e, title: title,
                        video: "/api/v1/stream/" + rid, fmt: rmFormat(t.container),
                        thumb: rmArt(t, rid, "thumb"), srt: rmSubs(t, rid), mt: rmIsoSecs(rmModified(t)),
                        smat: smat
                    })
                    episodes = episodes + 1
                end if
            end if
        end if
    end for
    movies.SortBy("title", "i")
    shows = []
    for each sid in showOrder
        rec = showsById[sid]
        seasons = []
        for each key in rec.bySeason
            eps = rec.bySeason[key]
            eps.SortBy("ord")
            seasons.Push({ n: Val(key), eps: eps })
        end for
        seasons.SortBy("n")
        shows.Push({ id: rec.id, rid: rec.rid, title: rec.title, year: rec.year, poster: rec.poster, fanart: rec.fanart, smat: rec.smat, seasons: seasons })
    end for
    shows.SortBy("title", "i")
    cursor = ""
    if rmIsAA(json) then cursor = rmStr(json.cursor)
    return {
        v: 5, src: "api", size: movies.Count() + episodes, root: srv.url,
        server: { udn: "api:" + srv.url, name: srv.name, location: srv.url },
        movies: movies, shows: shows, cursor: cursor, partial: partial
    }
end function

' The server's genres (TMDB's, on Marquee's server), at most eight.
function rmGenres(list as dynamic) as object
    out = []
    if not rmIsArr(list) then return out
    for each g in list
        if rmStr(g) <> "" and out.Count() < 8 then out.Push(g)
    end for
    return out
end function

function rmModified(t as object) as dynamic
    if t.added_at <> invalid then return t.added_at
    return t.modified_at
end function

' A delta (`full: false`) that changes nothing: the library is as it was.
function rmUnchanged(json as dynamic) as boolean
    if not rmIsAA(json) or json.full <> false then return false
    noTitles = not rmIsArr(json.titles) or json.titles.Count() = 0
    noRemoved = not rmIsArr(json.removed) or json.removed.Count() = 0
    return noTitles and noRemoved
end function

' Movie, show and episode counts of a /api/v1 catalog, for Test Connection.
function rmCounts(json as dynamic) as object
    out = { movies: 0, shows: 0, episodes: 0 }
    if not rmIsAA(json) or not rmIsArr(json.titles) then return out
    shows = {}
    for each t in json.titles
        if rmIsAA(t) then
            if rmStr(t.kind) = "movie" then
                out.movies = out.movies + 1
            else if rmStr(t.kind) = "episode" then
                out.episodes = out.episodes + 1
                sid = rmStr(t.show_id)
                if rmIsAA(t.show) then sid = rmStr(t.show.id)
                shows[sid] = true
            end if
        end if
    end for
    out.shows = shows.Count()
    return out
end function

' ---------- watch state ----------

' The server's watch entries -> { id: { p, d, w, t } } under the channel's
' ids (byRid: server id -> channel id); entries of titles the channel does
' not hold are left out.
function rmWatchIn(json as dynamic, byRid as object) as object
    out = {}
    if not rmIsAA(json) or not rmIsArr(json.entries) then return out
    for each e in json.entries
        if rmIsAA(e) then
            rid = rmStr(e.id)
            if rid = "" then rid = rmStr(e.title_id)
            id = byRid[rid]
            t = rmIsoSecs(e.updated_at)
            if id <> invalid and t > 0 then
                w = 0
                if e.watched = true then w = 1
                p = rmInt(e.position_ms) \ 1000
                if w = 1 then p = 0
                out[id] = { p: p, d: rmInt(e.duration_ms) \ 1000, w: w, t: t }
            end if
        end if
    end for
    return out
end function

' Takes what the server has that is newer than this TV's own record (by
' when it was played; a tie keeps the TV's). Returns the ids that changed.
function rmMergeWatch(ws as object, incoming as object) as object
    changed = []
    for each id in incoming
        v = incoming[id]
        cur = ws[id]
        if cur = invalid or v.t > cur.t then
            d = v.d
            if d <= 0 and cur <> invalid then d = cur.d
            ws[id] = { p: v.p, d: d, w: v.w, t: v.t }
            changed.Push(id)
        end if
    end for
    return changed
end function

' The TV's records for `ids` as server watch entries (rids: channel id ->
' server id), keyed both ways: Tape Machine's title_id and Marquee's id. A
' record cleared on the TV (Mark unwatched) goes as position 0, not watched,
' which both servers store as cleared when it is the newer.
function rmWatchOut(ws as object, ids as object, rids as object) as object
    out = []
    for each id in ids
        v = ws[id]
        rid = rids[id]
        if v <> invalid and rid <> invalid and v.t > 0 then
            out.Push({ id: rid, title_id: rid, position_ms: v.p * 1000, duration_ms: v.d * 1000, watched: v.w = 1, updated_at: rmIsoText(v.t) })
        end if
    end for
    return out
end function

' What the TV has to send: records of titles the server holds (lib.byId's
' rid) and the profile may see (visible: libVisible's ids), played or
' changed since they were last sent (sent: id -> the time sent, updated
' here), at most `limit`. Returns { ids, rids, ws } for ServerTask's push.
' A title above the profile's level stays out: Tape Machine refuses a
' restricted profile's whole batch for one such entry.
function rmPushBatch(ws as object, lib as object, visible as object, sent as object, limit as integer) as object
    out = { ids: [], rids: {}, ws: {} }
    for each id in ws
        v = ws[id]
        it = lib.byId[id]
        if it <> invalid and visible.DoesExist(id) and it.rid <> invalid and it.rid <> "" and v.t > 0 and (sent[id] = invalid or sent[id] < v.t) then
            out.ids.Push(id)
            out.rids[id] = it.rid
            out.ws[id] = { p: v.p, d: v.d, w: v.w, t: v.t }
            sent[id] = v.t
            if out.ids.Count() >= limit then exit for
        end if
    end for
    return out
end function

' Which of a server's profiles keeps a channel profile's progress: the one of
' the same name (any case), else none.
function rmProfileFor(json as dynamic, name as string) as string
    if not rmIsAA(json) or not rmIsArr(json.profiles) then return ""
    for each p in json.profiles
        if rmIsAA(p) and LCase(rmStr(p.name).Trim()) = LCase(name.Trim()) then return rmStr(p.id)
    end for
    return ""
end function
