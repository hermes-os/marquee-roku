' MarqueeScene: the shell. It owns the catalog, the library the LibraryTask
' builds, the profiles and the active profile's watch progress, the view
' stack and the remote. Browse.brs, Details.brs, PlayerUi.brs and
' ProfilesUi.brs hold the screens.
'
' Views (m.view): "boot", "picker", "home", "movies", "shows", "search",
' "show", "detail", "player". Back walks m.stack; Back on Home leaves the
' channel.

sub init()
    m.rows = m.top.findNode("rows")
    m.stateLbl = m.top.findNode("stateLbl")
    m.hintLbl = m.top.findNode("hintLbl")
    m.crumb = m.top.findNode("crumb")
    m.clockLbl = m.top.findNode("clockLbl")
    m.backdrop = m.top.findNode("backdrop")
    m.searchStatus = m.top.findNode("searchStatus")
    m.netLbl = m.top.findNode("netLbl")
    m.status = { state: "searching", name: "" }

    m.uptime = CreateObject("roTimespan")
    m.cat = invalid
    m.lib = invalid
    m.vis = invalid
    m.view = "boot"
    m.stack = []
    m.reqSeq = 0
    m.awaiting = {}
    m.focusMemo = {}
    m.wsDirty = false
    m.lastFlushMs = 0

    initProfiles()
    initBrowse()
    initDetails()
    initPlayer()

    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 30
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTick")
    m.clockTimer.control = "start"
    onClockTick()
    applyFonts()

    m.libTask = CreateObject("roSGNode", "LibraryTask")
    m.libTask.observeField("lib", "onLib")
    m.libTask.observeField("response", "onLibResponse")
    m.libTask.control = "run"

    m.metaTask = CreateObject("roSGNode", "MetadataTask")
    m.metaTask.observeField("version", "onMetaVersion")
    m.metaTask.control = "run"

    m.scanner = CreateObject("roSGNode", "CatalogTask")
    m.scanner.observeField("catalog", "onCatalog")
    m.scanner.observeField("status", "onStatus")
    m.scanner.control = "run"
end sub

' The injectable clock: epoch seconds now. Rules take it as an argument.
function nowSecs() as integer
    return CreateObject("roDateTime").AsSeconds()
end function

function nowMs() as dynamic
    return m.uptime.TotalMilliseconds()
end function

sub applyFonts()
    setFont(m.crumb, "font:MediumSystemFont", 24)
    setFont(m.clockLbl, "font:MediumSystemFont", 24)
    setFont(m.netLbl, "font:MediumSystemFont", 22)
    setFont(m.stateLbl, "font:MediumSystemFont", 30)
    setFont(m.searchStatus, "font:MediumSystemFont", 24)
    setFont(m.hintLbl, "font:MediumSystemFont", 22)
    applyDetailFonts()
    applyPlayerFonts()
    applyProfileFonts()
end sub

sub setFont(n as dynamic, uri as string, size as integer)
    if n = invalid then return
    n.font = uri
    n.font.size = size
end sub

sub setListFonts(lst as dynamic, size as integer)
    if lst = invalid then return
    lst.font = "font:MediumSystemFont"
    lst.font.size = size
    lst.focusedFont = "font:MediumBoldSystemFont"
    lst.focusedFont.size = size
end sub

sub onClockTick()
    dt = CreateObject("roDateTime")
    dt.ToLocalTime()
    h = dt.GetHours()
    ampm = "AM"
    if h >= 12 then ampm = "PM"
    if h = 0 then h = 12
    if h > 12 then h = h - 12
    mn = dt.GetMinutes().toStr()
    if dt.GetMinutes() < 10 then mn = "0" + mn
    m.clockLbl.text = h.toStr() + ":" + mn + " " + ampm
end sub

function fmtTime(secs as dynamic) as string
    s = Int(secs)
    if s < 0 then s = 0
    h = s \ 3600
    mn = (s mod 3600) \ 60
    sc = s mod 60
    ms = mn.toStr()
    if mn < 10 and h > 0 then ms = "0" + ms
    ss = sc.toStr()
    if sc < 10 then ss = "0" + ss
    if h > 0 then return h.toStr() + ":" + ms + ":" + ss
    return ms + ":" + ss
end function

' ---------- catalog, library, metadata ----------

sub onCatalog()
    cat = m.scanner.catalog
    if cat = invalid or cat.movies = invalid or cat.shows = invalid then return
    m.cat = cat
    print "SCENE: catalog arrived movies="; cat.movies.Count(); " shows="; cat.shows.Count(); " fromCache="; cat.fromCache
    openProfiles()
    m.libTask.catalog = cat
    m.metaTask.catalog = cat
    updateNetState()
end sub

sub onStatus()
    st = m.scanner.status
    if st = invalid or st.state = invalid then return
    m.status = st
    updateNetState()
end sub

' An unreachable library never empties the screen: with a catalog it is a
' note in the header and everything cached stays browsable; with none yet it
' is the whole message.
sub updateNetState()
    offline = m.status.state = "offline"
    if m.cat = invalid then
        if offline then
            m.stateLbl.text = "Can't reach the iMac's library"
            m.hintLbl.text = "Marquee keeps trying. Check that the iMac is on and its media server is running."
        else
            m.stateLbl.text = "Looking for the iMac's library..."
            m.hintLbl.text = ""
        end if
        if m.view = "boot" then m.stateLbl.visible = true
        m.netLbl.text = ""
        return
    end if
    if m.lib = invalid and m.view = "boot" then
        m.stateLbl.text = "Opening the library..."
        m.hintLbl.text = ""
    end if
    if offline then
        m.netLbl.text = "Can't reach the iMac's library"
    else
        m.netLbl.text = ""
    end if
end sub

sub onMetaVersion()
    m.libTask.metaVersion = m.metaTask.version
end sub

' A new library: the catalog changed, or new TMDB facts arrived.
sub onLib()
    lib = m.libTask.lib
    if lib = invalid then return
    first = m.lib = invalid
    m.lib = lib
    applyProfileToLibrary()
    m.stateLbl.visible = false
    m.hintLbl.text = ""
    if first then
        ' The watch strings fold episodes against the library; read them again
        ' now that it is here.
        reloadWatch()
        if m.view = "boot" then startAfterLibrary()
        return
    end if
    ' Facts or files changed under a browse screen: rebuild it in place,
    ' keeping the remote on the row and card it rests on.
    if m.view = "home" or m.view = "movies" or m.view = "shows" then requestRows(m.view)
end sub

sub applyProfileToLibrary()
    if m.lib = invalid or m.profile = invalid then return
    m.vis = libVisible(m.lib, m.profile.mat)
end sub

' The active profile may see this title (a movie, a show or an episode).
function mayOpen(id as string) as boolean
    return m.vis <> invalid and m.vis.ids.DoesExist(id)
end function

' ---------- LibraryTask requests ----------

sub requestRows(kind as string, extra = invalid as dynamic)
    if m.lib = invalid or m.profile = invalid then return
    m.reqSeq = m.reqSeq + 1
    req = { id: m.reqSeq, kind: kind, maturity: m.profile.mat, profileId: m.profile.id, ws: m.ws, now: nowSecs() }
    if extra <> invalid then req.Append(extra)
    m.awaiting[kind] = m.reqSeq
    m.libTask.request = req
end sub

sub onLibResponse()
    res = m.libTask.response
    if res = invalid then return
    if m.awaiting[res.kind] <> res.id then return
    if res.kind = "home" or res.kind = "movies" or res.kind = "shows" or res.kind = "search" then
        onRowsResponse(res)
    else if res.kind = "similar" then
        onSimilarResponse(res)
    else if res.kind = "playsomething" then
        onPlaySomethingResponse(res)
    end if
end sub

' ---------- watch progress ----------

sub reloadWatch()
    if m.profile = invalid then
        m.ws = {}
        return
    end if
    m.ws = profLoadWatch(m.watchStore, m.profile.id, m.lib)
end sub

' Saves the active profile's progress. While a film plays the registry is
' flushed at most every 30 s; a stop, a pause and the end flush at once.
sub saveWatch(force as boolean)
    if m.profile = invalid then return
    m.wsDirty = true
    if not force and nowMs() - m.lastFlushMs < 30000 then return
    profSaveWatch(m.watchStore, m.profiles, m.profile.id, m.ws, m.lib, true)
    m.wsDirty = false
    m.lastFlushMs = nowMs()
end sub

' ---------- view stack ----------

sub hideAll()
    m.rows.visible = false
    m.searchStatus.visible = false
    m.stateLbl.visible = false
    hideDetailViews()
    m.top.findNode("picker").visible = false
end sub

sub pushView()
    memo = { view: m.view, showId: "", focus: invalid, query: "" }
    if m.currentShow <> invalid then memo.showId = m.currentShow.id
    if m.view = "search" then memo.query = m.lastQuery
    if m.view = "home" or m.view = "movies" or m.view = "shows" or m.view = "search" or m.view = "show" then memo.focus = currentRowFocus()
    if m.view = "detail" then memo.detailId = m.detailItem.id
    m.stack.Push(memo)
end sub

sub popView()
    if m.stack.Count() = 0 then
        showBrowse("home")
        return
    end if
    memo = m.stack.Pop()
    restoreView(memo)
end sub

sub restoreView(memo as object)
    if memo.view = "show" then
        sh = m.lib.byId[memo.showId]
        if sh <> invalid and mayOpen(sh.id) then
            showShowPage(sh, invalid, memo.focus)
            return
        end if
    else if memo.view = "detail" then
        if memo.detailId <> invalid and mayOpen(memo.detailId) then
            openTitle(memo.detailId)
            return
        end if
    else if memo.view = "search" then
        runSearch(memo.query, memo.focus)
        return
    else if memo.view = "movies" or memo.view = "shows" then
        showBrowse(memo.view, memo.focus)
        return
    end if
    showBrowse("home", memo.focus)
end sub

' ---------- remote ----------

function onKeyEvent(key as string, press as boolean) as boolean
    if m.view = "player" then return playerKey(key, press)
    if not press then return false
    if key = "back" then
        if m.view = "picker" then return pickerBack()
        if m.view = "detail" or m.view = "show" or m.view = "search" or m.view = "movies" or m.view = "shows" then
            popView()
            return true
        end if
        if m.view = "home" then return false
    end if
    if m.view = "show" then return showPageKey(key)
    if m.view = "detail" then return detailKey(key)
    if m.view = "picker" then return pickerKey(key)
    if key = "options" and (m.view = "home" or m.view = "movies" or m.view = "shows") then
        openSearch()
        return true
    end if
    return false
end function
