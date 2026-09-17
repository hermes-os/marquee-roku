' Watch-state registry helpers. Section "marquee", one key per item id.
' Value format: pos|dur|watched|touchedEpoch  (all integers, watched 0/1)
' Registry space is ~16KB; wsPrune keeps the section bounded.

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

' Keep at most maxN entries; drop the least recently touched.
sub wsPrune(maxN as integer)
    sec = wsSection()
    keys = sec.GetKeyList()
    if keys.Count() <= maxN then return
    entries = []
    for each key in keys
        v = wsParse(sec.Read(key))
        t = 0
        if v <> invalid then t = v.t
        entries.Push({ id: key, t: t })
    end for
    entries.SortBy("t")
    dropN = entries.Count() - maxN
    for i = 0 to dropN - 1
        sec.Delete(entries[i].id)
    end for
    sec.Flush()
end sub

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
