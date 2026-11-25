' An interactive film in the player: Black Mirror: Bandersnatch as Netflix
' runs it. The rules are Story.brs's; this file feeds them the film's clock
' and draws the choices.
'
' A film is a story when its title and year match a story map
' (storyMatches) and, once the Video node knows the file's length, the file
' is the all-segments master (storyIsMaster). Until then it plays from where
' its story was left; a file that turns out to be a plain cut of the film
' plays as a normal film from its own resume point.
'
' While a story plays:
'  - Its choices show over the film at each choice point, with a countdown.
'    Left and Right move between them, OK picks; the default stands when the
'    countdown runs out. A choice point that asks for a code shows the digits
'    0 to 9 and fills five places.
'  - At the end of each segment the story moves on: the master plays on when
'    the next segment follows on it, else it seeks there, the picture black
'    and the sound off until the new segment plays (no frame of another).
'  - The controls show the segment's own time; Left and Right seek inside
'    the segment and never past a choice point or a change of state.
'  - The story is saved per profile (section "mq-story") on every segment,
'    every pause, every 30 s and on leaving; it comes back at that segment.
'    Its progress is the time watched against the film's 90 minutes.
'  - The credits of an ending mark the film watched and forget the story, as
'    Netflix does; the credits' exit (or the master's end) leaves the player.

sub initStory()
    m.story = invalid
    m.storyMaps = {}
    m.storyStore = regStore("mq-story")
    m.storyLayer = m.top.findNode("storyLayer")
    m.storyCover = m.top.findNode("storyCover")
    m.storyBar = m.top.findNode("storyBar")
    m.storySlots = m.top.findNode("storySlots")
    setFont(m.storySlots, "font:LargeBoldSystemFont", 40)
    m.storyButtons = []
    for i = 0 to 2
        m.storyButtons.Push(storyMakeButton(m.storyLayer, 30))
    end for
    m.storyDigits = []
    for i = 0 to 9
        m.storyDigits.Push(storyMakeButton(m.storyLayer, 30))
        m.storyDigits[i].label.text = i.toStr()
    end for

    ' A report says how far the segment's end is; this timer makes the move
    ' on time between reports.
    m.storyTimer = CreateObject("roSGNode", "Timer")
    m.storyTimer.observeField("fire", "onStoryTimer")
    ' How long a pick stays on screen.
    m.storyPickTimer = CreateObject("roSGNode", "Timer")
    m.storyPickTimer.duration = 0.8
    m.storyPickTimer.observeField("fire", "onStoryPickTimer")
end sub

function storyMakeButton(parent as object, fontSize as integer) as object
    bg = parent.createChild("Rectangle")
    bg.visible = false
    lbl = bg.createChild("Label")
    lbl.horizAlign = "center"
    lbl.vertAlign = "center"
    lbl.wrap = true
    lbl.maxLines = 2
    setFont(lbl, "font:MediumBoldSystemFont", fontSize)
    return { bg: bg, label: lbl }
end function

sub storyPlace(b as object, x as integer, y as integer, w as integer, h as integer)
    b.bg.translation = [x, y]
    b.bg.width = w
    b.bg.height = h
    b.label.width = w - 16
    b.label.height = h
    b.label.translation = [8, 0]
    b.bg.visible = true
end sub

' The story map of `item` when it is an interactive film by title and year.
function storyMapOf(item as object) as dynamic
    if item.k <> "m" then return invalid
    path = storyMapPathFor(item.title)
    if path = "" then return invalid
    if not m.storyMaps.DoesExist(path) then m.storyMaps[path] = storyMapLoad(path)
    map = m.storyMaps[path]
    if not storyMatches(map, item.title, item.year) then return invalid
    return map
end function

' The active profile's saved story of `item`: { story, posMs } or invalid.
function storySavedOf(item as object) as dynamic
    if m.profile = invalid then return invalid
    map = storyMapOf(item)
    if map = invalid then return invalid
    return storyDecode(map, storyLoadSaved(m.storyStore, m.profile.id), item.id)
end function

' Start over: the profile's story of `item` goes, and its resume point.
sub storyStartOver(item as object)
    if m.profile <> invalid and storySavedOf(item) <> invalid then storyForget(m.storyStore, m.profile.id)
    wsRestart(m.ws, item.id)
end sub

' ---------- starting and stopping ----------

' Called as `item` is about to play. A story film starts where its story was
' left (else at the master's start); `resumeAt` is kept for a file that is
' not the master. Returns true when the film is a story candidate:
' startPlayback then calls storyBegin instead of seeking itself.
function storyPrepare(item as object, resumeAt as integer) as boolean
    m.story = invalid
    map = storyMapOf(item)
    if map = invalid then return false
    s = {
        map: map, item: item, pending: true, st: invalid, fallback: resumeAt, startMs: 0,
        seekTo: -1, seekAt: 0, seekNear: false, jumped: false, lastMs: -1, savedAt: nowMs(), done: false,
        gen: 0, timerGen: -1, reportMs: 0, reportAt: 0,
        focus: 0, digits: "", pickShown: false
    }
    saved = storySavedOf(item)
    if saved <> invalid then
        s.st = saved.story
        s.startMs = storyResumeMs(map, s.st, saved.posMs)
    end if
    m.story = s
    m.storyCover.visible = false
    m.storyLayer.visible = false
    return true
end function

' The candidate's file has started: to where its story was left.
sub storyBegin()
    s = m.story
    ' Seek to the frame asked for, not the keyframe before it, where the TV
    ' can.
    m.player.seekMode = "accurate"
    if s.startMs > 0 then
        storyJumpTo(s.startMs)
        print "SCENE: story resumes at "; s.st.seg; " "; s.startMs
    end if
end sub

' A story's seek: black and silent until the target segment plays.
sub storyJumpTo(ms as integer)
    s = m.story
    s.gen = s.gen + 1
    s.seekTo = ms
    s.seekAt = nowMs()
    s.seekNear = false
    s.jumped = true
    s.lastMs = -1
    storyCover(true)
    m.player.seek = (ms + STORY_SEEK_PAD_MS()) / 1000#
end sub

sub storyCover(on as boolean)
    m.storyCover.visible = on
    m.player.mute = on
end sub

' The Video node knows the file's length: the master is a story, anything
' else a normal film.
sub onPlayerDuration()
    s = m.story
    if s = invalid or not s.pending or m.playing = invalid then return
    d = m.player.duration
    if d = invalid or d <= 0 then return
    if storyIsMaster(s.map, d) then
        s.pending = false
        if s.st = invalid then s.st = storyNew(s.map)
        m.player.notificationInterval = 0.1
        m.hudSub.text = txJoin([m.hudSub.text, "Interactive"], "  ·  ")
        print "SCENE: story "; s.map.title; " at "; s.st.seg
        storySaveNow(true)
    else
        print "SCENE: not the interactive master, length "; d
        fallback = s.fallback
        sought = s.startMs > 0
        storyEndSession()
        ' From its own resume point, and from its start when the story had
        ' already sought into it.
        if fallback > 0 or sought then m.player.seek = fallback
    end if
end sub

' The story is playing (not waiting for the file's length, not over).
function storyActive() as boolean
    return m.story <> invalid and not m.story.pending
end function

' The player closes: the story is saved by then (recordPosition).
sub storyEndSession()
    m.storyTimer.control = "stop"
    m.storyPickTimer.control = "stop"
    m.storyLayer.visible = false
    if m.story <> invalid then
        storyCover(false)
        m.player.notificationInterval = 0.5
        m.player.seekMode = "default"
    end if
    m.story = invalid
end sub

' Saves where the story stands: the registry's copy, and the progress Home
' and the details page show (from two minutes in, like a resume point).
sub storySaveNow(force as boolean)
    s = m.story
    if s = invalid or s.pending or s.done or m.profile = invalid or m.playing = invalid then return
    st = s.st
    seg = s.map.segs[st.seg]
    posMs = seg.s
    if s.seekTo < 0 then posMs = Int(m.player.position * 1000 + 0.5)
    if posMs < seg.s or posMs >= seg.e then posMs = seg.s
    storySave(m.storyStore, m.profile.id, storyEncode(s.map, st, s.item.id, posMs))
    s.savedAt = nowMs()
    if st.played >= WS_MIN_RESUME_S() then
        m.ws[s.item.id] = { p: storyProgressSecs(s.map, st), d: s.map.runtime, w: 0, t: nowSecs() }
        saveWatch(force)
    end if
end sub

' The film is over: an ending's credits. Watched, and the story forgotten so
' the next play starts over (Netflix's resetBookmarkInCredits).
sub storyDone()
    s = m.story
    if s = invalid or s.done then return
    s.done = true
    if m.profile <> invalid then storyForget(m.storyStore, m.profile.id)
    wsFinished(m.ws, s.item.id, s.map.runtime, nowSecs())
    saveWatch(true)
    print "SCENE: story watched"
end sub

sub storyFilmEnd()
    storyDone()
    m.playing = invalid
    stopPlayback()
end sub

' ---------- the film's clock ----------

sub storyOnPosition()
    s = m.story
    if s.pending then
        onPlayerDuration()
        return
    end if
    st = s.st
    ms = Int(m.player.position * 1000 + 0.5)
    seg = s.map.segs[st.seg]
    if s.seekTo >= 0 then
        ' Reports from before the seek come in for a moment after it: a jump
        ' has landed once the reports are about its segment, a seek inside
        ' the segment once they are about its target.
        if s.seekNear then
            landed = Abs(ms - s.seekTo) <= 1500
        else
            landed = ms >= seg.s - 5000 and ms <= seg.e
        end if
        if not landed and nowMs() - s.seekAt < 6000 then return
        s.seekTo = -1
    end if
    if ms < seg.s then
        ' Short of the segment: a seek that landed on a keyframe before it
        ' stays black; the master playing into a segment that follows on it
        ' just has not got there yet.
        if s.jumped then storyCover(true)
        return
    end if
    storyCover(false)
    s.reportMs = ms
    s.reportAt = nowMs()
    if s.lastMs >= 0 and ms > s.lastMs and ms - s.lastMs < 3000 then st.played = st.played + (ms - s.lastMs) / 1000
    s.lastMs = ms
    for each ev in storyTick(s.map, st, ms)
        storyEvent(ev)
        if m.story = invalid then return
    end for
    storyDrawChoice(ms)
    if storyBoundaryDue(s.map, st, ms) then
        storyMoveOn()
        return
    end if
    secs = storyTimerSecs(s.map, st, ms)
    if secs > 0 and m.player.state = "playing" then storyArm(secs)
    if nowMs() - s.savedAt >= 30000 then storySaveNow(false)
end sub

sub storyArm(secs as dynamic)
    m.story.timerGen = m.story.gen
    m.storyTimer.control = "stop"
    m.storyTimer.duration = secs
    m.storyTimer.control = "start"
end sub

' The timer armed by the last report: the segment's end is due by the
' clock. A timer from before a move, a seek or a pause does nothing; one that
' finds the film behind (it stalled) waits for the rest.
sub onStoryTimer()
    if not storyActive() or m.player.state <> "playing" then return
    s = m.story
    if s.timerGen <> s.gen or s.seekTo >= 0 then return
    est = s.reportMs + (nowMs() - s.reportAt)
    left = s.map.segs[s.st.seg].e - STORY_LEAD_MS() - est
    if left > 30 then
        storyArm(left / 1000)
        return
    end if
    storyMoveOn()
end sub

sub storyEvent(ev as object)
    s = m.story
    if ev.kind = "choice" then
        mo = s.map.moments[s.st.seg][ev.index]
        s.focus = mo.d
        s.digits = ""
        s.pickShown = false
        print "SCENE: story choice "; mo.id
        storyLayout(mo)
    else if ev.kind = "choiceEnd" then
        m.storyLayer.visible = false
    else if ev.kind = "action" and ev.action = "exitToPostPlay" then
        storyFilmEnd()
    end if
end sub

' The segment is ending (or an ending's pick asked to go at once): on to the
' next one.
sub storyMoveOn()
    m.storyTimer.control = "stop"
    s = m.story
    s.gen = s.gen + 1
    adv = storyAdvance(s.map, s.st)
    m.storyLayer.visible = false
    s.lastMs = -1
    if adv = invalid then
        storyFilmEnd()
        return
    end if
    print "SCENE: story segment "; adv.seg; " jump="; adv.jump
    if s.map.segs[adv.seg].cr = 1 then storyDone()
    if adv.jump then
        storyJumpTo(adv.to)
    else
        s.jumped = false
    end if
    storySaveNow(false)
end sub

' ---------- the choices ----------

' Lays the open choice point's buttons out: two or three side by side, or the
' code's places and digits.
sub storyLayout(mo as object)
    for each b in m.storyButtons
        b.bg.visible = false
    end for
    for each b in m.storyDigits
        b.bg.visible = false
    end for
    m.storySlots.visible = mo.code <> invalid
    if mo.code <> invalid then
        w = 84
        gap = 14
        x = (1280 - (10 * w + 9 * gap)) \ 2
        for i = 0 to 9
            storyPlace(m.storyDigits[i], x + i * (w + gap), 600, w, 72)
        end for
        s = m.story
        s.focus = 0
    else
        n = mo.ch.Count()
        gap = 40
        w = (1000 - (n - 1) * gap) \ n
        if w > 440 then w = 440
        x = (1280 - (n * w + (n - 1) * gap)) \ 2
        for i = 0 to n - 1
            b = m.storyButtons[i]
            b.label.text = mo.ch[i].l
            storyPlace(b, x + i * (w + gap), 560, w, 96)
        end for
    end if
    storyDrawButtons()
end sub

sub storyDrawButtons()
    s = m.story
    mo = storyOpenChoice(s.map, s.st)
    if mo = invalid then return
    if mo.code <> invalid then
        places = []
        for i = 1 to Len(mo.code)
            if i <= Len(s.digits) then
                places.Push(Mid(s.digits, i, 1))
            else
                places.Push("_")
            end if
        end for
        m.storySlots.text = places.Join("   ")
        for i = 0 to 9
            storyPaint(m.storyDigits[i], i = s.focus, false, s.st.picked)
        end for
        return
    end if
    for i = 0 to mo.ch.Count() - 1
        storyPaint(m.storyButtons[i], i = s.focus and not s.st.picked, s.st.picked and i = s.st.pick, s.st.picked)
    end for
end sub

' Focused: white with dark text; picked: gold; the rest dim once a pick is
' made.
sub storyPaint(b as object, focused as boolean, picked as boolean, settled as boolean)
    if picked then
        b.bg.color = "0xd4af5cFF"
        b.label.color = "0x0d0b1aFF"
        b.bg.opacity = 1
    else if focused then
        b.bg.color = "0xf5f0ebFF"
        b.label.color = "0x0d0b1aFF"
        b.bg.opacity = 1
    else
        b.bg.color = "0x1a1525E6"
        b.label.color = "0xf5f0ebFF"
        b.bg.opacity = 1
        if settled then b.bg.opacity = 0.45
    end if
end sub

' Shows the choices while their countdown runs (by the film's clock, so a
' pause holds it), and a pick for a moment after it is made.
sub storyDrawChoice(ms as integer)
    s = m.story
    mo = storyOpenChoice(s.map, s.st)
    if mo = invalid then
        m.storyLayer.visible = false
        return
    end if
    c = storyCountdown(mo, ms)
    shown = (c.visible and not s.st.picked) or s.pickShown
    if shown and not m.storyLayer.visible then
        ' The controls make way for the choices.
        m.hud.visible = false
        applyScrubAction(scrubCancel(m.scrub))
    end if
    m.storyLayer.visible = shown
    w = 0
    if c.visible and not s.st.picked then w = Int(1000 * c.left)
    m.storyBar.width = w
    m.storyBar.translation = [140 + (1000 - w) \ 2, 520]
end sub

function storyChoiceShown() as boolean
    return storyActive() and m.storyLayer.visible
end function

' The remote while the choices show. Left and Right move, OK picks; Back and
' Play/Pause do what they always do.
function storyKey(key as string) as boolean
    s = m.story
    mo = storyOpenChoice(s.map, s.st)
    if mo = invalid then return false
    if key = "back" or key = "play" or key = "options" then return false
    if s.st.picked then return true
    count = mo.ch.Count()
    if mo.code <> invalid then count = 10
    if key = "left" and s.focus > 0 then
        s.focus = s.focus - 1
        storyDrawButtons()
    else if key = "right" and s.focus < count - 1 then
        s.focus = s.focus + 1
        storyDrawButtons()
    else if key = "OK" then
        if mo.code <> invalid then
            s.digits = s.digits + s.focus.toStr()
            if Len(s.digits) >= Len(mo.code) then
                storyChoose(storyCodeChoice(mo, s.digits))
            else
                storyDrawButtons()
            end if
        else
            storyChoose(s.focus)
        end if
    end if
    return true
end function

sub storyChoose(index as integer)
    s = m.story
    how = storyPick(s.map, s.st, index)
    if how = "" then return
    print "SCENE: story pick "; index; " "; how
    s.pickShown = true
    storyDrawButtons()
    m.storyBar.width = 0
    m.storyPickTimer.control = "stop"
    m.storyPickTimer.control = "start"
    if how = "now" then storyMoveOn()
end sub

sub onStoryPickTimer()
    if not storyActive() then return
    m.story.pickShown = false
    storyDrawChoice(Int(m.player.position * 1000 + 0.5))
end sub

' ---------- the controls in segment time ----------

' Where the controls stand: the segment's own time while a story plays.
function clockPos() as double
    if not storyActive() then return m.player.position
    seg = m.story.map.segs[m.story.st.seg]
    p = m.player.position - seg.s / 1000#
    if p < 0 then p = 0
    return p
end function

function clockDur() as double
    if not storyActive() then return m.player.duration
    seg = m.story.map.segs[m.story.st.seg]
    return (seg.e - seg.s) / 1000#
end function

' A seek to `target` seconds of the segment: back to its start at most, on
' to the next choice point or change of state at most.
sub storySeekView(target as double)
    s = m.story
    seg = s.map.segs[s.st.seg]
    r = storySeekRange(s.map, s.st)
    ms = seg.s + Int(target * 1000)
    if ms < r.lo then ms = r.lo
    if ms > r.hi then ms = r.hi
    ' On with nowhere further to go (a choice point counts down unanswered):
    ' no seek.
    if target > clockPos() and r.hi <= seg.s + Int(clockPos() * 1000) + 250 then return
    for each ev in storySeek(s.map, s.st, ms)
        storyEvent(ev)
    end for
    s.gen = s.gen + 1
    s.seekTo = ms
    s.seekAt = nowMs()
    s.seekNear = true
    s.lastMs = -1
    m.storyTimer.control = "stop"
    seekMs = ms
    if seekMs = seg.s then seekMs = seekMs + STORY_SEEK_PAD_MS()
    m.player.seek = seekMs / 1000#
    m.scrub.position = (ms - seg.s) / 1000#
    drawProgress((ms - seg.s) / 1000#, clockDur())
end sub
