' Scans the Tape Machine library on USB into a catalog, cached in cachefs.
' Publishes twice when possible: cached catalog immediately (fast boot),
' then the fresh scan only if the library signature changed.
'
' Catalog shape (v5):
'   { v, sig, root, fromCache,
'     movies: [{ id, dir, file, srt, title, year, genre, fanart, mt }],
'     shows:  [{ id, dir, title, year, fanart,
'                seasons: [{ n, eps: [{ id, file, s, e, title, srt, ord, th, mt }] }] }] }
' th=1 when a sidecar episode thumbnail (<basename>.jpg) sits beside the file.
' mt is the video file's modification time (epoch seconds, 0 when unknown);
' Recently Added and the hero read it.
' All paths are relative to root. Poster is dir + "/poster.jpg" (census: always present).

sub init()
    m.top.functionName = "scanLibrary"
end sub

sub scanLibrary()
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
        if cat <> invalid and cat.v = 5 and cat.movies <> invalid and cat.shows <> invalid then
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
            m.top.catalog = { v: 5, sig: "", root: "", fromCache: false, movies: [], shows: [] }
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
                            idText = idText + ep.id + ep.th.toStr()
                        end for
                    end for
                end if
            end if
        end for
    end if
    shows.SortBy("title")

    return { v: 5, sig: sha8(idText), root: root, fromCache: false, movies: movies, shows: shows }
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
    return { id: sha8(dir + "/" + video), dir: dir, file: video, srt: srt, title: ty.title, year: ty.year, genre: genre, fanart: fanart, mt: fileTime(fs, path + video) }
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
    jpgs = {}
    for each f in listing
        if not isJunkName(f) then
            lf2 = LCase(f)
            if Right(lf2, 4) = ".srt" then srts[Left(lf2, Len(lf2) - 4)] = f
            if Right(lf2, 4) = ".jpg" then jpgs[Left(lf2, Len(lf2) - 4)] = true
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
                    th = 0
                    if jpgs.DoesExist(base) then th = 1
                    rel = showDir + "/" + seasonName + "/" + f
                    eps.Push({ id: sha8(rel), file: seasonName + "/" + f, s: s, e: e, title: epTitle, srt: srt, ord: s * 1000 + e, th: th, mt: fileTime(fs, path + f) })
                end if
            end if
        end if
    end for
    eps.SortBy("ord")
    return eps
end function

' A file's modification time in epoch seconds; 0 when the drive will not say.
function fileTime(fs as object, path as string) as integer
    st = fs.Stat(path)
    if st = invalid or st.mtime = invalid then return 0
    return st.mtime.AsSeconds()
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
    if sep >= 0 then
        tail = Mid(base, sep + 4)
        ' tail may itself lead with the episode token: "1x00 - House of Bloo's"
        rxLead = CreateObject("roRegex", "^(S\d+\s*E\d+|\d+x\d+)\s*-?\s*", "i")
        tail = rxLead.Replace(tail, "")
        return cleanTitleTail(tail, epNum)
    end if
    ' no " - ": strip everything through SxxEyy / NxNN, then clean the tail
    rx = CreateObject("roRegex", "^.*?(S\d+\s*E\d+|\d+x\d+)[. _-]*", "i")
    t = rx.Replace(base, "")
    return cleanTitleTail(t, epNum)
end function

function cleanTitleTail(raw as string, epNum as integer) as string
    t = raw.Replace(".", " ").Replace("_", " ")
    junk = CreateObject("roRegex", "^(480p|720p|1080p|2160p|4k|uhd|hdr|hdr10|dv|sdr|web|webrip|web-dl|webdl|bluray|blu-ray|brrip|bdrip|hdtv|dvdrip|dvd|remux|x264|x265|h264|h265|hevc|avc|xvid|divx|aac|aac2|ac3|eac3|dd|ddp|dd5|ddp5|dts|atmos|truehd|10bit|8bit|amzn|nf|dsnp|hulu|hmax|max|atvp|pcok|roku|repack|proper|internal|limited|remastered|extended|unrated|uncut|multi|dual|dubbed|subbed|complete|-\w+)$", "i")
    words = t.Split(" ")
    keep = []
    for each w in words
        if w <> "" then
            if junk.IsMatch(w) then exit for
            keep.Push(w)
        end if
    end for
    out = ""
    for each w in keep
        if out <> "" then out = out + " "
        out = out + w
    end for
    out = out.Trim()
    if out = "" then return "Episode " + epNum.toStr()
    return out
end function
