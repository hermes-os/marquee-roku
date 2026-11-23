' Generated libraries for the rule tests: catalogs shaped as CatalogTask
' publishes them, and TMDB facts keyed as MetadataTask stores them.

function fxGenres() as object
    return ["Action", "Comedy", "Drama", "Family", "Horror", "Educational", "Sci-Fi", "Thriller"]
end function

' Catalog v5 entries (components/Library.brs): URL fields are paths on the
' server's origin, "" when the library has no such file. Every movie has a
' poster; `fanart` says whether it has fanart too.
function fxRoot() as string
    return "http://10.0.0.2:8200"
end function

function fxMovie(id as string, title as string, year as integer, genre as string, fanart as boolean, mt as integer) as object
    fan = ""
    if fanart then fan = "/AlbumArt/" + id + "-fanart.jpg"
    return { id: id, title: title, year: year, genre: genre, video: "/MediaItems/" + id + ".mp4", fmt: "mp4", poster: "/AlbumArt/" + id + "-poster.jpg", fanart: fan, srt: "", mt: mt }
end function

function fxShow(id as string, title as string, year as integer, fanart as boolean, seasons as object) as object
    fan = ""
    if fanart then fan = "/AlbumArt/" + id + "-fanart.jpg"
    return { id: id, title: title, year: year, poster: "/AlbumArt/" + id + "-poster.jpg", fanart: fan, seasons: seasons }
end function

function fxEpisode(id as string, s as integer, e as integer, title as string, mt as integer) as object
    return { id: id, s: s, e: e, ord: s * 1000 + e, title: title, video: "/MediaItems/" + id + ".mkv", fmt: "mkv", thumb: "", srt: "", mt: mt }
end function

function fxCatalog(nMovies as integer, nShows as integer, epsPerShow as integer) as object
    cat = { v: 5, sig: "fx" + nMovies.toStr() + "-" + nShows.toStr(), root: fxRoot(), movies: [], shows: [] }
    folders = fxGenres()
    for i = 1 to nMovies
        g = folders[i mod folders.Count()]
        firsts = ["Silent", "Broken", "Golden", "Hidden", "Midnight", "Crimson", "Frozen", "Burning", "Distant", "Electric", "Gentle", "Hollow", "Iron", "Jagged", "Lonely", "Marble", "Neon", "Paper", "Quiet", "Rusty", "Savage", "Tender", "Velvet", "Wicked", "Yellow", "Ancient", "Bitter", "Cosmic", "Desert", "Empty", "Fallen", "Glass", "Hungry", "Island", "Jungle", "Killer", "Little", "Mighty", "Northern", "Ocean", "Phantom", "Radiant", "Scarlet", "Thunder", "Urban", "Vanished", "Winter", "Shadow", "Secret", "Summer", "Wild", "Lost", "Dark", "Final", "Brave", "Cold", "Deep", "Fast", "Grand", "High"]
        seconds = ["River", "Number", "Heart", "Signal", "Road", "Garden", "Harbor", "Engine", "Mirror", "Promise"]
        title = firsts[i mod firsts.Count()] + " " + seconds[(i \ firsts.Count()) mod seconds.Count()] + " " + i.toStr()
        if i mod 50 = 0 then title = "Star Wars Part " + i.toStr()
        if i mod 97 = 0 then title = "A Christmas Wish " + i.toStr()
        year = 1950 + (i mod 75)
        id = "m" + txPad(i, 5)
        cat.movies.Push(fxMovie(id, title, year, g, (i mod 3 = 0), 1700000000 + i * 3600))
    end for
    for k = 1 to nShows
        title = "Show Number " + k.toStr()
        if k = 1 then title = "Bluey"
        sid = "s" + txPad(k, 3)
        seasons = []
        perSeason = 10
        n = 0
        sn = 1
        while n < epsPerShow
            eps = []
            for e = 1 to perSeason
                if n < epsPerShow then
                    eps.Push(fxEpisode(sid + "e" + txPad(sn, 2) + txPad(e, 3), sn, e, "Chapter " + e.toStr(), 1690000000 + k * 86400 + n))
                    n = n + 1
                end if
            end for
            seasons.Push({ n: sn, eps: eps })
            sn = sn + 1
        end while
        cat.shows.Push(fxShow(sid, title, 2000 + k, true, seasons))
    end for
    return cat
end function

function fxMeta(cat as object) as object
    meta = {}
    certs = ["G", "PG", "PG-13", "R", "NR", "", "TV-MA", "12A"]
    actors = ["Ann Lee", "Bo Diaz", "Cy Park", "Di Moss", "Ed Fong", "Flo Ray", "Gus Tam", "Hal Ivy"]
    directors = ["Ida North", "Jo South", "Kit East", "Lu West"]
    words = ["detective", "space", "family", "ghost", "island", "robot", "heist", "dragon", "river", "winter"]
    i = 0
    for each mv in cat.movies
        i = i + 1
        if i mod 7 <> 0 then
            g = [mv.genre]
            if mv.genre = "Sci-Fi" then g = ["Science Fiction", "Adventure"]
            if mv.genre = "Educational" then g = ["Documentary"]
            if mv.genre = "Family" then g = ["Family", "Animation"]
            cast = []
            for c = 0 to 4
                cast.Push(actors[(i + c * 3) mod actors.Count()])
            end for
            ov = "A " + words[i mod words.Count()] + " story about the " + words[(i * 3) mod words.Count()] + " and a " + words[(i * 7) mod words.Count()]
            meta[metaKey("m", mv.title, mv.year)] = { id: 1000 + i, ov: ov, g: g, c: cast, dr: directors[i mod directors.Count()], va: 5 + (i mod 50) / 10.0, vc: (i * 37) mod 500, ce: certs[i mod certs.Count()], rt: 70 + (i mod 80), po: (i mod 40) * 1.0, co: "", kw: [words[i mod words.Count()]], pp: "/p" + i.toStr() + ".jpg", bp: "/b" + i.toStr() + ".jpg", rd: mv.year.toStr() + "-05-01" }
        end if
    end for
    for each sh in cat.shows
        if sh.title = "Bluey" then
            meta[metaKey("s", sh.title, sh.year)] = { id: 9, ov: "A puppy.", g: ["Animation", "Family", "Kids"], c: [], dr: "Joe Brumm", va: 9, vc: 400, ce: "TV-Y", rt: 7, po: 30, co: "", kw: [], pp: "", bp: "", rd: "2018-10-01" }
        else
            meta[metaKey("s", sh.title, sh.year)] = { id: 10, ov: "Grown-up drama.", g: ["Drama", "Crime"], c: ["Ann Lee"], dr: "Ida North", va: 8, vc: 900, ce: "TV-MA", rt: 45, po: 50, co: "", kw: [], pp: "", bp: "", rd: "2005-01-01" }
        end if
    end for
    return meta
end function

' A clock for a given local date at noon (tests run with the interpreter's
' zone; rules read only the fields).
function fxClock(year as integer, month as integer, day as integer) as object
    dt = CreateObject("roDateTime")
    dt.FromISO8601String(year.toStr() + "-" + txPad(month, 2) + "-" + txPad(day, 2) + "T12:00:00Z")
    return { now: dt.AsSeconds(), year: year, month: month, day: day }
end function

function fxState() as object
    return rowsNewState()
end function
