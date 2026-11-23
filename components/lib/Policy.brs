' What a title's genres are and who may see it: the desktop's
' content_policy, on the Roku catalog's fields.
'
' A movie's folder genre is the genre folder under MOVIES/ when it is one of
' the known genre names; a show has none. Title-inferred genres follow, and
' TMDB's genres replace both when it named any (unless TMDB named only
' generic family labels, which then lead the local ones).

function plUnique(genres as object) as object
    seen = {}
    out = []
    for each raw in genres
        g = raw.Trim()
        k = LCase(g)
        if g <> "" and not seen.DoesExist(k) then
            seen[k] = true
            out.Push(g)
        end if
    end for
    return out
end function

' CatalogContentPolicy offlineLookupKey: year suffix and possessives gone,
' every other non-alphanumeric run one space, lowercased.
function plLookupKey(title as string) as string
    if m.plYearRx = invalid then m.plYearRx = CreateObject("roRegex", "\s*\(\d{4}\)\s*$", "")
    key = m.plYearRx.ReplaceAll(title, "")
    key = key.Replace("'", "").Replace("’", "")
    return normText(key)
end function

function plContainsAny(key as string, fragments as object) as boolean
    for each f in fragments
        if key.Instr(f) >= 0 then return true
    end for
    return false
end function

function plOfflineTvGenres(showTitle as string) as object
    if m.plTvMap = invalid then
        m.plTvMap = {
            "american godfathers the five families": ["Documentary", "Crime"],
            "ancient aliens": ["Documentary", "History"],
            "bill nye the science guy": ["Kids", "Family", "Documentary"],
            "bluey": ["Kids", "Animation", "Family"],
            "bluey minisodes": ["Kids", "Animation", "Family"],
            "captain planet and the planeteers": ["Kids", "Animation", "Family", "Adventure"],
            "fallout": ["Drama", "Action", "Science Fiction"],
            "fosters home for imaginary friends": ["Kids", "Animation", "Comedy", "Family"],
            "game of thrones": ["Drama", "Fantasy"],
            "hey arnold": ["Kids", "Animation", "Comedy", "Family"],
            "holy marvels with dennis quaid": ["Documentary", "History"],
            "hunting hitler": ["Documentary", "History"],
            "joe pera talks with you": ["Comedy"],
            "king of the hill": ["Animation", "Comedy"],
            "outlander": ["Drama", "Romance"],
            "secrets declassified with david duchovny": ["Documentary", "History"],
            "seinfeld": ["Comedy"],
            "star trek deep space nine": ["Science Fiction", "Adventure", "Drama"],
            "star trek the next generation": ["Science Fiction", "Adventure", "Drama"],
            "star trek the original series": ["Science Fiction", "Adventure", "Drama"],
            "the magic school bus": ["Kids", "Animation", "Family", "Documentary"],
            "the office us": ["Comedy"],
            "the simpsons": ["Animation", "Comedy"],
            "the why files": ["Documentary", "Mystery"],
            "the x files": ["Drama", "Mystery", "Science Fiction"],
            "tuttle twins": ["Kids", "Animation", "Family"]
        }
    end if
    key = plLookupKey(showTitle)
    if m.plTvMap.DoesExist(key) then return m.plTvMap[key]
    inferred = []
    if key.Instr("star trek") >= 0 then
        inferred.Push("Science Fiction")
        inferred.Push("Adventure")
    end if
    if plContainsAny(key, ["science", "history", "ancient", "declassified", "files"]) then inferred.Push("Documentary")
    if plContainsAny(key, ["school", "kids"]) then
        inferred.Push("Kids")
        inferred.Push("Family")
    end if
    if key.Instr("animated") >= 0 then inferred.Push("Animation")
    return plUnique(inferred)
end function

function plOfflineMovieGenres(movieTitle as string) as object
    if m.plMovieLists = invalid then
        m.plMovieLists = [
            ["Animation", ["abominable", "aladdin", "alvin and the chipmunks", "bambi", "beauty and the beast", "bee movie", "big hero 6", "boss baby", "brave", "bug s life", "cars", "castle in the sky", "cinderella", "coco", "croods", "despicable me", "dumbo", "elemental", "encanto", "emperor s new groove", "fantastic mr fox", "finding dory", "finding nemo", "frozen", "ice age", "incredibles", "inside out", "iron giant", "jungle book", "klaus", "kung fu panda", "lion king", "lilo stitch", "little mermaid", "luca", "madagascar", "megamind", "minions", "mitchells vs the machines", "moana", "monsters inc", "monsters university", "monsters vs aliens", "my neighbor totoro", "onward", "over the hedge", "penguins of madagascar", "princess mononoke", "puss in boots", "ralph breaks the internet", "ratatouille", "rise of the guardians", "shrek", "soul", "spirited away", "spirit stallion", "tangled", "the bad guys", "the wild robot", "toy story", "treasure planet", "trolls", "turbo", "turning red", "up", "wall e", "wallace gromit", "wreck it ralph", "zootopia"]],
            ["Adventure", ["alice in wonderland", "aliens in the attic", "borrowers", "castle in the sky", "chronicles of narnia", "duma", "escape from", "explorers", "goonies", "gulliver", "honey i shrunk", "how to train your dragon", "hugo", "indian in the cupboard", "jumanji", "mighty joe young", "nim s island", "neverending story", "oz the great", "pagemaster", "peter pan", "princess bride", "rocketeer", "spy kids", "stardust", "swiss family robinson", "the water horse", "treasure planet", "zathura"]],
            ["Comedy", ["alvin and the chipmunks", "baby s day out", "bean", "bee movie", "charlie and the chocolate factory", "dennis the menace", "despicable me", "elf", "freaky friday", "game plan", "home alone", "honey i", "jingle all the way", "little rascals", "major payne", "matilda", "minions", "mousehunt", "mr bean", "mrs doubtfire", "paddington", "problem child", "richie rich", "school of rock", "shrek", "tooth fairy"]],
            ["Fantasy", ["alice in wonderland", "casper", "chronicles of narnia", "enchanted", "hocus pocus", "hook", "how the grinch", "indian in the cupboard", "lemony snicket", "neverending story", "oz the great", "pagemaster", "peter pan", "princess bride", "santa clause", "spiderwick", "stardust", "tooth fairy", "wizard of oz"]],
            ["Science Fiction", ["aliens in the attic", "escape from planet earth", "e t", "explorers", "iron giant", "megamind", "monsters vs aliens", "treasure planet", "wall e", "zathura"]],
            ["Sports", ["cars", "game plan", "hoosiers", "little giants", "sandlot", "space jam", "turbo"]],
            ["Music", ["aladdin", "beauty and the beast", "coco", "encanto", "frozen", "lion king", "mary poppins", "moana", "music man", "little mermaid", "sound of music", "trolls"]],
            ["Holiday", ["christmas", "elf", "frozen", "grinch", "home alone", "it s a wonderful life", "jingle all the way", "klaus", "santa clause"]],
            ["Drama", ["a little princess", "children of heaven", "free willy", "jack", "old yeller", "secondhand lions", "sound of music", "wonder"]]
        ]
    end if
    if m.plMovieRx = invalid then
        ' One alternation per genre: a handful of regex tests per title rather
        ' than hundreds of substring searches.
        m.plMovieRx = []
        for each entry in m.plMovieLists
            m.plMovieRx.Push({ genre: entry[0], rx: CreateObject("roRegex", entry[1].Join("|"), "") })
        end for
    end if
    key = plLookupKey(movieTitle)
    inferred = []
    for each entry in m.plMovieRx
        if entry.rx.IsMatch(key) then inferred.Push(entry.genre)
    end for
    return plUnique(inferred)
end function

' CatalogContentPolicy folderGenreOf: a known genre name, capitalized per word
' (a hyphen starts a word: "Sci-Fi"). Empty otherwise.
function plFolderGenre(folder as dynamic) as string
    if folder = invalid or folder = "" then return ""
    if m.plFolderSeen = invalid then m.plFolderSeen = {}
    seen = m.plFolderSeen[folder]
    if seen = invalid then
        seen = plFolderGenreOf(folder)
        m.plFolderSeen[folder] = seen
    end if
    return seen
end function

function plFolderGenreOf(folder as string) as string
    known = {
        "action": 1, "adventure": 1, "animation": 1, "anime": 1, "biography": 1, "comedy": 1,
        "crime": 1, "documentary": 1, "drama": 1, "family": 1, "fantasy": 1, "film noir": 1,
        "history": 1, "horror": 1, "kids": 1, "holiday": 1, "music": 1, "musical": 1,
        "mystery": 1, "romance": 1, "sci-fi": 1, "science fiction": 1, "sport": 1, "sports": 1,
        "suspense": 1, "thriller": 1, "war": 1, "western": 1
    }
    low = LCase(folder.Trim())
    if not known.DoesExist(low) then return ""
    out = ""
    start = true
    for i = 1 to Len(low)
        ch = Mid(low, i, 1)
        if start then ch = UCase(ch)
        out = out + ch
        start = (ch = " " or ch = "-")
    end for
    return out
end function

' The genres without online metadata.
function plLocalGenres(kind as string, title as string, folder as dynamic) as object
    genres = []
    fg = plFolderGenre(folder)
    if fg <> "" then genres.Push(fg)
    if kind = "show" then
        inferred = plOfflineTvGenres(title)
    else
        inferred = plOfflineMovieGenres(title)
    end if
    genres.Append(inferred)
    return plUnique(genres)
end function

' MediaItem displayGenres.
function plDisplayGenres(local as object, meta as dynamic) as object
    if meta = invalid or meta.g = invalid or meta.g.Count() = 0 then return local
    remote = plUnique(meta.g)
    allGeneric = remote.Count() > 0
    for each g in remote
        l = LCase(g)
        if not (l = "family" or l = "kids" or l = "kids & family" or l = "children") then allGeneric = false
    end for
    if allGeneric and local.Count() > 0 then
        both = []
        both.Append(remote)
        both.Append(local)
        return plUnique(both)
    end if
    return remote
end function

' Maturity: 0 Kids, 1 Family, 2 Teen, 3 Adult (MaturityLevel.swift via
' content_policy::maturityOf). The stored US certification decides; NR and
' Unrated are Adult unless the genres say family; an empty or unknown
' (foreign) certification falls back to the genres. `folder` "Educational"
' never reaches Kids: that folder holds documentaries for grown-ups.
function plMaturity(certification as dynamic, genres as object, folder as dynamic) as integer
    level = plMaturityOf(certification, genres)
    if folder <> invalid and LCase(folder) = "educational" and level < 2 then level = 2
    return level
end function

function plMaturityOf(certification as dynamic, genres as object) as integer
    set = {}
    for each g in genres
        n = LCase(g.Trim())
        if n <> "" then set[n] = true
    end for
    hasFamily = set.DoesExist("family") or set.DoesExist("kids & family") or set.DoesExist("children")
    hasKids = set.DoesExist("kids") or set.DoesExist("children") or set.DoesExist("preschool")
    hasAnimation = set.DoesExist("animation") or set.DoesExist("animated")
    hasMature = set.DoesExist("horror") or set.DoesExist("crime") or set.DoesExist("thriller") or set.DoesExist("war")
    kidsSignal = hasKids or (hasFamily and hasAnimation)

    cert = ""
    if certification <> invalid then cert = UCase(certification.Trim()).Replace("RATED ", "")
    if cert <> "" then
        if cert = "TV-Y" or cert = "TV-Y7" or cert = "TV-Y7-FV" or cert = "TV-G" or cert = "G" then return 0
        if cert = "PG" or cert = "TV-PG" then
            if kidsSignal then return 0
            if hasFamily or hasAnimation then return 1
            return 2
        end if
        if cert = "PG-13" or cert = "TV-14" then return 2
        if cert = "R" or cert = "NC-17" or cert = "TV-MA" then return 3
        if cert = "NR" or cert = "UNRATED" or cert = "NOT RATED" or cert = "UR" then
            if kidsSignal then return 0
            if hasFamily then return 1
            return 3
        end if
        ' A certification of another country: the genre rule.
        if kidsSignal then return 0
        if hasFamily then return 1
        return 3
    end if
    if set.Count() = 0 then return 3
    if kidsSignal then return 0
    if hasFamily then return 1
    if hasMature then return 3
    return 2
end function

' UserProfile.allows: Adult sees everything; Kids sees up to Family; Family and
' Teen up to their own level.
function plAllows(profileMaturity as integer, itemMaturity as integer) as boolean
    if profileMaturity >= 3 then return true
    ceiling = profileMaturity
    if profileMaturity <= 0 then ceiling = 1
    return itemMaturity <= ceiling
end function
