' The single-viewer watch state kept before profiles: registry section
' "marquee", one key per title id, value "pos|dur|watched|touchedEpoch"
' (integers, watched 0/1), plus "marqueeflags" kidsmode. It is read through a
' store object (regStore in Registry.brs, or a fake in tests).
'
' Two steps carry it forward, in this order:
'  1. CatalogTask re-keys it from the USB build's path ids to the path-free
'     catalog ids (legacyRekey), from the USB build's catalog cache and then
'     from every scan, before it publishes a catalog.
'  2. The scene, once the first catalog is here, moves it into the first adult
'     profile and removes the section (profOpen in Profiles.brs).

function legacyParse(raw as dynamic) as dynamic
    if raw = invalid or raw = "" then return invalid
    parts = raw.Split("|")
    if parts.Count() < 4 then return invalid
    return { p: Val(parts[0]), d: Val(parts[1]), w: Val(parts[2]), t: Val(parts[3]) }
end function

' Every record in the section, as watch values ({ p, d, w, t }).
function legacyWatch(store as object) as object
    ws = {}
    for each key in store.keys()
        v = legacyParse(store.read(key))
        if v <> invalid then
            if v.w = 1 then v.p = 0
            ws[key] = v
        end if
    end for
    return ws
end function

' Re-keys records saved under old ids (aliases: old id -> current id). When
' both exist the more recently touched one wins. Returns the records moved.
function legacyRekey(store as object, aliases as object) as integer
    moved = 0
    for each key in store.keys()
        if aliases.DoesExist(key) and aliases[key] <> key then
            newId = aliases[key]
            raw = store.read(key)
            old = legacyParse(raw)
            cur = legacyParse(store.read(newId))
            if old <> invalid and (cur = invalid or old.t > cur.t) then store.write(newId, raw)
            store.remove(key)
            moved = moved + 1
        end if
    end for
    if moved > 0 then store.flush()
    return moved
end function
