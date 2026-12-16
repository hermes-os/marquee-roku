' Catalog identity, shared by every library source: a title's id never
' depends on where the server keeps its files or on which server it came
' from, so watch progress made from the home DLNA server carries to the same
' library reached over Tailscale or a tunnel (/api/v1) and back.
'
'   movie   sha8("movie:" + lowercased folder name)
'   show    sha8("TV/" + show folder)              (unchanged from the USB build)
'   episode sha8("ep:" + lowercased show folder + ":" + season + ":" + episode)
'
' The folder names are the library's own: the DLNA scan reads them from the
' server's folder view; an /api/v1 server reports them (Tape Machine's
' `identity`) or they are rebuilt from the title and year it reports
' (Marquee's server), which is the drive's `Title (Year)` layout.

function sha8(s as string) as string
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(s)
    d = CreateObject("roEVPDigest")
    d.Setup("sha1")
    return Left(d.Process(ba), 8)
end function

function libMovieId(folder as string) as string
    return sha8("movie:" + LCase(folder))
end function

function libShowId(folder as string) as string
    return sha8("TV/" + folder)
end function

function libEpisodeId(showFolder as string, s as integer, e as integer) as string
    return sha8("ep:" + LCase(showFolder) + ":" + s.ToStr() + ":" + e.ToStr())
end function

' "Title (1994)" -> { title: "Title", year: 1994 }
function parseTitleYear(name as string) as object
    rx = CreateObject("roRegex", "^(.*) \((\d{4})\)$", "")
    match = rx.Match(name)
    if match.Count() = 3 then
        return { title: match[1], year: Val(match[2]) }
    end if
    return { title: name, year: 0 }
end function

' The folder name a title and year came from: parseTitleYear backwards.
function libFolderName(title as string, year as integer) as string
    if year > 0 then return title + " (" + year.ToStr() + ")"
    return title
end function

function isJunkName(name as string) as boolean
    return Left(name, 1) = "." or Left(name, 2) = "._"
end function
