' The interactive player end to end in brs-cli's SceneGraph simulator: the
' channel's own scene code (Scene, PlayerUi, StoryUi and the rules) with a
' film clock faked on the Video node. tests/test_story_player.py builds the
' harness component from MarqueeScene.xml (same children, same scripts, plus
' this file) and runs each scenario; each prints one "RESULT:" line of JSON.
'
' The fake film: the harness sets the Video node's duration, state and
' position as the TV would, so the channel's own observers run. A seek the
' channel asks for lands where it asked, after one stale report from before
' it. The scene's clock (m.uptime) is faked too and runs with the film, so
' the story's timers fire on it: armed, a timer fires at its moment between
' two reports.

sub harnessGo()
    m.top.unobserveField("go")
    ' No library: the scene's tasks stop before they find a server (the
    ' test's network may have the fixture servers up).
    for each task in [m.scanner, m.libTask, m.metaTask, m.serverTask, m.artTask]
        task.unobserveField("catalog")
        task.unobserveField("status")
        task.unobserveField("lib")
        task.unobserveField("response")
        task.unobserveField("version")
        task.unobserveField("ready")
        task.control = "stop"
    end for
    m.h = { ms: 0, timerDue: -1, pickDue: -1, steps: 0, seeks: 0, lastSeek: -1 }
    m.uptime = { t: 1000000, TotalMilliseconds: function() as dynamic
            return m.t
        end function }
    item = hItem()
    m.profile = { id: "a", name: "Main", mat: 3 }
    m.profiles = { list: [m.profile, { id: "b", name: "Two", mat: 3 }], active: "a" }
    m.ws = {}
    m.vis = { ids: {} }
    m.vis.ids[item.id] = true
    m.vis.ids["cafe0002"] = true
    ' Every seek the channel asks for, in order.
    m.h.asked = []
    m.player.observeField("seek", "hOnSeek")

    scenario = m.top.scenario
    out = invalid
    if scenario = "defaults" then
        out = hDefaults(item)
    else if scenario = "pick-leave-resume" then
        out = hPickLeaveResume(item)
    else if scenario = "not-the-master" then
        out = hNotTheMaster(item)
    else if scenario = "cut-with-a-story" then
        out = hCutWithAStory(item)
    else if scenario = "code" then
        out = hCode(item)
    else if scenario = "ending-now" then
        out = hEndingNow(item)
    else if scenario = "seek" then
        out = hSeek(item)
    else if scenario = "other-film" then
        out = hOtherFilm()
    end if
    print "RESULT:" + FormatJson(out)
    m.top.done = true
end sub

function hItem() as object
    return { id: "bd5a7c01", k: "m", title: "Black Mirror Bandersnatch", year: 2018, video: "http://127.0.0.1:9/bandersnatch.mkv", fmt: "mkv", sub: "", showId: "" }
end function

function hMap() as object
    return storyMapLoad("pkg:/data/bandersnatch.json")
end function

' Starts `item` as the TV would: the file opens with `durationSecs`, plays.
sub hOpen(item as object, resumeAt as integer, durationSecs as double)
    m.h.timerDue = -1
    m.h.pickDue = -1
    ' A new file knows neither its length nor a position yet.
    m.player.duration = 0
    m.player.position = 0
    startPlayback(item, resumeAt, false)
    m.h.ms = 0
    m.player.state = "buffering"
    m.player.duration = durationSecs
    hConsumeSeek()
    m.player.state = "playing"
end sub

sub hOnSeek()
    m.h.asked.Push(m.player.seek)
end sub

' The channel asked for a seek: one report from before it, then the film is
' there.
sub hConsumeSeek()
    if m.h.asked.Count() = 0 then return
    target = m.h.asked.Pop()
    m.h.asked.Clear()
    m.h.lastSeek = Int(target * 1000 + 0.5)
    m.h.seeks = m.h.seeks + 1
    m.player.position = (m.h.ms + 100) / 1000#
    m.h.ms = m.h.lastSeek
    m.player.position = m.h.ms / 1000#
    ' The channel may ask again from that report (an ending's credits).
    hConsumeSeek()
end sub

' The film and the scene's clock move on together.
sub hAdvance(ms as integer)
    if ms > m.h.ms then m.uptime.t = m.uptime.t + (ms - m.h.ms)
    m.h.ms = ms
end sub

' One report of the film's clock at `ms`; then a seek it asked for, and its
' timer.
sub hReport(ms as integer)
    hAdvance(ms)
    m.h.steps = m.h.steps + 1
    m.player.position = ms / 1000#
    hConsumeSeek()
    hArmTimer()
end sub

sub hArmTimer()
    if m.storyTimer.control = "start" then
        m.h.timerDue = m.h.ms + Int(m.storyTimer.duration * 1000 + 0.5)
        m.storyTimer.control = "stop"
    end if
    if m.storyPickTimer.control = "start" then
        m.h.pickDue = m.h.ms + Int(m.storyPickTimer.duration * 1000 + 0.5)
        m.storyPickTimer.control = "stop"
    end if
end sub

' Plays on for `ms` of film time (reports every notificationInterval),
' stopping early when `stopFn` says so or the player closes.
function hPlayFor(ms as integer, stopFn as dynamic, ctx as dynamic) as boolean
    endAt = m.uptime.t + ms
    while m.uptime.t < endAt and m.playing <> invalid and m.h.steps < 200000
        stepMs = Int(m.player.notificationInterval * 1000 + 0.5)
        nxt = m.h.ms + stepMs
        if m.h.pickDue >= 0 and m.h.pickDue <= nxt then
            m.h.pickDue = -1
            onStoryPickTimer()
        end if
        if m.h.timerDue >= 0 and m.h.timerDue <= nxt then
            ' The timer fires between two reports; the Video node's position
            ' still says the last report's.
            hAdvance(m.h.timerDue)
            m.h.timerDue = -1
            onStoryTimer()
            hConsumeSeek()
            hArmTimer()
        else
            hReport(nxt)
        end if
        hCheck(ctx)
        if stopFn <> invalid and stopFn(ctx) then return true
    end while
    return false
end function

' What the screen shows at this report: the picture must be the story's
' segment unless it is covered (black during a jump).
sub hCheck(ctx as dynamic)
    if ctx = invalid or m.story = invalid or m.story.pending then return
    st = m.story.st
    seg = m.story.map.segs[st.seg]
    at = m.h.ms
    covered = m.storyCover.visible
    if ctx.lastSeg <> st.seg then
        ctx.path.Push(st.seg)
        ctx.lastSeg = st.seg
    end if
    inSeg = at >= seg.s and at < seg.e
    ' The master playing into a segment that follows on it shows the end of
    ' the one before, which is the story's too.
    early = at >= seg.s - STORY_LEAD_MS() and at < seg.s and not m.story.jumped
    if not covered and not inSeg and not early and m.story.seekTo < 0 then
        ctx.wrongFrames.Push(st.seg + "@" + at.toStr())
    end if
    if covered and m.player.mute <> true then ctx.coverWithSound = ctx.coverWithSound + 1
    mo = storyOpenChoice(m.story.map, st)
    if mo <> invalid then
        key = st.seg + "/" + mo.s.toStr()
        if m.storyLayer.visible then
            if not ctx.shown.DoesExist(key) then ctx.shown[key] = at
            if at < mo.show then ctx.early.Push(key)
            if m.hud.visible then ctx.hudOverChoices = ctx.hudOverChoices + 1
        end if
        if not ctx.opened.DoesExist(key) then ctx.opened[key] = mo.hide - mo.show
    end if
end sub

function hCtx() as object
    return { path: [], lastSeg: "", wrongFrames: [], coverWithSound: 0, shown: {}, opened: {}, early: [], hudOverChoices: 0 }
end function

' Stops when a choice point's choices are on screen, and notes where.
function hChoiceShown(ctx as object) as boolean
    shown = m.storyLayer.visible and m.story <> invalid and m.story.st.choice >= 0
    if shown then ctx.stoppedAt = m.h.ms
    return shown
end function

function hAtSeg(ctx as object) as boolean
    return m.story <> invalid and m.story.st.seg = ctx.want
end function

sub hKey(key as string)
    onKeyEvent(key, true)
    onKeyEvent(key, false)
    hConsumeSeek()
    hArmTimer()
end sub

' The story's variables, as saved.
function hVars(st as object) as string
    return storyEncode(hMap(), st, hItem().id, 0).Split("|")[5]
end function

function hSaved(profileId as string) as dynamic
    return storyDecode(hMap(), storyLoadSaved(m.storyStore, profileId), hItem().id)
end function

' ---------- scenarios ----------

' No key pressed: every default, from 1A to the credits' exit.
function hDefaults(item as object) as object
    m.h.seeks = 0
    hOpen(item, 0, 18734.24)
    ctx = hCtx()
    interval = m.player.notificationInterval
    started = m.story <> invalid and not m.story.pending
    hPlayFor(8000000, invalid, ctx)
    missed = []
    for each key in ctx.opened
        if not ctx.shown.DoesExist(key) then missed.Push(key)
    end for
    w = m.ws[item.id]
    if w = invalid then w = { w: 0, d: 0 }
    return {
        started: started, interval: interval, path: ctx.path, wrongFrames: ctx.wrongFrames,
        coverWithSound: ctx.coverWithSound, choicePoints: ctx.opened.Count(), notShown: missed,
        shownEarly: ctx.early, hudOverChoices: ctx.hudOverChoices, closed: m.playing = invalid,
        view: m.view, watched: w <> invalid and w.w = 1, length: w.d,
        storyKept: storyLoadSaved(m.storyStore, "a") <> invalid, steps: m.h.steps, seeks: m.h.seeks
    }
end function

' Frosties by the remote, Back in the middle of the next choice point, a
' pause, another profile, and the story back where it was.
function hPickLeaveResume(item as object) as object
    out = {}
    m.h.seeks = 0
    hOpen(item, 0, 18734.24)
    ctx = hCtx()
    hPlayFor(400000, hChoiceShown, ctx)
    out.firstChoice = m.story.st.seg
    out.focusStart = m.story.focus
    hKey("right")
    out.focusAfterRight = m.story.focus
    hKey("OK")
    out.picked = m.story.st.pick
    out.pickedShown = m.storyLayer.visible
    hPlayFor(2000, invalid, ctx)
    out.afterPickShown = m.storyLayer.visible
    ctx.want = "1D"
    hPlayFor(60000, hAtSeg, ctx)
    out.next = m.story.st.seg
    out.jumpedTo = m.h.lastSeek
    out.segStart = m.story.map.segs["1D"].s
    hPlayFor(400000, hChoiceShown, ctx)
    out.secondChoice = m.story.st.seg
    choiceStart = storyOpenChoice(m.story.map, m.story.st).s
    out.choiceStart = choiceStart
    played = m.story.st.played
    vars = hVars(m.story.st)
    ' A pause: the countdown holds, the story is saved.
    m.player.state = "paused"
    out.pausedSaved = hSaved("a") <> invalid
    out.pausedSeg = hSaved("a").story.seg
    out.pausedShown = m.storyLayer.visible
    m.player.state = "playing"
    ' Back: the player closes, the story stays.
    hKey("back")
    if m.playing <> invalid then hKey("back")
    out.closed = m.playing = invalid
    saved = hSaved("a")
    out.savedSeg = saved.story.seg
    out.savedPlayed = saved.story.played
    out.played = Int(played)
    out.savedVars = hVars(saved.story) = vars
    out.progress = m.ws[item.id]
    ' The details page offers to go on, or to start over.
    buildDetailActions(item)
    out.detailActions = m.detailActionIds
    ' Profile Two has no story: it starts at 1A.
    m.profile = m.profiles.list[1]
    m.ws = {}
    hOpen(item, 0, 18734.24)
    out.otherProfileSeg = m.story.st.seg
    hPlayFor(5000, invalid, invalid)
    hKey("back")
    if m.playing <> invalid then hKey("back")
    ' Main again: the story at 1D's choice point, its state whole.
    m.profile = m.profiles.list[0]
    hOpen(item, 0, 18734.24)
    out.resumedSeg = m.story.st.seg
    out.resumedAt = m.h.lastSeek
    out.resumedVars = hVars(m.story.st) = vars
    hPlayFor(3000, invalid, ctx)
    out.resumedSeg2 = m.story.st.seg
    out.resumedChoice = m.story.st.choice >= 0
    out.wrongFrames = ctx.wrongFrames
    out.seeks = m.h.seeks
    ' Start over forgets it.
    hKey("back")
    if m.playing <> invalid then hKey("back")
    storyStartOver(item)
    out.afterStartOver = hSaved("a") = invalid
    buildDetailActions(item)
    out.detailActionsAfter = m.detailActionIds
    return out
end function

' The same title and year, 93 minutes long: a normal film from its own
' resume point.
function hNotTheMaster(item as object) as object
    m.ws[item.id] = { p: 1200, d: 5580, w: 0, t: 1 }
    m.h.seeks = 0
    hOpen(item, 1200, 5580)
    out = { story: m.story <> invalid, seekTo: m.h.lastSeek, interval: m.player.notificationInterval }
    hPlayFor(20000, invalid, invalid)
    out.recorded = m.ws[item.id]
    hKey("back")
    if m.playing <> invalid then hKey("back")
    out.savedStory = storyLoadSaved(m.storyStore, "a") <> invalid
    return out
end function

'' The single-path cut while the profile has a story of the master saved (the
' file swapped under the same item): the story's seek is undone, the cut plays
' from its start, and the master's story stays for the master.
function hCutWithAStory(item as object) as object
    hSaveAt("1D")
    m.h.seeks = 0
    hOpen(item, 0, 5580)
    out = { story: m.story <> invalid, seekTo: m.h.lastSeek, covered: m.storyCover.visible, muted: m.player.mute }
    hPlayFor(20000, invalid, invalid)
    hKey("back")
    if m.playing <> invalid then hKey("back")
    out.storyKept = storyLoadSaved(m.storyStore, "a") <> invalid
    return out
end function

' A story saved at `segId`'s first choice point, as leaving there would.
sub hSaveAt(segId as string)
    map = hMap()
    st = storyNew(map)
    storyEnter(map, st, segId)
    mo = invalid
    for each x in storyMoments(map, segId)
        if x.k = "c" and mo = invalid then mo = x
    end for
    storySave(m.storyStore, m.profile.id, storyEncode(map, st, hItem().id, mo.show + 500))
end sub

' The phone's code, digit by digit with the remote.
function hCode(item as object) as object
    hSaveAt("6A")
    m.h.seeks = 0
    hOpen(item, 0, 18734.24)
    ctx = hCtx()
    out = { resumedSeg: m.story.st.seg }
    hPlayFor(60000, hChoiceShown, ctx)
    out.slots = m.storySlots.visible
    for each k in ["right", "right", "OK", "left", "left", "OK", "right", "right", "right", "right", "right", "OK", "left", "OK", "left", "left", "left", "OK"]
        hKey(k)
    end for
    out.entered = m.story.digits
    out.pick = m.story.st.pick
    ctx.want = "6C"
    hPlayFor(60000, hAtSeg, ctx)
    out.next = m.story.st.seg
    out.wrongFrames = ctx.wrongFrames
    return out
end function

' An ending's screen: Exit to Credits jumps at once, marks the film watched,
' and the credits' exit closes the player.
function hEndingNow(item as object) as object
    hSaveAt("S44A")
    m.h.seeks = 0
    hOpen(item, 0, 18734.24)
    ctx = hCtx()
    out = {}
    hPlayFor(60000, hChoiceShown, ctx)
    before = m.h.ms
    hKey("right")
    onKeyEvent("OK", true)
    out.covered = m.storyCover.visible and m.player.mute = true
    onKeyEvent("OK", false)
    hConsumeSeek()
    out.seg = m.story.st.seg
    out.jumpedFrom = before
    out.jumpedTo = m.h.lastSeek
    out.creditsStart = m.story.map.segs["0cr1"].s
    out.uncoveredAfter = not m.storyCover.visible and m.player.mute <> true
    out.watched = m.ws[item.id].w = 1
    out.storyGone = storyLoadSaved(m.storyStore, "a") = invalid
    hPlayFor(120000, invalid, ctx)
    out.closed = m.playing = invalid
    out.stillGone = storyLoadSaved(m.storyStore, "a") = invalid
    out.wrongFrames = ctx.wrongFrames
    return out
end function

' Left and Right inside a segment: back to its start at most, on to the
' choice point at most; the controls count the segment's own time.
function hSeek(item as object) as object
    map = hMap()
    st = storyNew(map)
    storyEnter(map, st, "1H")
    seg = map.segs["1H"]
    storySave(m.storyStore, "a", storyEncode(map, st, item.id, seg.s + 20000))
    m.h.seeks = 0
    hOpen(item, 0, 18734.24)
    out = { segStart: seg.s, segLen: seg.e - seg.s }
    hPlayFor(1000, invalid, invalid)
    out.clockPos = clockPos()
    out.clockDur = clockDur()
    hKey("left")
    hKey("left")
    hKey("left")
    out.afterBack = m.h.lastSeek
    hPlayFor(500, invalid, invalid)
    for i = 1 to 12
        hKey("right")
    end for
    out.afterForward = m.h.lastSeek
    out.momentStarts = []
    for each mo in storyMoments(map, "1H")
        out.momentStarts.Push(mo.s)
        if mo.k = "c" then out.choiceStart = mo.s
    end for
    ctx = hCtx()
    hPlayFor(30000, hChoiceShown, ctx)
    out.choiceShown = m.storyLayer.visible
    out.wrongFrames = ctx.wrongFrames
    return out
end function

' Any other film plays as before: no story, normal resume and progress.
function hOtherFilm() as object
    film = { id: "cafe0002", k: "m", title: "Black Mirror Black Museum", year: 2017, video: "http://127.0.0.1:9/other.mkv", fmt: "mkv", sub: "", showId: "" }
    m.h.seeks = 0
    hOpen(film, 600, 4500)
    out = { story: m.story <> invalid, seekTo: m.h.lastSeek, interval: m.player.notificationInterval }
    hPlayFor(10000, invalid, invalid)
    out.recorded = m.ws[film.id]
    return out
end function
