' The library layout on the media server, turned into Marquee's catalog.
'
'   <library root>/MOVIES/<Genre>/<Title (Year)>/<video> + poster.jpg, fanart.jpg
'   <library root>/TV/<Show>/Season N/<episode videos> + <episode>.jpg thumbs
'
' The library root is whichever folder holds MOVIES and TV, however deep the
' server's media folder sits above it. Subtitles are what the server offers
' with each video (minidlna: a <video basename>.srt beside it).
'
' Catalog (v5):
'   { v, sig, size, root, server: { udn, name, location },
'     movies: [{ id, title, year, genre, video, fmt, poster, fanart, srt, mt }],
'     shows:  [{ id, title, year, poster, fanart,
'                seasons: [{ n, eps: [{ id, s, e, ord, title, video, fmt, thumb, srt, mt }] }] }] }
' root is the server's http origin; the URL fields are paths on it ("" when
' absent), so a server that moves to a new address only changes root. mt is
' the video's date as the server reports it (epoch seconds, 0 when unknown);
' Recently Added and the hero read it.
'
' Identity never depends on where the server keeps the files:
'   movie   sha8("movie:" + lowercased folder name)
'   show    sha8("TV/" + show folder)              (unchanged from the USB build)
'   episode sha8("ep:" + lowercased show folder + ":" + season + ":" + episode)

function libMovieId(folder as string) as string
    return sha8("movie:" + LCase(folder))
end function

function libShowId(folder as string) as string
    return sha8("TV/" + folder)
end function

function libEpisodeId(showFolder as string, s as integer, e as integer) as string
    return sha8("ep:" + LCase(showFolder) + ":" + s.ToStr() + ":" + e.ToStr())
end function

' Legacy (USB build) watch-state ids hashed the drive-relative file path.
' Old id -> current id, from a v4 catalog cache.
function libLegacyAliases(v4 as dynamic) as object
    out = {}
    if v4 = invalid or v4.movies = invalid or v4.shows = invalid then return out
    for each mv in v4.movies
        parts = mv.dir.Split("/")
        out[mv.id] = libMovieId(parts[parts.Count() - 1])
    end for
    for each sh in v4.shows
        folder = Mid(sh.dir, 4)
        for each season in sh.seasons
            for each ep in season.eps
                out[ep.id] = libEpisodeId(folder, ep.s, ep.e)
            end for
        end for
    end for
    return out
end function

' "/MediaItems/35.mp4" for urls on the server's origin; other urls stay absolute.
function libRel(base as string, url as string) as string
    if url = "" then return ""
    if LCase(Left(url, Len(base) + 1)) = LCase(base) + "/" then return Mid(url, Len(base) + 1)
    return url
end function

function libFmt(url as string) as string
    path = url
    q = path.Instr("?")
    if q >= 0 then path = Left(path, q)
    if LCase(Right(path, 4)) = ".mkv" then return "mkv"
    return "mp4"
end function

' ".mkv" etc. from the server url, for rebuilding legacy file names.
function libExt(url as string) as string
    path = url
    q = path.Instr("?")
    if q >= 0 then path = Left(path, q)
    for i = Len(path) to 1 step -1
        ch = Mid(path, i, 1)
        if ch = "." then return LCase(Mid(path, i))
        if ch = "/" then return ""
    end for
    return ""
end function

' Image items in a folder, by lowercased title (file name without extension).
function libImages(kids as object) as object
    out = {}
    for each k in kids
        if not k.folder and k.video = "" and k.image <> "" then
            key = LCase(k.title)
            if not out.DoesExist(key) then out[key] = k.image
        end if
    end for
    return out
end function

function libPick(images as object, names as object) as string
    for each n in names
        if images.DoesExist(n) then return images[n]
    end for
    return ""
end function

' One movie folder's children -> movie entry, or invalid when it has no video.
' The largest video is the movie, so a trailer or extra beside it never wins.
function libMovieFromFolder(base as string, genre as string, folder as string, kids as object, aliases as object) as dynamic
    video = invalid
    for each k in kids
        if not k.folder and k.video <> "" and not isJunkName(k.title) then
            if video = invalid or k.size > video.size then video = k
        end if
    end for
    if video = invalid then return invalid
    images = libImages(kids)
    ty = parseTitleYear(folder)
    id = libMovieId(folder)
    aliases[sha8("MOVIES/" + genre + "/" + folder + "/" + video.title + libExt(video.video))] = id
    return {
        id: id, title: ty.title, year: ty.year, genre: genre,
        video: libRel(base, video.video), fmt: libFmt(video.video),
        poster: libRel(base, libPick(images, ["poster", "folder", "cover"])),
        fanart: libRel(base, libPick(images, ["fanart", "backdrop"])),
        srt: libRel(base, video.srt), mt: video.date
    }
end function

' "Season 3" -> 3; -1 for any other folder name.
function libSeasonNumber(name as string) as integer
    rx = CreateObject("roRegex", "^season\s*0*(\d+)$", "i")
    match = rx.Match(name.Trim())
    if match.Count() = 2 then return match[1].ToInt()
    return -1
end function

' Season and episode numbers named in a title: SxxEyy, Sxx Eyy or NxNN.
' { s, e } or invalid.
function libEpisodeToken(title as string) as dynamic
    rx = CreateObject("roRegex", "S(\d+)\s*E(\d+)", "i")
    match = rx.Match(title)
    if match.Count() < 3 then
        rx = CreateObject("roRegex", "(?:^|[^0-9])(\d{1,2})x(\d{2,3})(?:[^0-9]|$)", "i")
        match = rx.Match(title)
    end if
    if match.Count() < 3 then return invalid
    return { s: match[1].ToInt(), e: match[2].ToInt() }
end function

' One season folder's children -> episodes sorted by (season, episode).
function libEpisodesFromSeason(base as string, showFolder as string, seasonFolder as string, seasonN as integer, kids as object, aliases as object) as object
    eps = []
    seen = {}
    images = libImages(kids)
    for each k in kids
        if not k.folder and k.video <> "" and not isJunkName(k.title) then
            tok = libEpisodeToken(k.title)
            s = -1
            e = -1
            title = ""
            if tok <> invalid then
                s = tok.s
                e = tok.e
                title = epTitleFrom(k.title, e)
            else if k.episode >= 0 then
                ' The server knows the numbers (from the file name) while the
                ' title is the file's own title tag.
                s = k.season
                if s < 0 then s = seasonN
                e = k.episode
                title = k.title.Trim()
                if title = "" then title = "Episode " + e.ToStr()
            end if
            if s >= 0 then
                id = libEpisodeId(showFolder, s, e)
                if not seen.DoesExist(id) then
                    seen[id] = true
                    aliases[sha8("TV/" + showFolder + "/" + seasonFolder + "/" + k.title + libExt(k.video))] = id
                    ' The episode's own <name>.jpg at full size; minidlna's album
                    ' art for it is shrunk to 160 px, too small for a wide card.
                    ' (A video whose title tag hides its name only has the latter.)
                    thumb = k.art
                    if images.DoesExist(LCase(k.title)) then thumb = images[LCase(k.title)]
                    eps.Push({
                        id: id, s: s, e: e, ord: s * 1000 + e, title: title,
                        video: libRel(base, k.video), fmt: libFmt(k.video),
                        thumb: libRel(base, thumb), srt: libRel(base, k.srt), mt: k.date
                    })
                end if
            end if
        end if
    end for
    eps.SortBy("ord")
    return eps
end function

function libFolders(kids as object) as object
    out = []
    for each k in kids
        if k.folder and not isJunkName(k.title) then out.Push(k)
    end for
    out.SortBy("title", "i")
    return out
end function

' Breadth-first from the server root to the folder holding MOVIES and/or TV.
' "Browse Folders" goes first so the plain file tree (which lists the
' pictures) wins over the server's video-only views.
'   { state: "ok", movies: <id or "">, tv: <id or ""> }
'   { state: "none" }   no library on this server
'   { state: "error" }  the server stopped answering
function libFindRoot(server as object, pageSize as integer) as object
    queue = [{ id: "0", depth: 0 }]
    browsed = 0
    while queue.Count() > 0 and browsed < 80
        node = queue.Shift()
        kids = dlnaBrowseAll(server, node.id, pageSize)
        browsed = browsed + 1
        if kids = invalid then return { state: "error" }
        hit = { state: "ok", movies: "", tv: "" }
        firsts = []
        rest = []
        for each k in kids
            if k.folder then
                t = UCase(k.title)
                if t = "MOVIES" and hit.movies = "" then hit.movies = k.id
                if t = "TV" and hit.tv = "" then hit.tv = k.id
                if t = "BROWSE FOLDERS" or t = "FOLDERS" then
                    firsts.Push({ id: k.id, depth: node.depth + 1 })
                else
                    rest.Push({ id: k.id, depth: node.depth + 1 })
                end if
            end if
        end for
        if hit.movies <> "" or hit.tv <> "" then return hit
        if node.depth < 4 then
            queue.Append(firsts)
            queue.Append(rest)
        end if
    end while
    return { state: "none" }
end function

' Reads the whole library from one server.
'   { state: "ok", catalog, aliases }  aliases maps legacy ids to current ids
'   { state: "none" }                  no library (or an empty one) here
'   { state: "error" }                 the scan did not finish; nothing to publish
function libScan(server as object, pageSize as integer) as object
    found = libFindRoot(server, pageSize)
    if found.state <> "ok" then return found
    base = server.base
    aliases = {}
    movies = []
    seenMovies = {}
    if found.movies <> "" then
        genres = dlnaBrowseAll(server, found.movies, pageSize)
        if genres = invalid then return { state: "error" }
        for each g in libFolders(genres)
            folders = dlnaBrowseAll(server, g.id, pageSize)
            if folders = invalid then return { state: "error" }
            for each f in libFolders(folders)
                kids = dlnaBrowseAll(server, f.id, pageSize)
                if kids = invalid then return { state: "error" }
                mv = libMovieFromFolder(base, g.title, f.title, kids, aliases)
                if mv <> invalid and not seenMovies.DoesExist(mv.id) then
                    seenMovies[mv.id] = true
                    movies.Push(mv)
                end if
            end for
        end for
    end if
    movies.SortBy("title", "i")

    shows = []
    episodes = 0
    if found.tv <> "" then
        series = dlnaBrowseAll(server, found.tv, pageSize)
        if series = invalid then return { state: "error" }
        for each sf in libFolders(series)
            kids = dlnaBrowseAll(server, sf.id, pageSize)
            if kids = invalid then return { state: "error" }
            seasons = []
            for each f in libFolders(kids)
                n = libSeasonNumber(f.title)
                if n >= 0 then
                    epKids = dlnaBrowseAll(server, f.id, pageSize)
                    if epKids = invalid then return { state: "error" }
                    eps = libEpisodesFromSeason(base, sf.title, f.title, n, epKids, aliases)
                    if eps.Count() > 0 then
                        seasons.Push({ n: n, eps: eps })
                        episodes = episodes + eps.Count()
                    end if
                end if
            end for
            if seasons.Count() > 0 then
                seasons.SortBy("n")
                images = libImages(kids)
                ty = parseTitleYear(sf.title)
                shows.Push({
                    id: libShowId(sf.title), title: ty.title, year: ty.year,
                    poster: libRel(base, libPick(images, ["poster", "folder", "cover"])),
                    fanart: libRel(base, libPick(images, ["fanart", "backdrop"])),
                    seasons: seasons
                })
            end if
        end for
    end if
    shows.SortBy("title", "i")

    size = movies.Count() + episodes
    if size = 0 then return { state: "none" }
    cat = {
        v: 5, size: size, root: base,
        server: { udn: server.udn, name: server.name, location: server.location },
        movies: movies, shows: shows
    }
    cat.sig = libSignature(cat)
    return { state: "ok", catalog: cat, aliases: aliases }
end function

' Changes whenever anything the screens show or play changes; independent of
' the server's address.
function libSignature(cat as object) as string
    return sha8(FormatJson({ m: cat.movies, s: cat.shows }))
end function

' Which scanned server to show. results: [{ udn, size }] for servers whose
' scan finished with a library. remembered: the udn shown last time ("" if
' none). cachedSize: size of the catalog already on screen (0 if none).
' The remembered server stays unless a larger library appears; when it cannot
' be reached, another server replaces it only if that one is larger, so a
' small second server never stands in for the missing main library.
' Returns the udn to show, or "" to keep what is on screen.
function libChooseServer(results as object, remembered as string, cachedSize as integer) as string
    best = invalid
    for each r in results
        if best = invalid or r.size > best.size then best = r
    end for
    if best = invalid then return ""
    for each r in results
        if r.udn = remembered then
            if best.size > r.size then return best.udn
            return r.udn
        end if
    end for
    if remembered <> "" and best.size <= cachedSize then return ""
    return best.udn
end function

' --- episode title cleaning ---

' "Show - S01E02 - The Title.720p.WEB" -> "The Title". name is a file name
' without its extension (what the server reports as the title).
function epTitleFrom(name as string, epNum as integer) as string
    sep = name.Instr(" - ")
    if sep >= 0 then
        tail = Mid(name, sep + 4)
        ' tail may itself lead with episode tokens: "1x00 - House of Bloo's"
        rxLead = CreateObject("roRegex", "^((S\d+\s*E\d+|\d+x\d+)\s*-?\s*)+", "i")
        tail = rxLead.Replace(tail, "")
        return cleanTitleTail(tail, epNum)
    end if
    ' no " - ": strip everything through SxxEyy / NxNN, then clean the tail
    rx = CreateObject("roRegex", "^.*?(S\d+\s*E\d+|\d+x\d+)[. _-]*", "i")
    return cleanTitleTail(rx.Replace(name, ""), epNum)
end function

function cleanTitleTail(raw as string, epNum as integer) as string
    t = raw.Replace(".", " ").Replace("_", " ")
    junk = CreateObject("roRegex", "^(480p|720p|1080p|2160p|4k|uhd|hdr|hdr10|dv|sdr|web|webrip|web-dl|webdl|bluray|blu-ray|brrip|bdrip|hdtv|dvdrip|dvd|remux|x264|x265|h264|h265|hevc|avc|xvid|divx|aac|aac2|ac3|eac3|dd|ddp|dd5|ddp5|dts|atmos|truehd|10bit|8bit|amzn|nf|dsnp|hulu|hmax|max|atvp|pcok|roku|repack|proper|internal|limited|remastered|extended|unrated|uncut|multi|dual|dubbed|subbed|complete|-\w+)$", "i")
    out = ""
    for each w in t.Split(" ")
        if w <> "" then
            if junk.IsMatch(w) then exit for
            if out <> "" then out = out + " "
            out = out + w
        end if
    end for
    out = out.Trim()
    if out = "" then return "Episode " + epNum.ToStr()
    return out
end function
