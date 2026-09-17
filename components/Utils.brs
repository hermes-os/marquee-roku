' Shared pure helpers. Included by multiple components; each compiles its own copy.

function sha8(s as string) as string
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(s)
    d = CreateObject("roEVPDigest")
    d.Setup("sha1")
    return Left(d.Process(ba), 8)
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

function fmtTime(secs as integer) as string
    if secs < 0 then secs = 0
    h = secs \ 3600
    mn = (secs mod 3600) \ 60
    s = secs mod 60
    ms = mn.toStr()
    if mn < 10 and h > 0 then ms = "0" + ms
    ss = s.toStr()
    if s < 10 then ss = "0" + ss
    if h > 0 then return h.toStr() + ":" + ms + ":" + ss
    return ms + ":" + ss
end function

function videoExt(nameLower as string) as string
    e = Right(nameLower, 4)
    if e = ".mp4" or e = ".m4v" or e = ".mov" then return "mp4"
    if e = ".mkv" then return "mkv"
    return ""
end function

function isJunkName(name as string) as boolean
    return Left(name, 1) = "." or Left(name, 2) = "._"
end function
