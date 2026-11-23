' Profiles: who is watching, each with its own watch progress, kept in the
' registry. The registry is reached through a store object so tests can hand
' in a fake: { read(key) -> string or invalid, write(key, value), remove(key),
' keys() -> array, flush() } per section (see regStore in Registry.brs).
'
' Sections: "mq-profiles" holds "list" (JSON [{ id, name, mat }]) and
' "active"; "mq-watch" holds one compact watch string per profile id.
' The older single-viewer state (section "marquee" with one key per title,
' and "marqueeflags" kidsmode) moves into the first adult profile and the
' Kids switch once, and the old keys are removed.

function PROFILE_MAX() as dynamic
    return 5
end function
' Characters every profile's watch strings may use together; the registry
' holds about 16 KB for the whole channel.
function WATCH_TOTAL_BUDGET() as dynamic
    return 12000
end function

function profDefaults() as object
    return [{ id: "a", name: "Main", mat: 3 }, { id: "b", name: "Kids", mat: 0 }]
end function

function profLoad(profStore as object) as object
    raw = profStore.read("list")
    list = invalid
    if raw <> invalid and raw <> "" then list = ParseJson(raw)
    if list = invalid or type(list) <> "roArray" or list.Count() = 0 then list = invalid
    active = profStore.read("active")
    if active = invalid then active = ""
    return { list: list, active: active }
end function

sub profSave(profStore as object, list as object, active as string)
    profStore.write("list", FormatJson(list))
    profStore.write("active", active)
    profStore.flush()
end sub

function profFind(list as object, id as string) as dynamic
    for each p in list
        if p.id = id then return p
    end for
    return invalid
end function

function profFirstAdult(list as object) as dynamic
    for each p in list
        if p.mat >= 3 then return p
    end for
    return list[0]
end function

function profFirstKids(list as object) as dynamic
    for each p in list
        if p.mat = 0 then return p
    end for
    return invalid
end function

' Reads the old per-title records ("pos|dur|watched|touched").
function profLegacyWatch(legacy as object) as object
    ws = {}
    for each key in legacy.keys()
        raw = legacy.read(key)
        if raw <> invalid then
            parts = raw.Split("|")
            if parts.Count() >= 4 then
                v = { p: Val(parts[0]), d: Val(parts[1]), w: Val(parts[2]), t: Val(parts[3]) }
                if v.w = 1 then v.p = 0
                ws[key] = v
            end if
        end if
    end for
    return ws
end function

' Opens the profiles, making the defaults and moving the old single-viewer
' state across the first time. Returns { list, active } (active "" when the
' picker has not been answered yet on this TV).
function profOpen(profStore as object, watchStore as object, legacy as object, legacyFlags as object, lib as dynamic) as object
    state = profLoad(profStore)
    if state.list <> invalid then return state
    list = profDefaults()
    active = ""
    ' Read the old state, then free its registry space before the new form
    ' is written: both at once could pass the registry's limit.
    oldWs = profLegacyWatch(legacy)
    kids = legacyFlags.read("kidsmode")
    for each key in legacy.keys()
        legacy.remove(key)
    end for
    legacy.flush()
    if kids <> invalid then
        legacyFlags.remove("kidsmode")
        legacyFlags.flush()
    end if
    if oldWs.Count() > 0 then
        adult = profFirstAdult(list)
        watchStore.write(adult.id, wsEncodeWithin(oldWs, lib, WATCH_TOTAL_BUDGET()))
        watchStore.flush()
        active = adult.id
    end if
    if kids = "1" then active = profFirstKids(list).id
    if kids <> invalid and active = "" then active = profFirstAdult(list).id
    profSave(profStore, list, active)
    return { list: list, active: active }
end function

function profAdd(profStore as object, state as object, name as string, mat as integer) as dynamic
    if state.list.Count() >= PROFILE_MAX() then return invalid
    used = {}
    for each p in state.list
        used[p.id] = true
    end for
    id = ""
    for each c in ["a", "b", "c", "d", "e", "f", "g", "h"]
        if not used.DoesExist(c) then
            id = c
            exit for
        end if
    end for
    p = { id: id, name: name, mat: mat }
    state.list.Push(p)
    profSave(profStore, state.list, state.active)
    return p
end function

' Deleting a profile removes its watch progress. The last profile stays.
function profDelete(profStore as object, watchStore as object, state as object, id as string) as boolean
    if state.list.Count() <= 1 then return false
    kept = []
    for each p in state.list
        if p.id <> id then kept.Push(p)
    end for
    if kept.Count() = state.list.Count() then return false
    state.list = kept
    if state.active = id then state.active = ""
    profSave(profStore, state.list, state.active)
    watchStore.remove(id)
    watchStore.flush()
    return true
end function

sub profSetActive(profStore as object, state as object, id as string)
    state.active = id
    profStore.write("active", id)
    profStore.flush()
end sub

function profLoadWatch(watchStore as object, id as string, lib as dynamic) as object
    return wsDecode(watchStore.read(id), lib)
end function

' Writes one profile's progress within its share of the registry: what the
' other profiles leave, and never less than an equal share. When that puts
' all profiles together over the budget, the profiles above their equal share
' are shrunk to it, largest first.
function profSaveWatch(watchStore as object, state as object, id as string, ws as object, lib as dynamic, flush as boolean) as string
    sizes = {}
    others = 0
    for each p in state.list
        if p.id <> id then
            raw = watchStore.read(p.id)
            sizes[p.id] = 0
            if raw <> invalid then sizes[p.id] = Len(raw)
            others = others + sizes[p.id]
        end if
    end for
    budget = WATCH_TOTAL_BUDGET() - others
    share = WATCH_TOTAL_BUDGET() \ state.list.Count()
    if budget < share then budget = share
    text = wsEncodeWithin(ws, lib, budget)
    watchStore.write(id, text)
    total = others + Len(text)
    while total > WATCH_TOTAL_BUDGET()
        largest = ""
        for each pid in sizes
            if sizes[pid] > share and (largest = "" or sizes[pid] > sizes[largest]) then largest = pid
        end for
        if largest = "" then exit while
        shrunk = wsEncodeWithin(wsDecode(watchStore.read(largest), lib), lib, share)
        watchStore.write(largest, shrunk)
        total = total - sizes[largest] + Len(shrunk)
        sizes[largest] = 0
    end while
    if flush then watchStore.flush()
    return text
end function
