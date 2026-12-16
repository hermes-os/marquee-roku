' Watch progress: the desktop player's rules for what a position means, and
' the compact form one profile's progress takes in the registry.
'
' Rules (PlayerController.cpp):
'  - Watched at nine tenths, or inside the last five minutes of a title longer
'    than five minutes.
'  - A resume point only from 120 s in, and never for a title under five
'    minutes. A position that is neither writes nothing, so a stop before
'    120 s keeps an older point. No expiry.

function WS_CREDITS_S() as dynamic
    return 300
end function
function WS_MIN_RESUME_S() as dynamic
    return 120
end function
function WS_MIN_RESUMABLE_LENGTH_S() as dynamic
    return 300
end function

function wsWatchedToTheEnd(p as integer, d as integer) as boolean
    if d <= 0 then return false
    if p * 10 >= d * 9 then return true
    return d > WS_CREDITS_S() and d - p <= WS_CREDITS_S()
end function

function wsIsResumePoint(p as integer, d as integer) as boolean
    shortTitle = d > 0 and d < WS_MIN_RESUMABLE_LENGTH_S()
    return p >= WS_MIN_RESUME_S() and not shortTitle
end function

' Records a position the player reported. Returns true when `ws` changed.
function wsRecord(ws as object, id as string, p as integer, d as integer, now as integer) as boolean
    if id = "" or p <= 0 then return false
    completed = wsWatchedToTheEnd(p, d)
    nearlyAll = d > 0 and p * 10 >= d * 9
    if not wsIsResumePoint(p, d) and not (completed and nearlyAll) then return false
    if completed then
        ws[id] = { p: 0, d: d, w: 1, t: now }
    else
        ws[id] = { p: p, d: d, w: 0, t: now }
    end if
    return true
end function

' The film played to its end (the player said so).
sub wsFinished(ws as object, id as string, d as integer, now as integer)
    ws[id] = { p: 0, d: d, w: 1, t: now }
end sub

' Play from the beginning: the resume point goes back to the start.
sub wsRestart(ws as object, id as string)
    v = ws[id]
    if v <> invalid and v.w <> 1 then v.p = 0
end sub

sub wsMarkWatched(ws as object, id as string, now as integer)
    d = 0
    if ws[id] <> invalid then d = ws[id].d
    ws[id] = { p: 0, d: d, w: 1, t: now }
end sub

' Not watched and no resume point, kept as a record with the time it was
' cleared: a /api/v1 server's older watched mark must not bring it back, and
' the server learns of it with the next push. Rows read it as untouched.
sub wsMarkUnwatched(ws as object, id as string, now as integer)
    d = 0
    if ws[id] <> invalid then d = ws[id].d
    ws[id] = { p: 0, d: d, w: 0, t: now }
end sub

' Where a title starts: its resume point, or the beginning.
function wsResumeAt(ws as object, id as string) as integer
    if wsHasProgress(ws, id) then return ws[id].p
    return 0
end function

' ---------- compact registry form ----------
'
' One string per profile:  records "|" season bitmaps
'   record:  id ":" pos "." len "." minute    (base 36; pos "w" = watched)
'   bitmap:  showId "=" season "." hexbits ("," more seasons) (";" more shows)
' A watched episode that is not its show's newest watched record is folded
' into the show's bitmap: the bitmap keeps that it was watched, and only the
' newest records carry the times Home's rows read.

function wsEncodeRecord(id as string, v as object) as string
    if v.w = 1 then
        posText = "w"
    else
        posText = b36(v.p)
    end if
    s = id + ":" + posText
    if v.d > 0 or v.t > 0 then s = s + "." + b36(v.d)
    if v.t > 0 then s = s + "." + b36(v.t \ 60)
    return s
end function

sub wsDecodeRecord(text as string, ws as object)
    colon = text.Instr(":")
    if colon <= 0 then return
    id = Left(text, colon)
    parts = Mid(text, colon + 2).Split(".")
    v = { p: 0, d: 0, w: 0, t: 0 }
    if parts[0] = "w" then
        v.w = 1
    else
        v.p = unb36(parts[0])
    end if
    if parts.Count() > 1 then v.d = unb36(parts[1])
    if parts.Count() > 2 then v.t = unb36(parts[2]) * 60
    ws[id] = v
end sub

' Episode facts the bitmaps need: lib.byId gives an episode's show, season
' and number, and a show's episode ids.
function wsEncode(ws as object, lib as dynamic) as string
    newestWatched = {}
    if lib <> invalid then
        for each id in ws
            v = ws[id]
            it = lib.byId[id]
            if v.w = 1 and it <> invalid and it.k = "e" then
                cur = newestWatched[it.showId]
                if cur = invalid or v.t > ws[cur].t or (v.t = ws[cur].t and id > cur) then newestWatched[it.showId] = id
            end if
        end for
    end if
    records = []
    bits = {}
    for each id in ws
        v = ws[id]
        it = invalid
        if lib <> invalid then it = lib.byId[id]
        if v.w = 1 and it <> invalid and it.k = "e" and newestWatched[it.showId] <> id then
            if bits[it.showId] = invalid then bits[it.showId] = {}
            sb = bits[it.showId]
            key = it.s.toStr()
            if sb[key] = invalid then sb[key] = []
            sb[key].Push(it.e)
        else
            records.Push(wsEncodeRecord(id, v))
        end if
    end for
    records.Sort()
    shows = []
    for each showId in bits
        seasons = []
        for each sn in bits[showId]
            seasons.Push(sn + "." + wsBitsHex(bits[showId][sn]))
        end for
        seasons.Sort()
        shows.Push(showId + "=" + seasons.Join(","))
    end for
    shows.Sort()
    return records.Join(";") + "|" + shows.Join(";")
end function

function wsDecode(text as dynamic, lib as dynamic) as object
    ws = {}
    if text = invalid or text = "" then return ws
    halves = text.Split("|")
    if halves[0] <> "" then
        for each r in halves[0].Split(";")
            if r <> "" then wsDecodeRecord(r, ws)
        end for
    end if
    if halves.Count() > 1 and halves[1] <> "" and lib <> invalid then
        for each entry in halves[1].Split(";")
            eq = entry.Instr("=")
            if eq > 0 then
                show = lib.byId[Left(entry, eq)]
                if show <> invalid and show.k = "s" then
                    marked = {}
                    for each part in Mid(entry, eq + 2).Split(",")
                        dot = part.Instr(".")
                        if dot > 0 then
                            sn = Left(part, dot)
                            for each e in wsHexBits(Mid(part, dot + 2))
                                marked[sn + "x" + e.toStr()] = true
                            end for
                        end if
                    end for
                    for each epId in show.eps
                        ep = lib.byId[epId]
                        if marked.DoesExist(ep.s.toStr() + "x" + ep.e.toStr()) and ws[epId] = invalid then
                            ws[epId] = { p: 0, d: 0, w: 1, t: 0 }
                        end if
                    end for
                end if
            end if
        end for
    end if
    return ws
end function

' Episode numbers -> hex digits, lowest numbers first, four per digit.
function wsBitsHex(numbers as object) as string
    top = 0
    for each n in numbers
        if n > top then top = n
    end for
    nibbles = []
    for i = 0 to top \ 4
        nibbles.Push(0)
    end for
    for each n in numbers
        if n >= 0 then nibbles[n \ 4] = nibbles[n \ 4] or (1 << (n mod 4))
    end for
    out = ""
    for each v in nibbles
        out = out + LCase(StrI(v, 16))
    end for
    return out
end function

function wsHexBits(hex as string) as object
    out = []
    for i = 0 to Len(hex) - 1
        v = Val(Mid(hex, i + 1, 1), 16)
        for b = 0 to 3
            if (v and (1 << b)) <> 0 then out.Push(i * 4 + b)
        end for
    end for
    return out
end function

' Shrinks `ws` until its encoded form fits `budget` characters, in the order
' that loses least: first the times and lengths of movies watched long ago
' (they leave Recently Watched), then resume points idle for a year (they have
' left Continue Watching), then whatever was played longest ago. Returns the
' encoded string.
function wsEncodeWithin(ws as object, lib as dynamic, budget as integer) as string
    text = wsEncode(ws, lib)
    size = Len(text)
    if size <= budget then return text
    ' Oldest first. Episodes are left to the bitmaps, which already hold them
    ' at a few bits each; only titles with whole records are trimmed.
    entries = []
    newest = 0
    for each id in ws
        it = invalid
        if lib <> invalid then it = lib.byId[id]
        t = ws[id].t
        if t > newest then newest = t
        if it = invalid or it.k <> "e" or ws[id].w <> 1 then entries.Push({ id: id, t: t, k: txPad(t, 11) + id })
    end for
    entries.SortBy("k")
    ' 1. Watched titles lose their time and length, oldest first.
    for each e in entries
        if size <= budget then exit for
        v = ws[e.id]
        it = invalid
        if lib <> invalid then it = lib.byId[e.id]
        if v.w = 1 and (v.t > 0 or v.d > 0) and (it = invalid or it.k <> "e") then
            before = Len(wsEncodeRecord(e.id, v))
            v.t = 0
            v.d = 0
            size = size - (before - Len(wsEncodeRecord(e.id, v)))
        end if
    end for
    ' 2. Resume points a year older than the newest play go, oldest first.
    for each e in entries
        if size <= budget then exit for
        v = ws[e.id]
        if v <> invalid and v.w <> 1 and e.t <= newest - 365 * 86400 then
            size = size - Len(wsEncodeRecord(e.id, v)) - 1
            ws.Delete(e.id)
        end if
    end for
    ' 3. Then whatever was played longest ago.
    for each e in entries
        if size <= budget then exit for
        v = ws[e.id]
        if v <> invalid then
            size = size - Len(wsEncodeRecord(e.id, v)) - 1
            ws.Delete(e.id)
        end if
    end for
    return wsEncode(ws, lib)
end function
