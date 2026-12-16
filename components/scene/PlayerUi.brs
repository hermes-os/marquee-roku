' The player, with the desktop's rules: Left back 10 s and Right forward 30 s,
' a hold over half a second scrubs, rewind and fast-forward latch a scrub that
' OK or Play lands; Back closes a menu, then the next-episode card, then the
' controls, then leaves; Up on the open controls (or * where the system
' leaves it to the channel) opens audio and subtitles. An
' episode with a next one gets a Next Episode control and, from ten minutes
' long, the next-episode card before its end; "Still watching?" asks after
' three auto-played episodes and 90 minutes with no key press. An
' interactive film (StoryUi.brs) shows its choices over the film and keeps
' the controls to the segment playing.

sub initPlayer()
    m.playerLayer = m.top.findNode("playerLayer")
    m.player = m.top.findNode("player")
    m.playerKeys = m.top.findNode("playerKeys")
    m.hud = m.top.findNode("hud")
    m.hudTitle = m.top.findNode("hudTitle")
    m.hudSub = m.top.findNode("hudSub")
    m.hudBar = m.top.findNode("hudBar")
    m.hudScrub = m.top.findNode("hudScrub")
    m.hudTime = m.top.findNode("hudTime")
    m.hudLeft = m.top.findNode("hudLeft")
    m.hudHint = m.top.findNode("hudHint")
    m.hudNextBg = m.top.findNode("hudNextBg")
    m.hudState = m.top.findNode("hudState")
    m.nextCardNode = m.top.findNode("nextCard")
    m.nextIn = m.top.findNode("nextIn")
    m.nextTitle = m.top.findNode("nextTitle")
    m.nextPlayBg = m.top.findNode("nextPlayBg")
    m.nextHideBg = m.top.findNode("nextHideBg")
    m.stillCard = m.top.findNode("stillCard")
    m.stillContinueBg = m.top.findNode("stillContinueBg")
    m.stillStopBg = m.top.findNode("stillStopBg")
    m.trackLayer = m.top.findNode("trackLayer")
    m.trackMenu = m.top.findNode("trackMenu")

    m.player.observeField("state", "onPlayerState")
    m.player.observeField("position", "onPlayerPosition")
    m.player.observeField("duration", "onPlayerDuration")
    m.trackMenu.observeField("itemSelected", "onTrackSelected")

    m.hudTimer = CreateObject("roSGNode", "Timer")
    m.hudTimer.duration = 3
    m.hudTimer.observeField("fire", "onHudTimer")
    m.scrubTimer = CreateObject("roSGNode", "Timer")
    m.scrubTimer.duration = 0.1
    m.scrubTimer.repeat = true
    m.scrubTimer.observeField("fire", "onScrubTimer")

    m.playing = invalid
    m.card = nextCardNew()
    m.cardFocus = 0
    m.still = stillNew(0)
    m.stillFocus = 0
    m.scrub = scrubNew()
    m.hudNextFocused = false
    m.lastSavedPos = -10
    m.trackEntries = []
    initStory()
end sub

sub applyPlayerFonts()
    setFont(m.hudTitle, "font:MediumBoldSystemFont", 30)
    setFont(m.hudSub, "font:MediumSystemFont", 22)
    setFont(m.hudTime, "font:MediumSystemFont", 22)
    setFont(m.hudLeft, "font:MediumSystemFont", 22)
    setFont(m.hudHint, "font:SmallSystemFont", 18)
    setFont(m.hudState, "font:MediumSystemFont", 30)
    setFont(m.nextIn, "font:MediumSystemFont", 22)
    setFont(m.nextTitle, "font:MediumBoldSystemFont", 24)
    setFont(m.top.findNode("stillTitle"), "font:LargeBoldSystemFont", 44)
    setFont(m.top.findNode("trackTitle"), "font:MediumBoldSystemFont", 24)
    setListFonts(m.trackMenu, 22)
end sub

' ---------- starting and stopping ----------

' The episode after `item` in aired order, or invalid (a movie, the last
' episode, or a show the profile may not see).
function nextEpisodeOf(item as object) as dynamic
    if item.k <> "e" then return invalid
    sh = m.lib.byId[item.showId]
    if sh = invalid or not mayOpen(sh.id) then return invalid
    idx = showNextIndexAfter(m.lib, sh, showIndexOf(sh, item.id))
    if idx < 0 then return invalid
    return m.lib.byId[sh.eps[idx]]
end function

' Plays a title. A title from a /api/v1 server opens once ServerTask has its
' stream ticket (and its subtitles): the Video node then needs no header,
' and the controls show "Opening video..." meanwhile; Back leaves as ever.
sub startPlayback(item as object, resumeAt as integer, autoPlayed as boolean)
    if item = invalid or not mayOpen(item.id) then return
    endPlaybackSession()
    hideAll()
    m.view = "player"
    m.playing = { item: item, next: nextEpisodeOf(item), stream: invalid }
    m.lastSavedPos = -10
    m.card = nextCardNew()
    m.card.allowed = m.playing.next <> invalid
    m.nextCardNode.visible = false
    m.stillCard.visible = false
    m.trackLayer.visible = false
    m.hudNextFocused = false
    m.scrub = scrubNew()
    if autoPlayed then
        stillNoteAutoPlayed(m.still)
    else
        stillNoteInput(m.still, nowMs())
    end if

    if item.k = "e" then
        sh = m.lib.byId[item.showId]
        m.hudTitle.text = sh.title
        m.hudSub.text = episodeLabel(item) + "  ·  " + item.title
    else
        m.hudTitle.text = item.title
        subText = ""
        if item.year > 0 then subText = item.year.toStr()
        m.hudSub.text = subText
    end if
    m.playerLayer.visible = true
    m.hudNextBg.visible = m.playing.next <> invalid
    setNextHighlight()
    m.playerKeys.SetFocus(true)
    m.hudState.text = "Opening video..."
    m.hudState.visible = true
    m.playing.resumeAt = resumeAt
    if item.rid <> invalid and item.rid <> "" and m.lib.src = "api" then
        m.player.control = "stop"
        showHud()
        m.playing.ticket = m.serverSeq + 1
        serverRequest({ kind: "ticket", rid: item.rid, subs: item.sub <> "" })
        return
    end if
    openStream({ url: item.video, hlsUrl: "", subtitle: item.sub, fmt: item.fmt, triedHls: false })
end sub

' A /api/v1 title's ticket: open it, or say the server cannot be reached.
sub onTicket(res as object)
    if m.playing = invalid or m.playing.ticket <> res.id or m.playing.stream <> invalid then return
    if not res.ok then
        print "SCENE: no stream ticket ("; res.code; ")"
        if res.code = 401 or res.code = 403 then
            ' the token was revoked or never given: Settings pairs again
            m.player.control = "stop"
            m.hudState.text = "The server did not let this TV play. Pair it again in Settings."
            m.hudState.visible = true
            m.scanner.kick = true
            showHud()
            return
        end if
        playerUnreachable()
        return
    end if
    item = m.playing.item
    cfg = loadSettings()
    fmt = item.fmt
    url = res.url
    ' Stereo (the server converts), or a container the TV does not open
    if res.hlsUrl <> "" and (cfg.audio = "stereo" or fmt = "hls") then
        url = res.hlsUrl
        fmt = "hls"
    end if
    openStream({ url: url, hlsUrl: res.hlsUrl, subtitle: res.subtitle, fmt: fmt, triedHls: fmt = "hls" })
end sub

' Opens the file the player has: { url, hlsUrl, subtitle, fmt, triedHls }.
sub openStream(stream as object)
    item = m.playing.item
    resumeAt = m.playing.resumeAt
    m.playing.stream = stream
    c = CreateObject("roSGNode", "ContentNode")
    c.url = stream.url
    c.streamformat = stream.fmt
    if item.k = "e" then
        c.title = m.lib.byId[item.showId].title
    else
        c.title = item.title
    end if
    if stream.subtitle <> invalid and stream.subtitle <> "" then c.SubtitleTracks = [{ Language: "eng", Description: "English", TrackName: stream.subtitle }]
    applyCaptionDefault(stream)
    isStory = storyPrepare(item, resumeAt)
    m.player.content = c
    ' Every new file starts playing, whatever the last one was doing.
    m.player.control = "play"
    ' A seek, not PlayStart: PlayStart would stop the viewer rewinding past
    ' the resume point.
    if isStory then
        storyBegin()
    else if resumeAt > 0 then
        m.player.seek = resumeAt
    end if
    showHud()
    print "SCENE: play "; setRedact(stream.url, []); " resume="; resumeAt
end sub

' Subtitles as Settings has them for a title that opens: "on" turns on its
' subtitles when there are some, "off" turns them off, "last" leaves them as
' the TV has them. The track menu changes them while it plays.
sub applyCaptionDefault(stream as object)
    cfg = loadSettings()
    if cfg.cc = "on" and stream.subtitle <> invalid and stream.subtitle <> "" then
        m.player.subtitleTrack = stream.subtitle
        m.player.globalCaptionMode = "On"
    else if cfg.cc = "off" then
        m.player.globalCaptionMode = "Off"
    end if
end sub

sub playerUnreachable()
    m.player.control = "stop"
    name = m.status.name
    if name = invalid or name = "" then name = "the iMac's library"
    m.hudState.text = "Can't reach " + name + " right now. Marquee is looking for it again."
    m.hudState.visible = true
    m.scanner.kick = true
    showHud()
end sub

' Records where the film got to (a stop before 120 s keeps an older point).
sub recordPosition()
    if m.playing = invalid then return
    if m.story <> invalid then
        ' A story saves its own place; one not yet known saves nothing.
        storySaveNow(true)
        return
    end if
    playPos = Int(m.player.position)
    dur = Int(m.player.duration)
    if wsRecord(m.ws, m.playing.item.id, playPos, dur, nowSecs()) then saveWatch(true)
end sub

sub endPlaybackSession()
    if m.playing <> invalid then recordPosition()
    storyEndSession()
    m.scrubTimer.control = "stop"
    m.hudTimer.control = "stop"
    m.player.control = "stop"
    m.playing = invalid
end sub

' Leaves the player for the screen it was opened from.
sub stopPlayback()
    endPlaybackSession()
    m.playerLayer.visible = false
    m.hud.visible = false
    m.hudState.visible = false
    popView()
end sub

' The end of the last episode returns to its show page.
sub stopToShowPage(sh as object)
    endPlaybackSession()
    m.playerLayer.visible = false
    m.hud.visible = false
    m.hudState.visible = false
    if m.stack.Count() > 0 and m.stack[m.stack.Count() - 1].view = "show" and m.stack[m.stack.Count() - 1].showId = sh.id then
        popView()
    else
        showShowPage(sh, invalid, invalid)
    end if
end sub

sub playNext(autoPlayed as boolean)
    if m.playing = invalid or m.playing.next = invalid then return
    nxt = m.playing.next
    recordPosition()
    ' The next episode opens at its own saved position.
    startPlayback(nxt, wsResumeAt(m.ws, nxt.id), autoPlayed)
end sub

' ---------- the film's reports ----------

sub onPlayerState()
    st = m.player.state
    if m.playing = invalid then return
    if st <> "playing" then m.storyTimer.control = "stop"
    if st = "playing" then
        m.hudState.visible = false
        m.scrub.paused = false
    else if st = "paused" then
        m.scrub.paused = true
        recordPosition()
        showHud()
    else if st = "buffering" then
        m.hudState.text = "Loading..."
        m.hudState.visible = true
    else if st = "error" then
        code = m.player.errorCode
        print "SCENE: player error "; code; " "; setRedact(m.player.errorMsg, [])
        m.player.control = "stop"
        stream = m.playing.stream
        if playerErrorIsNetwork(code, m.player.errorInfo) then
            playerUnreachable()
            return
        end if
        if stream <> invalid and not stream.triedHls and stream.hlsUrl <> "" then
            ' The TV cannot decode it (DTS audio, an odd codec): the server's
            ' stereo conversion, from where it was.
            at = Int(m.player.position)
            if at > m.playing.resumeAt then m.playing.resumeAt = at
            print "SCENE: the TV cannot play the file; the server converts it"
            openStream({ url: stream.hlsUrl, hlsUrl: stream.hlsUrl, subtitle: stream.subtitle, fmt: "hls", triedHls: true })
            return
        end if
        m.hudState.text = "This file would not play (codec not supported by the TV)."
        m.hudState.visible = true
        showHud()
    else if st = "finished" then
        onEnded()
    end if
end sub

' A Video error is the server's, not the file's, when errorCode is -1
' (network) or -2 (timeout) or errorInfo says http (SceneGraph's 0 means no
' error).
function playerErrorIsNetwork(code as dynamic, info as dynamic) as boolean
    if code = -1 or code = -2 then return true
    return info <> invalid and info.category = "http"
end function

sub onEnded()
    if m.story <> invalid then
        ' The master's last frame: the end of the film.
        storyFilmEnd()
        return
    end if
    item = m.playing.item
    dur = Int(m.player.duration)
    wsFinished(m.ws, item.id, dur, nowSecs())
    saveWatch(true)
    m.nextCardNode.visible = false
    if m.playing.next <> invalid then
        if stillDue(m.still, nowMs()) then
            showStill()
        else
            playNext(true)
        end if
    else if item.k = "e" then
        stopToShowPage(m.lib.byId[item.showId])
    else
        m.playing = invalid
        stopPlayback()
    end if
end sub

sub onPlayerPosition()
    if m.playing = invalid then return
    if m.story <> invalid then
        storyOnPosition()
        if m.playing = invalid or m.story = invalid then return
        m.scrub.position = clockPos()
        m.scrub.duration = clockDur()
        if m.player.position > 0 then m.hudState.visible = false
        if m.hud.visible and not m.scrub.scrubbing then drawProgress(clockPos(), clockDur())
        return
    end if
    playPos = m.player.position
    dur = m.player.duration
    m.scrub.position = playPos
    m.scrub.duration = dur
    if playPos > 0 then m.hudState.visible = false
    if Int(playPos) - m.lastSavedPos >= 10 then
        m.lastSavedPos = Int(playPos)
        if wsRecord(m.ws, m.playing.item.id, Int(playPos), Int(dur), nowSecs()) then saveWatch(false)
    end if
    if nextCardUpdate(m.card, playPos, dur) then updateNextCard()
    if m.hud.visible and not m.scrub.scrubbing then drawProgress(playPos, dur)
end sub

sub drawProgress(playPos as double, dur as double)
    w = 0
    if dur > 0 then w = Int(1160 * playPos / dur)
    if w > 1160 then w = 1160
    if w < 0 then w = 0
    m.hudBar.width = w
    m.hudScrub.translation = [60 + w - 2, 612]
    m.hudTime.text = fmtTime(playPos) + " / " + fmtTime(dur)
    left = dur - playPos
    if left < 0 then left = 0
    m.hudLeft.text = "-" + fmtTime(left)
end sub

' ---------- the controls ----------

sub showHud()
    if storyChoiceShown() then return
    m.hud.visible = true
    drawProgress(clockPos(), clockDur())
    m.hudTimer.control = "stop"
    m.hudTimer.control = "start"
end sub

sub onHudTimer()
    ' The controls stay while paused, while a menu is open, while a scrub runs
    ' and while the Next Episode control holds the remote.
    if m.player.state = "paused" or m.trackLayer.visible or m.scrub.scrubbing or m.hudNextFocused then
        m.hudTimer.control = "start"
        return
    end if
    m.hud.visible = false
end sub

sub hideHud()
    m.hud.visible = false
    m.hudNextFocused = false
    setNextHighlight()
end sub

sub setNextHighlight()
    if m.hudNextFocused then
        m.hudNextBg.color = "0xd4af5cFF"
        m.top.findNode("hudNext").color = "0x0d0b1aFF"
    else
        m.hudNextBg.color = "0x1a1525FF"
        m.top.findNode("hudNext").color = "0xf5f0ebFF"
    end if
end sub

sub togglePause()
    if m.player.state = "paused" then
        m.player.control = "resume"
    else if m.player.state = "playing" or m.player.state = "buffering" then
        m.player.control = "pause"
    end if
    showHud()
end sub

sub seekTo(target as double)
    if m.story <> invalid then
        if storyActive() then storySeekView(target)
        return
    end if
    dur = m.player.duration
    if target < 0 then target = 0
    if dur > 0 and target > dur - 1 then target = dur - 1
    m.player.seek = target
    m.scrub.position = target
    nextCardUpdate(m.card, target, dur)
    updateNextCard()
    drawProgress(target, dur)
end sub

sub applyScrubAction(a as dynamic)
    if a = invalid then return
    if a.kind = "begin" then
        if m.player.state = "playing" then m.player.control = "pause"
        m.hudScrub.visible = true
        drawProgress(a.target, clockDur())
    else if a.kind = "preview" then
        drawProgress(a.target, clockDur())
    else if a.kind = "skip" then
        ' a tap, not a hold: nothing left for the scrub timer to poll
        m.scrubTimer.control = "stop"
        seekTo(clockPos() + a.by)
    else if a.kind = "seek" then
        m.scrubTimer.control = "stop"
        m.hudScrub.visible = false
        seekTo(a.to)
        if a.resume then m.player.control = "resume"
    else if a.kind = "cancel" then
        m.scrubTimer.control = "stop"
        m.hudScrub.visible = false
        if a.resume then m.player.control = "resume"
    end if
end sub

sub onScrubTimer()
    applyScrubAction(scrubPoll(m.scrub, nowMs()))
end sub

' ---------- next-episode card ----------

sub updateNextCard()
    shown = m.card.shown and not m.stillCard.visible
    if shown and not m.nextCardNode.visible then
        ' A hold that was scrubbing when the card came up ends where it was.
        applyScrubAction(scrubCancel(m.scrub))
        m.cardFocus = 0
        nxt = m.playing.next
        m.nextTitle.text = episodeLabel(nxt) + "  ·  " + nxt.title
        drawCardFocus()
    end if
    m.nextCardNode.visible = shown
    if shown then m.nextIn.text = "Next episode in " + m.card.secondsLeft.toStr()
end sub

sub drawCardFocus()
    if m.cardFocus = 0 then
        m.nextPlayBg.color = "0xd4af5cFF"
        m.top.findNode("nextPlay").color = "0x0d0b1aFF"
        m.nextHideBg.color = "0x2a2238FF"
        m.top.findNode("nextHide").color = "0xf5f0ebFF"
    else
        m.nextPlayBg.color = "0x2a2238FF"
        m.top.findNode("nextPlay").color = "0xf5f0ebFF"
        m.nextHideBg.color = "0xd4af5cFF"
        m.top.findNode("nextHide").color = "0x0d0b1aFF"
    end if
end sub

' Hide keeps the card away for this episode; the next one still plays at the
' end.
sub hideNextCard()
    nextCardHide(m.card)
    m.nextCardNode.visible = false
end sub

' ---------- Still watching? ----------

sub showStill()
    m.player.control = "stop"
    m.hud.visible = false
    m.stillFocus = 0
    drawStillFocus()
    m.stillCard.visible = true
end sub

sub drawStillFocus()
    if m.stillFocus = 0 then
        m.stillContinueBg.color = "0xd4af5cFF"
        m.top.findNode("stillContinue").color = "0x0d0b1aFF"
        m.stillStopBg.color = "0x2a2238FF"
        m.top.findNode("stillStop").color = "0xf5f0ebFF"
    else
        m.stillContinueBg.color = "0x2a2238FF"
        m.top.findNode("stillContinue").color = "0xf5f0ebFF"
        m.stillStopBg.color = "0xd4af5cFF"
        m.top.findNode("stillStop").color = "0x0d0b1aFF"
    end if
end sub

sub stillChoose(cont as boolean)
    m.stillCard.visible = false
    if cont then
        playNext(false)
    else
        item = m.playing.item
        if item.k = "e" then
            stopToShowPage(m.lib.byId[item.showId])
        else
            stopPlayback()
        end if
    end if
end sub

' ---------- audio and subtitles ----------

sub openTrackMenu()
    applyScrubAction(scrubCancel(m.scrub))
    content = CreateObject("roSGNode", "ContentNode")
    m.trackEntries = []
    audio = m.player.availableAudioTracks
    current = m.player.currentAudioTrack
    if audio <> invalid then
        for each tr in audio
            name = trackLabel(tr.Name)
            if name = "" then name = trackLabel(tr.Language)
            if name = invalid or name = "" then name = "Track " + (m.trackEntries.Count() + 1).toStr()
            mark = "   "
            if tr.Track = current then mark = "✓ "
            addTrackEntry(content, mark + "Audio: " + name, { kind: "audio", track: tr.Track })
        end for
    end if
    subs = m.player.availableSubtitleTracks
    captionsOn = m.player.globalCaptionMode = "On"
    mark = "   "
    if not captionsOn then mark = "✓ "
    addTrackEntry(content, mark + "Subtitles: Off", { kind: "subOff" })
    if subs <> invalid then
        n = 0
        for each tr in subs
            n = n + 1
            name = trackLabel(tr.Description)
            if name = "" then name = trackLabel(tr.Language)
            if name = invalid or name = "" then name = "Track " + n.toStr()
            mark = "   "
            if captionsOn and tr.TrackName = m.player.subtitleTrack then mark = "✓ "
            addTrackEntry(content, mark + "Subtitles: " + name, { kind: "sub", track: tr.TrackName })
        end for
    end if
    m.trackMenu.content = content
    m.trackLayer.visible = true
    m.trackMenu.jumpToItem = 0
    m.trackMenu.SetFocus(true)
    showHud()
end sub

sub addTrackEntry(content as object, label as string, entry as object)
    n = CreateObject("roSGNode", "ContentNode")
    n.title = label
    content.AppendChild(n)
    m.trackEntries.Push(entry)
end sub

sub onTrackSelected()
    idx = m.trackMenu.itemSelected
    if idx < 0 or idx >= m.trackEntries.Count() then return
    e = m.trackEntries[idx]
    if e.kind = "audio" then
        m.player.audioTrack = e.track
    else if e.kind = "subOff" then
        m.player.globalCaptionMode = "Off"
    else if e.kind = "sub" then
        m.player.subtitleTrack = e.track
        m.player.globalCaptionMode = "On"
    end if
    closeTrackMenu()
end sub

sub closeTrackMenu()
    m.trackLayer.visible = false
    m.playerKeys.SetFocus(true)
end sub

' ---------- the remote ----------

function playerKey(key as string, press as boolean) as boolean
    if press then stillNoteInput(m.still, nowMs())
    ' A key let go ends a hold, whatever came up meanwhile.
    if not press then
        if key = "left" or key = "right" then
            dir = 1
            if key = "left" then dir = -1
            applyScrubAction(scrubRelease(m.scrub, dir, nowMs()))
        end if
        return true
    end if

    if m.stillCard.visible then
        if key = "left" or key = "right" or key = "up" or key = "down" then
            m.stillFocus = 1 - m.stillFocus
            drawStillFocus()
        else if key = "OK" or key = "play" then
            stillChoose(m.stillFocus = 0)
        else if key = "back" then
            stillChoose(false)
        end if
        return true
    end if

    if m.trackLayer.visible then
        if key = "back" or key = "options" then closeTrackMenu()
        return true
    end if

    ' The choices of an interactive film take the arrows and OK while they
    ' show.
    if storyChoiceShown() and storyKey(key) then return true

    if m.nextCardNode.visible then
        ' The card takes the keys while it is up, so a press acts on it alone.
        if key = "left" or key = "right" then
            m.cardFocus = 1 - m.cardFocus
            drawCardFocus()
        else if key = "OK" then
            if m.cardFocus = 0 then
                playNext(false)
            else
                hideNextCard()
            end if
        else if key = "back" then
            hideNextCard()
        else if key = "play" then
            togglePause()
        end if
        return true
    end if

    if key = "back" then
        if m.scrub.latched then
            applyScrubAction(scrubCancel(m.scrub))
        else if m.hud.visible then
            hideHud()
        else
            stopPlayback()
        end if
        return true
    end if

    if key = "left" or key = "right" then
        if m.hudNextFocused then
            m.hudNextFocused = false
            setNextHighlight()
        end if
        dir = 1
        if key = "left" then dir = -1
        scrubPress(m.scrub, dir, nowMs())
        m.scrubTimer.control = "start"
        showHud()
        return true
    end if
    if key = "rewind" or key = "fastforward" then
        dir = 1
        if key = "rewind" then dir = -1
        applyScrubAction(scrubLatch(m.scrub, dir, nowMs()))
        m.scrubTimer.control = "start"
        showHud()
        return true
    end if
    if key = "replay" then
        seekTo(clockPos() - 10)
        showHud()
        return true
    end if
    if key = "OK" or key = "play" then
        if m.scrub.latched then
            applyScrubAction(scrubCommit(m.scrub))
        else if key = "OK" and m.hudNextFocused and m.hud.visible then
            playNext(false)
        else
            togglePause()
        end if
        return true
    end if
    if key = "down" then
        if m.hud.visible and m.playing <> invalid and m.playing.next <> invalid then
            m.hudNextFocused = true
            setNextHighlight()
        end if
        showHud()
        return true
    end if
    if key = "up" then
        ' On a Roku TV the system takes * during playback for its own
        ' picture menu, so Up on the open controls is the way in there.
        if m.hud.visible and not m.hudNextFocused then
            openTrackMenu()
            return true
        end if
        m.hudNextFocused = false
        setNextHighlight()
        showHud()
        return true
    end if
    if key = "options" then
        openTrackMenu()
        return true
    end if
    return true
end function
