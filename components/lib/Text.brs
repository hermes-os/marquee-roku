' Text rules shared by every surface: the desktop's normalized text, its
' franchise key and browse order, the holiday score, a stable hash, and the
' sort keys BrightScript's own SortBy is fed (roArray.SortBy is not stable in
' every runtime, so every key below ends in something unique).
'
' Pure functions over their arguments; the only state is a per-thread cache of
' compiled regular expressions in m.txRx.

function txRx() as object
    if m.txRx = invalid then
        ' Alternations rather than character classes: a class of multi-byte
        ' letters would match single bytes where the regex runs byte-wise.
        m.txRx = {
            nonAlnum: CreateObject("roRegex", "[^a-z0-9]+", ""),
            nonAscii: CreateObject("roRegex", "[^\x00-\x7F]", ""),
            a: CreateObject("roRegex", "à|á|â|ã|ä|å|ā|À|Á|Â|Ã|Ä|Å", ""),
            c: CreateObject("roRegex", "ç|ć|¢|Ç", ""),
            e: CreateObject("roRegex", "è|é|ê|ë|ē|È|É|Ê|Ë", ""),
            i: CreateObject("roRegex", "ì|í|î|ï|ī|Ì|Í|Î|Ï", ""),
            n: CreateObject("roRegex", "ñ|Ñ", ""),
            o: CreateObject("roRegex", "ò|ó|ô|õ|ö|ø|ō|Ò|Ó|Ô|Õ|Ö|Ø", ""),
            u: CreateObject("roRegex", "ù|ú|û|ü|ū|Ù|Ú|Û|Ü", ""),
            y: CreateObject("roRegex", "ý|ÿ|Ý", ""),
            ae: CreateObject("roRegex", "æ|Æ", ""),
            ss: CreateObject("roRegex", "ß", ""),
            space: CreateObject("roRegex", "\s+", ""),
            nonAlnumLine: CreateObject("roRegex", "[^a-z0-9\n]+", ""),
            holidayWord: CreateObject("roRegex", "christmas|xmas|holiday|santa|claus|noel|hanukkah|chanukah|kwanzaa|thanksgiving|halloween", ""),
            holidayFilm: CreateObject("roRegex", "home alone|elf|scrooged|polar express|miracle on 34th street|its a wonderful life|nightmare before christmas", "")
        }
        m.txFamRules = [
            ["kingsman", "kingsman"], ["harrypotter", "harry potter"], ["starwars", "star wars"],
            ["missionimpossible", "mission impossible"], ["fastfurious", "fast furious"],
            ["jurassicpark", "jurassic"], ["jurassicworld", "jurassic"],
            ["lordoftherings", "middle earth"], ["thehobbit", "middle earth"],
            ["spiderman", "spider man"], ["spiderverse", "spider man"], ["darkknight", "batman"],
            ["batman", "batman"], ["xmen", "x men"], ["avengers", "avengers"],
            ["guardiansofthegalaxy", "guardians of the galaxy"]
        ]
    end if
    return m.txRx
end function

' Lowercase and fold the common Latin accents to their base letter.
function txFold(value as string) as string
    s = LCase(value)
    rx = txRx()
    ' Only pay for the accent passes when the text holds a non-ASCII byte.
    if not rx.nonAscii.IsMatch(s) then return s
    for each letter in ["a", "c", "e", "i", "n", "o", "u", "y"]
        s = rx[letter].ReplaceAll(s, letter)
    end for
    s = rx.ae.ReplaceAll(s, "ae")
    s = rx.ss.ReplaceAll(s, "ss")
    return s
end function

' BrowseSemantics normalizedText: folded, lowercased, every run of
' non-alphanumerics one space, trimmed.
function normText(value as dynamic) as string
    if value = invalid then return ""
    s = txFold(value)
    s = txRx().nonAlnum.ReplaceAll(s, " ")
    return s.Trim()
end function

' normText over every string of `values` with one pass of each regex: the
' strings are joined by line breaks, which the folding keeps, and split again.
function normList(values as dynamic) as object
    out = []
    if values = invalid or values.Count() = 0 then return out
    s = txFold(values.Join(Chr(10)))
    s = txRx().nonAlnumLine.ReplaceAll(s, " ")
    for each part in s.Split(Chr(10))
        out.Push(part.Trim())
    end for
    return out
end function

function txTokens(normalized as string) as object
    out = []
    if normalized = "" then return out
    for each t in normalized.Split(" ")
        if t <> "" then out.Push(t)
    end for
    return out
end function

' BrowseSemantics franchiseKey: the compact franchise rules, then a leading
' token of five or more letters, then the first two meaningful tokens. Empty
' when the title has no family of its own.
function franchiseKey(title as dynamic) as string
    return franchiseKeyOf(normText(title))
end function

' franchiseKey of a title already through normText.
function franchiseKeyOf(normalizedTitle as string) as string
    tokens = txTokens(normalizedTitle)
    if tokens.Count() = 0 then return ""
    compact = tokens.Join("")
    txRx()
    for each rule in m.txFamRules
        if compact.Instr(rule[0]) >= 0 then return rule[1]
    end for
    meaningful = []
    for each t in tokens
        if t <> "a" and t <> "an" and t <> "the" then meaningful.Push(t)
    end for
    if meaningful.Count() = 0 then return ""
    if Len(meaningful[0]) >= 5 then return meaningful[0]
    if meaningful.Count() >= 2 then return meaningful[0] + " " + meaningful[1]
    return ""
end function

' Zero-padded decimal of a non-negative integer.
function txPad(n as dynamic, width as integer) as string
    if n < 0 then n = 0
    s = Int(n).toStr()
    while Len(s) < width
        s = "0" + s
    end while
    return s
end function

' The browse order (franchise family, then year with an unknown year last,
' then title) as one string that sorts byte-wise. Chr(1) keeps a family that is
' a prefix of another before it.
function browseKey(title as string, year as integer, franchise as string) as string
    return browseKeyOf(normText(title), title, year, franchise)
end function

function browseKeyOf(normalizedTitle as string, title as string, year as integer, franchise as string) as string
    family = franchise
    if family = "" then family = normalizedTitle
    y = year
    if y <= 0 or y > 9999 then y = 9999
    return family + Chr(1) + txPad(y, 4) + Chr(1) + LCase(title)
end function

' A descending numeric sort key: higher values sort first. `value` is scaled
' to thousandths; the key stays positive for values up to a million.
function txDesc(value as dynamic) as string
    v = Int(value * 1000)
    return txPad(1000000000 - v, 10)
end function

function txAsc(value as dynamic) as string
    return txPad(Int(value) + 1000000000, 10)
end function

' Sorts `items` (an array of AAs) by the string each one carries in `field`,
' with the item's incoming position as the last tie-break, so the result is
' the same in every runtime. Returns a new array.
function txSorted(items as object, field as string) as object
    keyed = []
    i = 0
    for each it in items
        keyed.Push({ k: it[field] + Chr(2) + txPad(i, 7), v: it })
        i = i + 1
    end for
    keyed.SortBy("k")
    out = []
    for each e in keyed
        out.Push(e.v)
    end for
    return out
end function

' 32-bit FNV-1a over the string's bytes.
function stableHash(value as string) as dynamic
    ba = CreateObject("roByteArray")
    ba.FromAsciiString(value)
    h& = 2166136261&
    for i = 0 to ba.Count() - 1
        b& = ba[i]
        h& = (h& or b&) - (h& and b&)
        h& = (h& * 16777619&) and &hFFFFFFFF&
    end for
    return h&
end function

' StableRandom deterministicUnitInterval: a value in (0, 1) fixed by the text.
function stableUnit(value as string) as double
    h& = stableHash(value)
    r& = h& mod 1000000&
    return (CDbl(r&) + 1#) / 1000001#
end function

' Integer to base 36 and back, for the compact watch records.
function b36(n as dynamic) as string
    if n <= 0 then return "0"
    return LCase(StrI(Int(n), 36))
end function

function unb36(s as string) as integer
    if s = "" then return 0
    return Val(s, 36)
end function

' Holiday score (BrowseSemantics holidayScore): 100 for a holiday word in the
' title, the overview or the genres; 86 for a named holiday film; else 0.
function holidayScore(title as string, overview as string, genres as object) as integer
    t = normText(title)
    hay = t + " " + normText(overview)
    for each g in genres
        hay = hay + " " + normText(g)
    end for
    return holidayScoreOf(t, hay)
end function

' holidayScore over the normalized title and the normalized title, overview
' and genres (a word anywhere in the haystack, a named film in the title).
function holidayScoreOf(normalizedTitle as string, hay as string) as integer
    rx = txRx()
    if rx.holidayWord.IsMatch(hay) then return 100
    if rx.holidayFilm.IsMatch(normalizedTitle) then return 86
    return 0
end function

' "1h 52m" / "47m" from whole seconds; empty when unknown.
function runtimeLabel(seconds as dynamic) as string
    if seconds = invalid or seconds <= 0 then return ""
    total = Int(seconds / 60)
    if total >= 60 then return (total \ 60).toStr() + "h " + (total mod 60).toStr() + "m"
    return total.toStr() + "m"
end function

function txJoin(parts as object, sep as string) as string
    out = ""
    for each p in parts
        if p <> invalid and p <> "" then
            if out <> "" then out = out + sep
            out = out + p
        end if
    end for
    return out
end function
