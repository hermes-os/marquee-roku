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

function isJunkName(name as string) as boolean
    return Left(name, 1) = "." or Left(name, 2) = "._"
end function
