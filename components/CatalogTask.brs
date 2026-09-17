' Scans the Tape Machine library on USB into a catalog, cached in cachefs.
' Publishes twice when possible: cached catalog immediately (fast boot),
' then the fresh scan only if the library signature changed.
'
' Catalog shape (v1):
'   { v, sig, root, fromCache,
'     movies: [{ id, dir, file, srt, title, year, genre, fanart }],
'     shows:  [{ id, dir, title, year, fanart,
'                seasons: [{ n, eps: [{ id, file, s, e, title, srt, ord }] }] }] }
' All paths are relative to root. Poster is dir + "/poster.jpg" (census: always present).

sub init()
    m.top.functionName = "run"
end sub

sub run()
    m.rxCross = CreateObject("roRegex", "(\d+)x(\d+)", "i")
    fs = CreateObject("roFileSystem")
    root = discoverRoot(fs)
    cachedSig = ""
    published = false

    cachedText = ""
    if CreateObject("roFileSystem").Exists("cachefs:/marquee-catalog.json") then
        cachedText = ReadAsciiFile("cachefs:/marquee-catalog.json")
    end if
    if cachedText <> invalid and cachedText <> "" then
        cat = ParseJson(cachedText)
        if cat <> invalid and cat.v = 2 and cat.movies <> invalid and cat.shows <> invalid then
            cat.root = root
            cat.fromCache = true
            cachedSig = cat.sig
            m.top.catalog = cat
            published = true
            print "CATALOG: cache published sig="; cachedSig; " movies="; cat.movies.Count()
        end if
    end if

    if root = "" then
        print "CATALOG: no source root"
        if not published then
            m.top.catalog = { v: 2, sig: "", root: "", fromCache: false, movies: [], shows: [] }
        end if
        return
    end if

    clock = CreateObject("roTimespan")
    clock.Mark()
    fresh = scanAll(fs, root)
    print "CATALOG: scan movies="; fresh.movies.Count(); " shows="; fresh.shows.Count(); " ms="; clock.TotalMilliseconds(); " sig="; fresh.sig

    if fresh.sig <> cachedSig then
        m.top.catalog = fresh
        txt = FormatJson(fresh)
        if txt <> invalid and txt <> "" then
            ok = WriteAsciiFile("cachefs:/marquee-catalog.json", txt)
            print "CATALOG: cache write ok="; ok; " bytes="; Len(txt)
        end if
    else
        print "CATALOG: unchanged"
    end if
end sub

function discoverRoot(fs as object) as string
    for each v in fs.GetVolumeList()
        if Left(v, 3) = "ext" then
            base = v
            if Right(base, 1) = ":" then base = base + "/"
            listing = fs.GetDirectoryListing(base)
            if listing <> invalid then
                for each name in listing
                    l = LCase(name)
                    if not isJunkName(name) and l.Instr("tape") >= 0 then
                        cand = base + name + "/"
                        inner = fs.GetDirectoryListing(cand)
                        if inner <> invalid then
                            hasM = false
                            hasT = false
                            for each s in inner
                                if s = "MOVIES" then hasM = true
                                if s = "TV" then hasT = true
                            end for
                            if hasM and hasT then return cand
                        end if
                    end if
                end for
            end if
        end if
    end for
    return ""
end function

function scanAll(fs as object, root as string) as object
    idText = ""
    movies = []
    genres = fs.GetDirectoryListing(root + "MOVIES/")
    if genres <> invalid then
        genreNames = []
        for each g in genres
            if not isJunkName(g) then genreNames.Push(g)
        end for
        genreNames.Sort()
        for each g in genreNames
            gpath = root + "MOVIES/" + g + "/"
            titles = fs.GetDirectoryListing(gpath)
            if titles <> invalid then
                for each t in titles
                    if not isJunkName(t) then
                        entry = scanMovieDir(fs, g, t, gpath + t + "/")
                        if entry <> invalid then
                            movies.Push(entry)
                            idText = idText + entry.id
                        end if
                    end if
                end for
            end if
        end for
    end if
    movies.SortBy("title")

    shows = []
    rxEp = CreateObject("roRegex", "S(\d+)\s*E(\d+)", "i")
    seriesDirs = fs.GetDirectoryListing(root + "TV/")
    if seriesDirs <> invalid then
        for each sname in seriesDirs
            if not isJunkName(sname) then
                entry = scanSeriesDir(fs, rxEp, sname, root + "TV/" + sname + "/")
                if entry = invalid then print "CATALOG: skipped series ["; sname; "]"
                if entry <> invalid then
                    shows.Push(entry)
                    idText = idText + entry.id
                    for each season in entry.seasons
                        for each ep in season.eps
                            idText = idText + ep.id
                        end for
                    end for
                end if
            end if
        end for
    end if
    shows.SortBy("title")

    return { v: 2, sig: sha8(idText), root: root, fromCache: false, movies: movies, shows: shows }
end function

function scanMovieDir(fs as object, genre as string, dirName as string, path as string) as dynamic
    listing = fs.GetDirectoryListing(path)
    if listing = invalid then return invalid
    video = ""
    srt = ""
    fanart = false
    for each f in listing
        if not isJunkName(f) then
            lf = LCase(f)
            if videoExt(lf) <> "" and video = "" then video = f
            if Right(lf, 4) = ".srt" and srt = "" then srt = f
            if lf = "fanart.jpg" then fanart = true
        end if
    end for
    if video = "" then return invalid
    ty = parseTitleYear(dirName)
    dir = "MOVIES/" + genre + "/" + dirName
    return { id: sha8(dir + "/" + video), dir: dir, file: video, srt: srt, title: ty.title, year: ty.year, genre: genre, fanart: fanart }
end function

function scanSeriesDir(fs as object, rxEp as object, dirName as string, path as string) as dynamic
    listing = fs.GetDirectoryListing(path)
    if listing = invalid then return invalid
    ty = parseTitleYear(dirName)
    dir = "TV/" + dirName
    fanart = false
    seasons = []
    for each entry in listing
        if not isJunkName(entry) then
            if LCase(entry) = "fanart.jpg" then fanart = true
            if Left(entry, 7) = "Season " then
                n = Val(Mid(entry, 8))
                eps = scanSeasonDir(fs, rxEp, dir, entry, path + entry + "/")
                if eps.Count() > 0 then seasons.Push({ n: n, eps: eps })
            end if
        end if
    end for
    if seasons.Count() = 0 then return invalid
    seasons.SortBy("n")
    return { id: sha8(dir), dir: dir, title: ty.title, year: ty.year, fanart: fanart, seasons: seasons }
end function

function scanSeasonDir(fs as object, rxEp as object, showDir as string, seasonName as string, path as string) as object
    eps = []
    listing = fs.GetDirectoryListing(path)
    if listing = invalid then return eps
    srts = {}
    for each f in listing
        if not isJunkName(f) and Right(LCase(f), 4) = ".srt" then
            srts[LCase(Left(f, Len(f) - 4))] = f
        end if
    end for
    for each f in listing
        if not isJunkName(f) then
            lf = LCase(f)
            if videoExt(lf) <> "" then
                match = rxEp.Match(f)
                if match.Count() < 3 then match = m.rxCross.Match(f)
                if match.Count() = 3 then
                    s = Val(match[1])
                    e = Val(match[2])
                    epTitle = epTitleFrom(f, e)
                    base = Left(lf, Len(lf) - 4)
                    srt = ""
                    if srts.DoesExist(base) then srt = srts[base]
                    if srt = "" and srts.DoesExist(base + ".en") then srt = srts[base + ".en"]
                    rel = showDir + "/" + seasonName + "/" + f
                    eps.Push({ id: sha8(rel), file: seasonName + "/" + f, s: s, e: e, title: epTitle, srt: srt, ord: s * 1000 + e })
                end if
            end if
        end if
    end for
    eps.SortBy("ord")
    return eps
end function

function epTitleFrom(fileName as string, epNum as integer) as string
    base = fileName
    dot = 0
    for i = Len(base) to 1 step -1
        if Mid(base, i, 1) = "." then
            dot = i
            exit for
        end if
    end for
    if dot > 1 then base = Left(base, dot - 1)
    sep = base.Instr(" - ")
    if sep >= 0 then return Mid(base, sep + 4)
    ' scene-style dotted name: drop everything through SxxEyy, then quality tokens
    rx = CreateObject("roRegex", "^.*?S\d+\s*E\d+[. ]*", "i")
    t = rx.Replace(base, "")
    junk = CreateObject("roRegex", "(?:^|[. ])(?:480p|720p|1080p|2160p|WEB|WEBRip|WEB-DL|BluRay|HDTV|DVDRip|x264|x265|HEVC|AAC|DDP.*|REPACK)(?=[. ]|$)", "i")
    t = junk.ReplaceAll(t, "")
    t = t.Replace(".", " ").Trim()
    if t = "" then return "Episode " + epNum.toStr()
    return t
end function
