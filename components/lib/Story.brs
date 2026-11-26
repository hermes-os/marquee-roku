' Interactive films: Black Mirror: Bandersnatch played the way Netflix runs
' it, from a story map (data/bandersnatch.json, built by
' tools/gen_story_map.py from the MIT-licensed BandersnatchInteractive map).
' The film is one all-segments master; the map says where each segment sits
' in it, which moments each holds (choice points, state impressions, the
' credits' exit) and which segment comes next. Plain rules over plain state,
' no SceneGraph: the player (scene/StoryUi.brs) feeds in the film's clock.
'
' The behavior follows the reference web player (BandersnatchInteractive's
' scripts.js), which follows Netflix:
'  - A moment starts when playback reaches its start: a state impression sets
'    variables when its condition holds; a choice point opens with its
'    default picked; an action (exitToPostPlay) ends the film.
'  - At the end of a segment the next one is the picked choice's segment, or
'    its segment group resolved; else the segment's own group; else its
'    default next. A choice's own state is set after its group resolved.
'  - A segment group is its first entry whose precondition holds.
'  - A choice point that ends before its segment does (the 'NO' a moment
'    before the real question) closes and leaves nothing picked.
'  - A pick on an ending's screen ("go back", "exit to credits") jumps at
'    once; any other pick waits for the end of its segment.
'
' A story: { seg, vars, at, choice, pick, picked, played }
'   seg     the segment playing
'   vars    the persistent state: Netflix's p_* variables
'   at      how far into the master the moments are processed, ms
'   choice  the open choice point (index into the segment's moments) or -1
'   pick    the choice that will be taken: the default until a pick
'   picked  the viewer picked
'   played  seconds of the story watched this time through

' ---------- the map ----------

function storyMapLoad(path as string) as dynamic
    ' The scene's render thread may not create roFileSystem; a missing file
    ' reads as "", which ParseJson turns into invalid.
    text = ReadAsciiFile(path)
    if text = "" then return invalid
    map = ParseJson(text)
    if map = invalid or map.segs = invalid or map.moments = invalid then return invalid
    return map
end function

' The film by its library title and year (the length decides at play time).
function storyMatches(map as dynamic, title as dynamic, year as dynamic) as boolean
    if map = invalid or title = invalid or year = invalid then return false
    if year <> map.match.year then return false
    nt = normText(title)
    for each t in map.match.titles
        if nt = t then return true
    end for
    return false
end function

' The file is the all-segments master: its length, in seconds, within the
' tolerance. A single-path cut of the same film is not.
function storyIsMaster(map as dynamic, durationSecs as dynamic) as boolean
    if map = invalid or durationSecs = invalid or durationSecs <= 0 then return false
    return Abs(durationSecs - map.match.duration) <= map.match.tolerance
end function

' ---------- the story ----------

function storyNew(map as object) as object
    st = { seg: "", vars: storyDefaultVars(map), at: 0, choice: -1, pick: -1, picked: false, played: 0 }
    storyEnter(map, st, map.initial)
    return st
end function

function storyDefaultVars(map as object) as object
    vars = {}
    for each pair in map.vars
        vars[pair[0]] = pair[1]
    end for
    return vars
end function

sub storyEnter(map as object, st as object, segId as string)
    st.seg = segId
    st.at = map.segs[segId].s - 1
    st.choice = -1
    st.pick = -1
    st.picked = false
end sub

function storySeg(map as object, st as object) as object
    return map.segs[st.seg]
end function

function storyMoments(map as object, segId as string) as object
    list = map.moments[segId]
    if list = invalid then return []
    return list
end function

' The open choice point's moment, or invalid.
function storyOpenChoice(map as object, st as object) as dynamic
    if st.choice < 0 then return invalid
    return storyMoments(map, st.seg)[st.choice]
end function

' Plays the segment up to `ms` (on the master): the moments that start on the
' way start, a choice point that ends before its segment closes. Returns the
' events, in order: { kind: "choice", index }, { kind: "choiceEnd", index },
' { kind: "action", action }. The segment's own end is storyAdvance's.
function storyTick(map as object, st as object, ms as integer) as object
    events = []
    seg = map.segs[st.seg]
    if ms >= seg.e then ms = seg.e - 1
    if ms <= st.at then return events
    list = storyMoments(map, st.seg)
    for i = 0 to list.Count() - 1
        mo = list[i]
        if mo.s > st.at and mo.s <= ms then
            if mo.when = invalid or storyEval(map, st.vars, mo.when) then
                if mo.set <> invalid then storyApply(st.vars, mo.set)
                if mo.k = "c" then
                    st.choice = i
                    st.pick = mo.d
                    st.picked = false
                    events.Push({ kind: "choice", index: i })
                else if mo.k = "a" then
                    events.Push({ kind: "action", action: mo.a })
                end if
            end if
        end if
        if mo.k = "c" and st.choice = i and mo.e < seg.e and mo.e > st.at and mo.e <= ms then
            st.choice = -1
            st.pick = -1
            st.picked = false
            events.Push({ kind: "choiceEnd", index: i })
        end if
    end for
    st.at = ms
    return events
end function

' The viewer picks choice `index` of the open choice point. Returns "now" when
' the film jumps at once (an ending's screen), "later" when the pick waits for
' the end of the segment, "" when there is nothing to pick.
function storyPick(map as object, st as object, index as integer) as string
    mo = storyOpenChoice(map, st)
    if mo = invalid or index < 0 or index >= mo.ch.Count() then return ""
    st.pick = index
    st.picked = true
    if mo.now then return "now"
    return "later"
end function

' The choices show from the choice point's uiDisplay to its uiHide, with a
' countdown over that time; when it runs out the pick stands (the default
' unless the viewer picked) and the segment plays out to its end.
' Returns { visible, left: 1..0 of the bar, secs: whole seconds left }.
function storyCountdown(mo as object, ms as integer) as object
    if ms < mo.show or ms >= mo.hide then return { visible: false, left: 0, secs: 0 }
    remaining = mo.hide - ms
    secs = remaining \ 1000
    if secs * 1000 < remaining then secs = secs + 1
    return { visible: true, left: remaining / (mo.hide - mo.show), secs: secs }
end function

' The choice a code entry makes: the success choice for the right digits,
' else the fail choice.
function storyCodeChoice(mo as object, digits as string) as integer
    if digits = mo.code then return mo.ok
    return mo.fail
end function

' The segment after the current one ("" at the film's end). Sets the picked
' choice's state.
function storyNext(map as object, st as object) as string
    nxt = ""
    mo = storyOpenChoice(map, st)
    if mo <> invalid and st.pick >= 0 then
        c = mo.ch[st.pick]
        if c.seg <> invalid then
            nxt = c.seg
        else if c.g <> invalid then
            nxt = storyGroup(map, st.vars, c.g)
        end if
        if c.set <> invalid then storyApply(st.vars, c.set)
    end if
    if nxt = "" and map.groups.DoesExist(st.seg) then nxt = storyGroup(map, st.vars, st.seg)
    if nxt = "" then nxt = map.segs[st.seg].n
    if nxt <> "" and map.segs[nxt] = invalid then nxt = ""
    return nxt
end function

' Moves the story on to the next segment. Returns invalid at the film's end,
' else { seg, from: where the master stands (ms), to: where the segment
' starts, jump: true when the master must seek there }.
function storyAdvance(map as object, st as object) as dynamic
    from = map.segs[st.seg].e
    nxt = storyNext(map, st)
    if nxt = "" then return invalid
    storyEnter(map, st, nxt)
    target = map.segs[nxt].s
    return { seg: nxt, from: from, to: target, jump: target <> from }
end function

' The first entry of segment group `name` whose precondition holds, "" when
' none does.
function storyGroup(map as object, vars as object, name as string) as string
    entries = map.groups[name]
    if entries = invalid then return ""
    ' An index loop: a nested group may be walked while this one is.
    for i = 0 to entries.Count() - 1
        v = entries[i]
        if storyIsStr(v) then
            if storyCheck(map, vars, v) then return v
        else if v.when = invalid or storyCheck(map, vars, v.when) then
            if v.g <> invalid then return storyGroup(map, vars, v.g)
            if v.seg <> invalid then return v.seg
        end if
    end for
    return ""
end function

sub storyApply(vars as object, setVars as object)
    for each k in setVars
        vars[k] = setVars[k]
    end for
end sub

' ---------- preconditions ----------

' A named precondition; one the map does not name holds.
function storyCheck(map as object, vars as object, id as string) as boolean
    cond = map.pre[id]
    if cond = invalid then return true
    return storyEval(map, vars, cond)
end function

function storyEval(map as object, vars as object, cond as dynamic) as boolean
    return storyTruth(storyValue(map, vars, cond))
end function

' Netflix's condition form: ["persistentState", name], ["not", c],
' ["and", c...], ["or", c...], ["eql", a, b], or a literal.
function storyValue(map as object, vars as object, cond as dynamic) as dynamic
    if type(cond) <> "roArray" then return cond
    op = cond[0]
    if op = "persistentState" then return vars[cond[1]]
    if op = "not" then return not storyEval(map, vars, cond[1])
    if op = "and" then
        for i = 1 to cond.Count() - 1
            if not storyEval(map, vars, cond[i]) then return false
        end for
        return true
    end if
    if op = "or" then
        for i = 1 to cond.Count() - 1
            if storyEval(map, vars, cond[i]) then return true
        end for
        return false
    end if
    if op = "eql" then return storySame(storyValue(map, vars, cond[1]), storyValue(map, vars, cond[2]))
    ' The reference player lets a form it does not know pass.
    return true
end function

function storySame(a as dynamic, b as dynamic) as boolean
    if storyIsBool(a) and storyIsBool(b) then return a = b
    if storyIsStr(a) and storyIsStr(b) then return a = b
    return false
end function

function storyTruth(v as dynamic) as boolean
    if v = invalid then return false
    if storyIsBool(v) then return v
    if storyIsStr(v) then return v <> ""
    return v <> 0
end function

function storyIsBool(v as dynamic) as boolean
    return type(v) = "Boolean" or type(v) = "roBoolean"
end function

function storyIsStr(v as dynamic) as boolean
    return type(v) = "String" or type(v) = "roString"
end function

' ---------- seeking inside the story ----------

' Where the viewer may seek to, on the master: back to the start of the
' segment; on to the next moment not yet reached (a choice point or a state
' change is never skipped), not on at all while a choice point counts down
' unanswered, and never past the last second of the segment, where the jump
' to the next one is due.
function storySeekRange(map as object, st as object) as object
    seg = map.segs[st.seg]
    hi = seg.e - 1000
    for each mo in storyMoments(map, st.seg)
        if mo.s > st.at and mo.s < hi then hi = mo.s
    end for
    mo = storyOpenChoice(map, st)
    if mo <> invalid and not st.picked and st.at < mo.hide and st.at < hi then hi = st.at
    if hi < seg.s then hi = seg.s
    return { lo: seg.s, hi: hi }
end function

' The player sought to `ms` inside the segment. Back before a moment's start
' makes it start again when playback gets there: an open choice point that
' starts after `ms` closes (the default comes back with it).
function storySeek(map as object, st as object, ms as integer) as object
    events = []
    if ms > st.at then return events
    mo = storyOpenChoice(map, st)
    if mo <> invalid and mo.s > ms then
        events.Push({ kind: "choiceEnd", index: st.choice })
        st.choice = -1
        st.pick = -1
        st.picked = false
    end if
    st.at = ms - 1
    return events
end function

' ---------- the player's timing ----------
'
' The master is 25 frames a second and every segment starts on a frame (a
' multiple of 40 ms). A jump seeks half a frame past the segment's start, so
' a player that seeks to the keyframe at or before the target lands on the
' segment's first frame, and one that seeks exactly shows that frame too;
' rounding never sends it to the frame before. The jump is made a little
' before the segment's last frame has played out, so no frame of whatever
' follows on the master is shown first.

function STORY_SEEK_PAD_MS() as integer
    return 20
end function

function STORY_LEAD_MS() as integer
    return 120
end function

' The segment's end is close enough to move the story on.
function storyBoundaryDue(map as object, st as object, ms as integer) as boolean
    return map.segs[st.seg].e - ms <= STORY_LEAD_MS()
end function

' Seconds from a position report at `ms` until the move is due, for a timer:
' the reports come a few times a second, the move wants better. -1 when the
' end is more than a second and a half away (a later report arms it) or
' already due.
function storyTimerSecs(map as object, st as object, ms as integer) as dynamic
    remaining = map.segs[st.seg].e - ms - STORY_LEAD_MS()
    if remaining <= 0 or remaining > 1500 then return -1
    return remaining / 1000
end function

' Where the master seeks for a jump, in seconds.
function storySeekSecs(adv as object) as double
    return (adv.to + STORY_SEEK_PAD_MS()) / 1000#
end function

' ---------- the map's films ----------

' The story map a library title may be, before the map itself is read (its
' titles all hold the word); "" for every other title.
function storyMapPathFor(title as dynamic) as string
    if title = invalid then return ""
    if normText(title).Instr("bandersnatch") >= 0 then return "pkg:/data/bandersnatch.json"
    return ""
end function

' ---------- leaving and coming back ----------
'
' A profile's story is one registry value (section "mq-story", key the
' profile id):  "1|" item "|" segment "|" position "|" played "|" variables
' position: ms on the master, base 36; played: seconds, base 36; variables:
' one character each in the map's order, 0/1 for booleans, else the letter.

function storyEncode(map as object, st as object, itemId as string, posMs as integer) as string
    chars = ""
    for each pair in map.vars
        v = st.vars[pair[0]]
        if storyIsBool(v) then
            if v then
                chars = chars + "1"
            else
                chars = chars + "0"
            end if
        else if storyIsStr(v) and Len(v) = 1 then
            chars = chars + v
        else
            chars = chars + storyVarChar(pair[1])
        end if
    end for
    return "1|" + itemId + "|" + st.seg + "|" + b36(posMs) + "|" + b36(st.played) + "|" + chars
end function

function storyVarChar(v as dynamic) as string
    if storyIsBool(v) then
        if v then return "1"
        return "0"
    end if
    return v
end function

' The saved story of `itemId`: { story, posMs }, or invalid (none, another
' film's, or a map that changed under it).
function storyDecode(map as object, text as dynamic, itemId as string) as dynamic
    if text = invalid or text = "" then return invalid
    parts = text.Split("|")
    if parts.Count() <> 6 or parts[0] <> "1" or parts[1] <> itemId then return invalid
    if map.segs[parts[2]] = invalid then return invalid
    chars = parts[5]
    if Len(chars) <> map.vars.Count() then return invalid
    st = { seg: "", vars: {}, at: 0, choice: -1, pick: -1, picked: false, played: unb36(parts[4]) }
    for i = 0 to map.vars.Count() - 1
        pair = map.vars[i]
        ch = Mid(chars, i + 1, 1)
        if storyIsBool(pair[1]) then
            st.vars[pair[0]] = ch = "1"
        else
            st.vars[pair[0]] = ch
        end if
    end for
    storyEnter(map, st, parts[2])
    return { story: st, posMs: unb36(parts[3]) }
end function

' Where a saved story starts again: where it was left, inside its segment;
' left during a choice point, from that choice point's start, so it is asked
' again in full. The moments before that point have had their effect.
function storyResumeMs(map as object, st as object, posMs as integer) as integer
    seg = map.segs[st.seg]
    p = posMs
    if p < seg.s or p >= seg.e then p = seg.s
    for each mo in storyMoments(map, st.seg)
        if mo.k = "c" and mo.s <= p and p < mo.e then p = mo.s
    end for
    st.at = p - 1
    return p
end function

function storyLoadSaved(store as object, profileId as string) as dynamic
    return store.read(profileId)
end function

sub storySave(store as object, profileId as string, text as string)
    store.write(profileId, text)
    store.flush()
end sub

sub storyForget(store as object, profileId as string)
    if store.read(profileId) <> invalid then
        store.remove(profileId)
        store.flush()
    end if
end sub

' ---------- progress ----------

' What the story's progress shows against the film's nominal length: the
' time watched this time through, held under the length until an ending's
' credits mark the film watched.
function storyProgressSecs(map as object, st as object) as integer
    p = Int(st.played)
    if p > map.runtime - 60 then p = map.runtime - 60
    if p < 0 then p = 0
    return p
end function

' ---------- a whole path, for the tests ----------

' Plays the story from the start the way the player does, moment by moment,
' taking `picks` ([[choice point id, label], ...], in order; a code entry's
' label is the digits) when their choice point opens and the defaults
' elsewhere. Returns { path, end: "exitToPostPlay" | "film" | "long", seen }.
function storyPlayPath(map as object, picks as object, limit as integer) as object
    st = storyNew(map)
    path = [st.seg]
    seen = []
    queue = []
    queue.Append(picks)
    while path.Count() <= limit
        seg = map.segs[st.seg]
        list = storyMoments(map, st.seg)
        jumpNow = false
        for i = 0 to list.Count() - 1
            for each ev in storyTick(map, st, list[i].s)
                if ev.kind = "action" then return { path: path, end: ev.action, seen: seen }
                if ev.kind = "choice" then
                    mo = list[ev.index]
                    seen.Push(mo.id)
                    if queue.Count() > 0 and queue[0][0] = mo.id then
                        idx = storyLabelIndex(mo, queue[0][1])
                        if idx >= 0 then
                            queue.Shift()
                            jumpNow = storyPick(map, st, idx) = "now"
                        end if
                    end if
                end if
            end for
            if jumpNow then exit for
        end for
        if not jumpNow then storyTick(map, st, seg.e - 1)
        adv = storyAdvance(map, st)
        if adv = invalid then return { path: path, end: "film", seen: seen }
        path.Push(adv.seg)
    end while
    return { path: path, end: "long", seen: seen }
end function

function storyLabelIndex(mo as object, label as string) as integer
    if mo.code <> invalid then return storyCodeChoice(mo, label)
    for i = 0 to mo.ch.Count() - 1
        if mo.ch[i].l = label then return i
    end for
    return -1
end function
