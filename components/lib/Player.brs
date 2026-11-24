' The player's rules, as plain state over an injectable clock: the
' next-episode card, "Still watching?", and the Left/Right tap-or-hold
' scrubber (the desktop's NextEpisodeCard, AutoPlayPolicy and SeekScrubber).

' ---------- next-episode card ----------

' How long before the end the card shows: none under ten minutes (or with no
' known length), 30 s, 35 s from 40 minutes, 40 s from 50 minutes.
function nextLeadSeconds(duration as dynamic) as integer
    if duration = invalid or duration < 600 then return 0
    if duration >= 3000 then return 40
    if duration >= 2400 then return 35
    return 30
end function

function nextCardNew() as object
    return { allowed: false, hidden: false, shown: false, secondsLeft: 0 }
end function

' Feeds the card the clock the film reports. Returns true when `shown` or
' `secondsLeft` changed. Seeking back before the lead time takes it away; a
' card the viewer hid stays hidden for the rest of the episode.
function nextCardUpdate(card as object, position as double, duration as double) as boolean
    lead = nextLeadSeconds(duration)
    inWindow = card.allowed and lead > 0 and position >= duration - lead and position <= duration
    shown = inWindow and not card.hidden
    secs = 0
    if shown then
        remaining = duration - position
        if remaining < 0 then remaining = 0
        secs = Int(remaining)
        if secs < remaining then secs = secs + 1
    end if
    changed = shown <> card.shown or secs <> card.secondsLeft
    card.shown = shown
    card.secondsLeft = secs
    return changed
end function

sub nextCardHide(card as object)
    card.hidden = true
    card.shown = false
    card.secondsLeft = 0
end sub

' ---------- Still watching? ----------

function STILL_AUTOPLAYED() as dynamic
    return 3
end function
function STILL_IDLE_MS() as dynamic
    return 5400000
end function

function stillNew(clockMs as dynamic) as object
    return { lastInputMs: clockMs, autoPlayed: 0 }
end function

' A key press: both counts start over.
sub stillNoteInput(s as object, clockMs as dynamic)
    s.lastInputMs = clockMs
    s.autoPlayed = 0
end sub

sub stillNoteAutoPlayed(s as object)
    s.autoPlayed = s.autoPlayed + 1
end sub

' Due after three episodes auto-play started in a row AND 90 minutes with no
' key press.
function stillDue(s as object, clockMs as dynamic) as boolean
    return s.autoPlayed >= STILL_AUTOPLAYED() and clockMs - s.lastInputMs >= STILL_IDLE_MS()
end function

' ---------- scrubber ----------
'
' A tap of Left steps back 10 s and of Right forward 30 s; a hold of more than
' half a second scrubs with the film paused, one tick every 100 ms of 1 s for
' the first ten ticks, then 2, 5 and 10 s, and letting go seeks there. The
' remote's rewind and fast-forward keys latch the same scrub (each press one
' speed faster, three speeds) until OK or Play lands it.

function SCRUB_HOLD_MS() as dynamic
    return 500
end function
function SCRUB_TICK_MS() as dynamic
    return 100
end function

function scrubNew() as object
    return { dir: 0, pressedAt: 0, scrubbing: false, start: 0, ticks: 0, target: 0#, position: 0#, duration: 0#, wasPaused: false, paused: false, latched: false, speed: 0, latchStart: 0 }
end function

function scrubStep(tick as integer) as double
    if tick < 10 then return 1
    if tick < 25 then return 2
    if tick < 45 then return 5
    return 10
end function

function scrubClamp(s as object, v as double) as double
    if v < 0 then v = 0
    if s.duration > 0 and v > s.duration then v = s.duration
    return v
end function

' A Left (-1) or Right (+1) key went down. A second key while one is held is
' ignored.
sub scrubPress(s as object, direction as integer, clockMs as dynamic)
    if direction <> -1 and direction <> 1 then return
    if s.dir <> 0 or s.latched then return
    s.dir = direction
    s.pressedAt = clockMs
end sub

' Works out what the clock made due. Returns an action AA or invalid:
' { kind: "pause" } when a hold becomes a scrub, { kind: "preview", target }.
function scrubPoll(s as object, clockMs as dynamic) as dynamic
    if s.latched then return scrubPollLatched(s, clockMs)
    if s.dir = 0 then return invalid
    began = false
    if not s.scrubbing then
        if clockMs - s.pressedAt < SCRUB_HOLD_MS() then return invalid
        s.scrubbing = true
        s.start = s.pressedAt + SCRUB_HOLD_MS()
        s.ticks = 0
        s.target = s.position
        s.wasPaused = s.paused
        began = true
    end if
    due = Int((clockMs - s.start) / SCRUB_TICK_MS()) + 1
    while s.ticks < due
        s.target = scrubClamp(s, s.target + s.dir * scrubStep(s.ticks))
        s.ticks = s.ticks + 1
    end while
    if began then return { kind: "begin", target: s.target }
    return { kind: "preview", target: s.target }
end function

' The key came up: { kind: "skip", by } for a tap, { kind: "seek", to, resume }
' at the end of a hold, invalid when the key was not the one held.
function scrubRelease(s as object, direction as integer, clockMs as dynamic) as dynamic
    if s.dir = 0 or s.dir <> direction then return invalid
    scrubPoll(s, clockMs)
    if s.scrubbing then
        landing = s.target
        resume = not s.wasPaused
        scrubEnd(s)
        return { kind: "seek", to: landing, resume: resume }
    end if
    scrubEnd(s)
    by = 30
    if direction < 0 then by = -10
    return { kind: "skip", by: by }
end function

' Ends a hold without seeking (a menu opened, the player closed).
function scrubCancel(s as object) as dynamic
    wasScrubbing = s.scrubbing
    resume = wasScrubbing and not s.wasPaused
    scrubEnd(s)
    if wasScrubbing then return { kind: "cancel", resume: resume }
    return invalid
end function

sub scrubEnd(s as object)
    s.dir = 0
    s.scrubbing = false
    s.latched = false
    s.speed = 0
    s.ticks = 0
    s.target = s.position
end sub

' Rewind (-1) or fast-forward (+1): the first press latches a scrub, the next
' ones in the same direction go one speed faster (1, 2, 3), the other
' direction starts over at speed 1.
function scrubLatch(s as object, direction as integer, clockMs as dynamic) as dynamic
    if s.dir <> 0 and not s.latched then return invalid
    if s.latched and s.dir = direction then
        if s.speed < 3 then s.speed = s.speed + 1
        s.latchStart = clockMs
        s.ticks = 0
        return { kind: "preview", target: s.target }
    end if
    began = not s.latched
    if began then
        s.target = s.position
        s.wasPaused = s.paused
    end if
    s.latched = true
    s.scrubbing = true
    s.dir = direction
    s.speed = 1
    s.latchStart = clockMs
    s.ticks = 0
    if began then return { kind: "begin", target: s.target }
    return { kind: "preview", target: s.target }
end function

function scrubPollLatched(s as object, clockMs as dynamic) as dynamic
    stepBy = 2
    if s.speed = 2 then stepBy = 5
    if s.speed >= 3 then stepBy = 10
    due = Int((clockMs - s.latchStart) / SCRUB_TICK_MS())
    while s.ticks < due
        s.target = scrubClamp(s, s.target + s.dir * stepBy)
        s.ticks = s.ticks + 1
    end while
    return { kind: "preview", target: s.target }
end function

' OK or Play while latched: lands the scrub.
function scrubCommit(s as object) as dynamic
    if not s.latched then return invalid
    landing = s.target
    resume = not s.wasPaused
    scrubEnd(s)
    return { kind: "seek", to: landing, resume: resume }
end function

' A track name as the menu shows it. Roku names container tracks like
' "#uniq:AC3 5.1(1)"; the prefix and the index suffix mean nothing to a viewer.
function trackLabel(name as dynamic) as string
    if name = invalid then return ""
    s = name.toStr().Trim()
    if Left(s, 6) = "#uniq:" then s = Mid(s, 7)
    r = CreateObject("roRegex", "\(\d+\)$", "")
    s = r.ReplaceAll(s, "").Trim()
    return s
end function
