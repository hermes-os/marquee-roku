' Settings, from the Settings tile in the top row (or * while the channel is
' still looking for a library): where the library comes from, pairing with a
' server, the connection test, and how titles play.
'
'   Library            Automatic (the home network's media server, found by
'                      itself) or a saved server: a Tailscale address
'                      (http://100.x.y.z:8420, or a LAN address a Tailscale
'                      subnet router reaches), an HTTPS tunnel, or a DLNA
'                      server's address. Roku runs no VPN client, so the
'                      Tailscale side is the router's or the tunnel's.
'   Pair with a code   the 6-digit code the server shows (Marquee's server) or
'                      makes for this TV (Tape Machine): nobody types a token.
'   Enter a token      the fallback, typed once; never shown again.
'   Test connection    reachable or not, what server, paired or not, how many
'                      movies and shows, and how long it took to answer.
'   Subtitles / Audio  subtitles on when a title opens; Stereo plays through
'                      the server's conversion for speakers that cannot take
'                      DTS or surround.
'   Refresh catalog    reads the whole library again; progress stays.
'
' All network work is ServerTask's; this file only reads and writes the
' settings (Settings.brs) and never holds a token longer than a dialog does.
' A Kids profile sees the source and the connection test only.

sub initSettings()
    m.settingsGroup = m.top.findNode("settings")
    m.settingsList = m.top.findNode("settingsList")
    m.settingsInfoTitle = m.top.findNode("settingsInfoTitle")
    m.settingsInfo = m.top.findNode("settingsInfo")
    m.settingsHint = m.top.findNode("settingsHint")
    m.settingsList.observeField("itemSelected", "onSettingsSelected")
    m.settingsList.observeField("itemFocused", "onSettingsFocused")
    m.settingsPage = "main"
    m.settingsActions = []
    m.settingsDialog = invalid
    m.settingsWait = {}
    m.settingsNote = ""
    m.testResult = invalid
    m.settingsFromBoot = false
    m.pairing = invalid
end sub

sub applySettingsFonts()
    setListFonts(m.settingsList, 24)
    setFont(m.settingsInfoTitle, "font:MediumBoldSystemFont", 26)
    setFont(m.settingsInfo, "font:SmallSystemFont", 22)
    setFont(m.settingsHint, "font:SmallSystemFont", 20)
end sub

function loadSettings() as object
    return setLoad(regStore("mq-settings"))
end function

' Saves the settings; a change of library source sends CatalogTask to it.
sub saveSettings(cfg as object, rescan as boolean)
    setSave(regStore("mq-settings"), cfg)
    if rescan then
        m.testResult = invalid
        m.scanner.config = m.scanner.config + 1
    end if
end sub

sub openSettings(fromBoot as boolean)
    if m.view <> "settings" and not fromBoot then pushView()
    m.settingsFromBoot = fromBoot
    m.view = "settings"
    print "SCENE: settings"
    hideAll()
    m.heroTimer.control = "stop"
    m.crumb.text = "Settings"
    setPosterUri(m.backdrop, "")
    m.hintLbl.text = ""
    m.settingsPage = "main"
    m.settingsNote = ""
    m.settingsGroup.visible = true
    drawSettings(0)
    m.settingsList.SetFocus(true)
end sub

sub leaveSettings()
    m.settingsGroup.visible = false
    if m.settingsFromBoot then
        m.view = "boot"
        m.crumb.text = ""
        updateNetState()
        m.stateLbl.visible = true
        if m.lib <> invalid and m.profiles <> invalid then startAfterLibrary()
        return
    end if
    popView()
end sub

function settingsKids() as boolean
    return m.profile <> invalid and m.profile.mat = 0
end function

function sourceLabel(cfg as object) as string
    rec = setCurrent(cfg)
    if rec = invalid then return "Automatic (home network)"
    return setServerLabel(rec)
end function

sub addSetting(content as object, label as string, act as string, url as string)
    n = CreateObject("roSGNode", "ContentNode")
    n.title = label
    content.AppendChild(n)
    m.settingsActions.Push({ act: act, url: url })
end sub

sub drawSettings(focusIdx as integer)
    cfg = loadSettings()
    rec = setCurrent(cfg)
    kids = settingsKids()
    content = CreateObject("roSGNode", "ContentNode")
    m.settingsActions = []
    if m.settingsPage = "source" then
        mark = "   "
        if rec = invalid then mark = "✓ "
        addSetting(content, mark + "Automatic: home network (DLNA)", "auto", "")
        for each s in cfg.servers
            mark = "   "
            if rec <> invalid and rec.url = s.url then mark = "✓ "
            addSetting(content, mark + setServerLabel(s), "use", s.url)
        end for
        if cfg.servers.Count() < setMaxServers() then addSetting(content, "Add a server address...", "add", "")
    else
        act = "source"
        if kids then act = "none"
        addSetting(content, "Library: " + sourceLabel(cfg), act, "")
        if not kids and rec <> invalid and rec.kind <> "dlna" then
            addSetting(content, "Pair with a code", "pair", rec.url)
            addSetting(content, "Enter a device token", "token", rec.url)
        end if
        addSetting(content, "Test connection", "test", "")
        if not kids then
            cc = "As last set"
            if cfg.cc = "on" then cc = "On"
            if cfg.cc = "off" then cc = "Off"
            addSetting(content, "Subtitles when a title opens: " + cc, "cc", "")
            audio = "Original"
            if cfg.audio = "stereo" then audio = "Stereo (the server converts)"
            addSetting(content, "Audio: " + audio, "audio", "")
            addSetting(content, "Refresh catalog cache", "refresh", "")
            if rec <> invalid then addSetting(content, "Forget this server", "forget", rec.url)
        end if
    end if
    m.settingsList.content = content
    if focusIdx >= m.settingsActions.Count() then focusIdx = m.settingsActions.Count() - 1
    if focusIdx < 0 then focusIdx = 0
    m.settingsList.jumpToItem = focusIdx
    drawSettingsInfo(cfg)
end sub

' The panel beside the list: the source, its state, the last test.
sub drawSettingsInfo(cfg as object)
    lines = []
    if m.settingsPage = "source" then
        m.settingsInfoTitle.text = "Library source"
        lines.Push("Automatic finds the media server on the home network by itself.")
        lines.Push("Away from home, add the server's address: its Tailscale address (http://100.x.y.z:8420) through a Tailscale subnet router, a LAN address the router reaches, or an HTTPS tunnel. Roku cannot run Tailscale itself.")
        lines.Push("A Marquee or Tape Machine server pairs with a 6-digit code; a DLNA server needs none.")
        m.settingsInfo.text = lines.Join(Chr(10) + Chr(10))
        m.settingsHint.text = "OK to choose   ·   Back to return"
        return
    end if
    m.settingsInfoTitle.text = sourceLabel(cfg)
    notice = libraryNotice(m.status)
    if notice <> "" then
        lines.Push(notice)
    else if m.status.state = "ok" then
        lines.Push("Connected.")
    else if m.status.state = "searching" then
        lines.Push("Connecting...")
    end if
    if m.cat <> invalid then
        eps = 0
        for each sh in m.cat.shows
            for each season in sh.seasons
                eps = eps + season.eps.Count()
            end for
        end for
        where = ""
        if m.cat.fromCache = true then where = " (kept on this TV)"
        lines.Push("Library: " + m.cat.movies.Count().ToStr() + " movies, " + m.cat.shows.Count().ToStr() + " shows, " + eps.ToStr() + " episodes" + where + ".")
    end if
    if m.testResult <> invalid then
        lines.Push(probeText(m.testResult))
    end if
    if m.settingsNote <> "" then lines.Push(m.settingsNote)
    if settingsKids() then lines.Push("A grown-up profile changes these settings.")
    m.settingsInfo.text = lines.Join(Chr(10) + Chr(10))
    m.settingsHint.text = "OK to choose   ·   Back to leave Settings"
end sub

' A connection test's readout: reachability, the server, pairing, the
' library's size and the time it took to answer.
function probeText(p as object) as string
    out = []
    if not p.reach then
        out.Push("Test: no answer.")
        if p.error <> "" then out.Push(p.error)
        return out.Join(" ")
    end if
    out.Push("Test: reachable in " + p.ms.ToStr() + " ms.")
    if p.kind = "dlna" then
        out.Push("DLNA media server " + Chr(34) + p.name + Chr(34) + ".")
    else if p.kind = "api" then
        what = rmServerTitle(p.server)
        if p.version <> "" then what = what + " " + p.version
        if p.name <> "" then what = what + ", " + Chr(34) + p.name + Chr(34)
        out.Push(what + ".")
        if p.auth = "needed" then out.Push("Not paired yet: choose Pair with a code.")
        if p.auth = "refused" then out.Push("The server refused this TV's token: pair again.")
        if p.auth = "ok" then
            if p.scope = "kids" then
                out.Push("Paired (Kids titles only).")
            else
                out.Push("Paired.")
            end if
        end if
        if p.movies >= 0 then out.Push(p.movies.ToStr() + " movies, " + p.shows.ToStr() + " shows (" + p.episodes.ToStr() + " episodes).")
    else
        out.Push("Not a Marquee or DLNA media server.")
    end if
    if p.error <> "" then out.Push(p.error)
    return out.Join(" ")
end function

function settingsKey(key as string) as boolean
    if key = "back" then
        if m.settingsPage <> "main" then
            m.settingsPage = "main"
            drawSettings(0)
        else
            leaveSettings()
        end if
        return true
    end if
    return false
end function

sub onSettingsFocused()
    ' where the remote rests, for the console and the end-to-end test
    if m.view = "settings" then print "SCENE: settings focus " + m.settingsPage + " " + m.settingsList.itemFocused.ToStr()
end sub

sub onSettingsSelected()
    idx = m.settingsList.itemSelected
    if idx < 0 or idx >= m.settingsActions.Count() then return
    a = m.settingsActions[idx]
    if a.act = "source" then
        m.settingsPage = "source"
        drawSettings(0)
    else if a.act = "auto" then
        cfg = loadSettings()
        cfg.mode = "auto"
        cfg.cur = ""
        saveSettings(cfg, true)
        m.settingsPage = "main"
        m.settingsNote = "Looking for the media server on the home network."
        drawSettings(0)
    else if a.act = "use" then
        cfg = loadSettings()
        rec = setFind(cfg, a.url)
        if rec <> invalid then
            setUse(cfg, rec)
            saveSettings(cfg, true)
        end if
        m.settingsPage = "main"
        drawSettings(0)
        runTest()
    else if a.act = "add" then
        askAddress()
    else if a.act = "pair" then
        startPairing(a.url)
    else if a.act = "token" then
        askToken(a.url)
    else if a.act = "test" then
        runTest()
    else if a.act = "cc" then
        cfg = loadSettings()
        if cfg.cc = "last" then
            cfg.cc = "on"
        else if cfg.cc = "on" then
            cfg.cc = "off"
        else
            cfg.cc = "last"
        end if
        saveSettings(cfg, false)
        drawSettings(idx)
    else if a.act = "audio" then
        cfg = loadSettings()
        if cfg.audio = "stereo" then
            cfg.audio = "original"
        else
            cfg.audio = "stereo"
        end if
        saveSettings(cfg, false)
        drawSettings(idx)
    else if a.act = "refresh" then
        m.scanner.refresh = true
        m.artTask.reset = true
        m.settingsNote = "Reading the whole library again. Watch progress stays."
        drawSettings(idx)
    else if a.act = "forget" then
        confirmForget(a.url)
    end if
end sub

' ---------- the connection test ----------

sub runTest()
    cfg = loadSettings()
    if setCurrent(cfg) = invalid then
        ' automatic: the scan is the test
        m.testResult = invalid
        m.settingsNote = ""
        drawSettings(m.settingsList.itemFocused)
        return
    end if
    m.settingsNote = "Testing the connection..."
    drawSettingsInfo(cfg)
    serverRequest({ kind: "test" })
end sub

' ---------- dialogs ----------

sub showSettingsDialog(d as object, handler as string)
    d.observeField("buttonSelected", handler)
    ' Back closes a dialog without a button
    d.observeField("wasClosed", "onSettingsDialogClosed")
    m.settingsDialog = d
    m.top.dialog = d
end sub

function closeSettingsDialog() as object
    d = m.settingsDialog
    m.settingsDialog = invalid
    if d <> invalid then
        d.unobserveField("buttonSelected")
        d.unobserveField("wasClosed")
        d.close = true
    end if
    return d
end function

sub onSettingsDialogClosed(ev as object)
    d = m.settingsDialog
    if d <> invalid and d.isSameNode(ev.getRoSGNode()) then
        d.unobserveField("buttonSelected")
        m.settingsDialog = invalid
    end if
end sub

sub settingsMessage(title as string, text as string)
    d = CreateObject("roSGNode", "StandardMessageDialog")
    d.title = title
    d.message = [text]
    d.buttons = ["OK"]
    showSettingsDialog(d, "onSettingsMessageButton")
end sub

sub onSettingsMessageButton()
    closeSettingsDialog()
end sub

sub askAddress()
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = "Server address"
    d.message = ["Tailscale: http://100.x.y.z:8420", "Tunnel: https://marquee.example.com", "DLNA: http://192.168.1.20:8200"]
    d.text = "http://"
    d.buttons = ["Save", "Cancel"]
    showSettingsDialog(d, "onAddressButton")
end sub

sub onAddressButton()
    d = m.settingsDialog
    text = ""
    if d.buttonSelected = 0 then text = d.text
    closeSettingsDialog()
    if text = "" then return
    norm = setNormalizeUrl(text)
    if not norm.ok then
        settingsMessage("That address won't work", norm.error)
        return
    end if
    cfg = loadSettings()
    setUse(cfg, { url: norm.url, name: "", kind: "", tok: "", scope: "" })
    saveSettings(cfg, true)
    print "SCENE: settings server "; setHostLabel(norm.url)
    m.settingsPage = "main"
    drawSettings(0)
    runTest()
end sub

sub startPairing(url as string)
    m.pairing = { url: url, pairingId: "", started: false }
    m.settingsNote = "Asking " + setHostLabel(url) + " for a pairing code..."
    drawSettingsInfo(loadSettings())
    serverRequest({ kind: "pairstart", url: url })
end sub

sub askCode()
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = "Pairing code"
    if m.pairing.started then
        d.message = ["Enter the 6-digit code the server shows."]
    else
        d.message = ["Make a pairing code for this TV in Tape Machine (or on a paired phone), then enter its 6 digits."]
    end if
    d.text = ""
    d.buttons = ["Pair", "Cancel"]
    showSettingsDialog(d, "onCodeButton")
end sub

sub onCodeButton()
    d = m.settingsDialog
    code = ""
    if d.buttonSelected = 0 then code = d.text
    closeSettingsDialog()
    if code = "" or m.pairing = invalid then return
    if setPairCode(code) = "" then
        settingsMessage("Pairing code", "A pairing code is 6 digits.")
        return
    end if
    m.settingsNote = "Pairing..."
    drawSettingsInfo(loadSettings())
    serverRequest({ kind: "pairclaim", url: m.pairing.url, code: code, pairingId: m.pairing.pairingId })
end sub

sub askToken(url as string)
    m.tokenUrl = url
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = "Device token"
    d.message = ["The token from the server's list of devices. It is kept on this TV and never shown again."]
    d.text = ""
    if d.textEditBox <> invalid then d.textEditBox.secureMode = true
    d.buttons = ["Save", "Cancel"]
    showSettingsDialog(d, "onTokenButton")
end sub

sub onTokenButton()
    d = m.settingsDialog
    tok = ""
    if d.buttonSelected = 0 then tok = d.text.Trim()
    d.text = ""
    closeSettingsDialog()
    if tok = "" then return
    m.settingsNote = "Checking the token..."
    drawSettingsInfo(loadSettings())
    serverRequest({ kind: "token", url: m.tokenUrl, tok: tok })
end sub

sub confirmForget(url as string)
    m.forgetUrl = url
    d = CreateObject("roSGNode", "StandardMessageDialog")
    d.title = "Forget " + setHostLabel(url) + "?"
    d.message = ["Its address and this TV's token go. The library on screen and your watch progress stay."]
    d.buttons = ["Cancel", "Forget"]
    showSettingsDialog(d, "onForgetButton")
end sub

sub onForgetButton()
    d = m.settingsDialog
    doIt = d.buttonSelected = 1
    closeSettingsDialog()
    if not doIt then return
    cfg = loadSettings()
    setForget(cfg, m.forgetUrl)
    saveSettings(cfg, true)
    m.settingsNote = ""
    drawSettings(0)
end sub

' ---------- ServerTask answers ----------

sub onSettingsResponse(res as object)
    if m.view <> "settings" and res.kind <> "test" then return
    if res.kind = "test" then
        if res.probe = invalid then return
        m.settingsNote = ""
        m.testResult = res.probe
        print "SCENE: test "; setHostLabel(res.url); " reach="; res.probe.reach; " kind="; res.probe.kind; " auth="; res.probe.auth; " movies="; res.probe.movies; " shows="; res.probe.shows
        p = res.probe
        cfg = loadSettings()
        rec = setFind(cfg, res.url)
        if rec <> invalid and p.reach and p.kind <> "" then
            kindChanged = rec.kind <> p.kind
            rec.kind = p.kind
            if p.name <> "" then rec.name = Left(p.name, 40)
            if p.scope <> "" then rec.scope = p.scope
            saveSettings(cfg, kindChanged)
        end if
        if m.view = "settings" then
            drawSettings(m.settingsList.itemFocused)
            ' a new server that wants pairing: straight to the code
            if p.kind = "api" and p.auth = "needed" and m.settingsDialog = invalid then startPairing(res.url)
        end if
    else if res.kind = "pairstart" then
        if m.pairing = invalid or m.pairing.url <> res.url then return
        m.pairing.started = res.started = true
        m.pairing.pairingId = res.pairingId
        m.settingsNote = ""
        drawSettingsInfo(loadSettings())
        askCode()
    else if res.kind = "pairclaim" or res.kind = "token" then
        if res.ok then
            m.settingsNote = "Paired with " + setHostLabel(res.url) + ". Reading its library..."
            m.scanner.config = m.scanner.config + 1
            drawSettings(m.settingsList.itemFocused)
            runTest()
        else
            m.settingsNote = ""
            drawSettingsInfo(loadSettings())
            settingsMessage("Not paired", res.error)
        end if
    end if
end sub
