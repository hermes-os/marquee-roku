' Watch-state registry helpers. Section "marquee", one key per catalog id.
' Value format: pos|dur|watched|touchedEpoch  (all integers, watched 0/1)
' The channel's whole registry is ~16 KB; wsPrune keeps this section within
' wsBudget() bytes so a 1,000+ episode library can never fill it.

function wsBudget() as integer
    return 11000
end function

function wsSection() as object
    return CreateObject("roRegistrySection", "marquee")
end function

function wsLoadAll() as object
    sec = wsSection()
    out = {}
    for each key in sec.GetKeyList()
        v = wsParse(sec.Read(key))
        if v <> invalid then out[key] = v
    end for
    return out
end function

function wsParse(raw as dynamic) as dynamic
    if raw = invalid or raw = "" then return invalid
    parts = raw.Split("|")
    if parts.Count() < 4 then return invalid
    return { p: Val(parts[0]), d: Val(parts[1]), w: Val(parts[2]), t: Val(parts[3]) }
end function

sub wsStore(id as string, p as integer, d as integer, w as integer)
    now = CreateObject("roDateTime").AsSeconds()
    sec = wsSection()
    sec.Write(id, p.toStr() + "|" + d.toStr() + "|" + w.toStr() + "|" + now.toStr())
    sec.Flush()
end sub

sub wsDelete(id as string)
    sec = wsSection()
    sec.Delete(id)
    sec.Flush()
end sub

' Bytes the section uses: keys plus values, as the registry counts them.
function wsBytes() as integer
    sec = wsSection()
    total = 0
    for each key in sec.GetKeyList()
        total = total + Len(key) + Len(sec.Read(key))
    end for
    return total
end function

' Drop the least recently touched entries until the section fits the budget.
sub wsPrune(budget as integer)
    sec = wsSection()
    entries = []
    total = 0
    for each key in sec.GetKeyList()
        raw = sec.Read(key)
        v = wsParse(raw)
        t = 0
        if v <> invalid then t = v.t
        size = Len(key) + Len(raw)
        total = total + size
        entries.Push({ id: key, t: t, size: size })
    end for
    if total <= budget then return
    entries.SortBy("t")
    for each e in entries
        if total <= budget then exit for
        sec.Delete(e.id)
        total = total - e.size
    end for
    sec.Flush()
end sub

' Re-key watch state saved under old ids (aliases: old id -> current id).
' When both exist the more recently touched entry wins. Returns entries moved.
function wsMigrate(aliases as object) as integer
    sec = wsSection()
    moved = 0
    for each key in sec.GetKeyList()
        if aliases.DoesExist(key) and aliases[key] <> key then
            newId = aliases[key]
            raw = sec.Read(key)
            old = wsParse(raw)
            cur = invalid
            if sec.Exists(newId) then cur = wsParse(sec.Read(newId))
            if old <> invalid and (cur = invalid or old.t > cur.t) then sec.Write(newId, raw)
            sec.Delete(key)
            moved = moved + 1
        end if
    end for
    if moved > 0 then sec.Flush()
    return moved
end function

function wsFlagGet(name as string) as string
    sec = CreateObject("roRegistrySection", "marqueeflags")
    if sec.Exists(name) then return sec.Read(name)
    return ""
end function

sub wsFlagSet(name as string, value as string)
    sec = CreateObject("roRegistrySection", "marqueeflags")
    sec.Write(name, value)
    sec.Flush()
end sub
