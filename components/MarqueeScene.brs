' MarqueeScene: navigation shell + browse + playback.
'
' View stack model: m.view is one of
'   "home"    - RowList: utility row / Continue Watching / Shows / genre rows
'   "series"  - RowList: one row per season for the chosen show
'   "search"  - RowList of search results
'   "detail"  - overlay with actions (play/resume/restart/mark)
'   "player"  - fullscreen Video
' Back walks m.stack.
'
' The library streams from the media server (see Library.brs); catalog URL
' fields are paths on m.catalog.root, resolved by artUrl().

sub init()
    m.rows = m.top.findNode("rows")
    m.detail = m.top.findNode("detail")
    m.detailPoster = m.top.findNode("detailPoster")
    m.detailTitle = m.top.findNode("detailTitle")
    m.detailMeta = m.top.findNode("detailMeta")
    m.detailActions = m.top.findNode("detailActions")
    m.player = m.top.findNode("player")
    m.stateLbl = m.top.findNode("stateLbl")
    m.hintLbl = m.top.findNode("hintLbl")
    m.crumb = m.top.findNode("crumb")
    m.clockLbl = m.top.findNode("clockLbl")
    m.backdrop = m.top.findNode("backdrop")

    m.catalog = invalid
    m.view = "boot"
    m.stack = []
    m.currentShow = invalid
    m.currentSeason = invalid
    m.detailItem = invalid
    m.playingItem = invalid
    m.lastSavedPos = -10
    m.status = { state: "searching", name: "" }
    m.netLbl = m.top.findNode("netLbl")
    m.kidsMode = wsFlagGet("kidsmode") = "1"
    m.searchRows = m.top.findNode("searchRows")
    m.searchStatus = m.top.findNode("searchStatus")
    m.searchRows.observeField("rowItemSelected", "onSearchItemSelected")
    m.keyboardDialog = invalid
    m.autoNext = invalid

    m.player.observeField("state", "onPlayerState")
    m.player.observeField("position", "onPlayerPosition")
    m.rows.observeField("rowItemSelected", "onRowItemSelected")
    m.detailActions.observeField("itemSelected", "onDetailAction")

    m.clockTimer = CreateObject("roSGNode", "Timer")
    m.clockTimer.duration = 30
    m.clockTimer.repeat = true
    m.clockTimer.observeField("fire", "onClockTick")
    m.clockTimer.control = "start"
    onClockTick()

    applyFonts()

    m.scanner = CreateObject("roSGNode", "CatalogTask")
    m.scanner.observeField("catalog", "onCatalog")
    m.scanner.observeField("status", "onStatus")
    m.scanner.control = "run"
end sub

sub applyFonts()
    setFont(m.crumb, "font:MediumSystemFont", 24)
    setFont(m.clockLbl, "font:MediumSystemFont", 24)
    setFont(m.netLbl, "font:MediumSystemFont", 22)
    setFont(m.detailTitle, "font:LargeBoldSystemFont", 44)
    setFont(m.detailMeta, "font:MediumSystemFont", 26)
    setFont(m.stateLbl, "font:MediumSystemFont", 30)
    setFont(m.searchStatus, "font:MediumSystemFont", 24)
    setFont(m.hintLbl, "font:MediumSystemFont", 22)
    setListFonts(m.detailActions, 28)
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

' ---------- catalog arrival ----------

sub onCatalog()
    cat = m.scanner.catalog
    if cat = invalid or cat.movies = invalid or cat.shows = invalid then return
    hadCatalog = m.catalog <> invalid
    m.catalog = cat
    print "SCENE: catalog arrived movies="; cat.movies.Count(); " shows="; cat.shows.Count(); " fromCache="; cat.fromCache
    m.stateLbl.visible = false
    m.hintLbl.text = ""
    if m.view = "boot" or m.view = "home" then
        showHome(not hadCatalog)
    end if
    ' other views keep their context; new catalog applies next navigation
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
    if m.catalog = invalid then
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
    if offline then
        m.netLbl.text = "Can't reach the iMac's library"
    else
        m.netLbl.text = ""
    end if
end sub

' ---------- kids profile ----------

' Kids lineup: Family movies only (Educational holds adult documentaries);
' plus the kid-safe series set.
function kidsAllowedGenre(g as string) as boolean
    return g = "Family"
end function

function kidsAllowedShow(sh as object) as boolean
    allow = ["Bluey", "Bluey Minisodes", "Bill Nye the Science Guy", "The Magic School Bus", "Captain Planet and the Planeteers", "Foster's Home for Imaginary Friends", "Hey Arnold!"]
    for each name in allow
        if sh.title = name then return true
    end for
    return false
end function

function visibleMovies() as object
    if not m.kidsMode then return m.catalog.movies
    out = []
    for each mv in m.catalog.movies
        if kidsAllowedGenre(mv.genre) then out.Push(mv)
    end for
    return out
end function

function visibleShows() as object
    if not m.kidsMode then return m.catalog.shows
    out = []
    for each sh in m.catalog.shows
        if kidsAllowedShow(sh) then out.Push(sh)
    end for
    return out
end function

sub setKidsMode(on as boolean)
    m.kidsMode = on
    flag = "0"
    if on then flag = "1"
    wsFlagSet("kidsmode", flag)
    showHome(true)
end sub

' ---------- content node builders ----------

function cellNode(title as string, posterUri as string, pct as integer, payload as object) as object
    n = CreateObject("roSGNode", "ContentNode")
    n.title = title
    n.AddFields({ posterUri: posterUri, progressPct: pct, payload: payload, wide: false })
    return n
end function

' Catalog URL fields are paths on the media server; "" stays "".
function artUrl(path as string) as string
    if path = "" then return ""
    if LCase(Left(path, 4)) = "http" then return path
    return m.catalog.root + path
end function

function firstOf(a as string, b as string) as string
    if a <> "" then return a
    return b
end function

function movieCell(mv as object, ws as object) as object
    pct = progressFor(ws, mv.id)
    poster = artUrl(firstOf(mv.poster, mv.fanart))
    return cellNode(titleFor(mv), poster, pct, { kind: "movie", id: mv.id })
end function

function showCell(sh as object) as object
    return cellNode(sh.title, showPosterUri(sh), 0, { kind: "show", id: sh.id })
end function

function showPosterUri(sh as object) as string
    return artUrl(firstOf(sh.poster, sh.fanart))
end function

' Episode art: the episode's own .jpg, then the show's fanart, then its poster.
function epThumbUri(sh as object, ep as object) as string
    return artUrl(firstOf(ep.thumb, firstOf(sh.fanart, sh.poster)))
end function

function movieWideCell(mv as object, ws as object) as object
    art = artUrl(firstOf(mv.fanart, mv.poster))
    n = cellNode(titleFor(mv), art, progressFor(ws, mv.id), { kind: "movie", id: mv.id })
    n.wide = true
    return n
end function

function epCell(sh as object, season as object, ep as object, ws as object, withShow as boolean) as object
    if Left(ep.title, 8) = "Episode " then
        label = ep.title
    else
        label = "E" + ep.e.toStr() + " " + ep.title
    end if
    if withShow then label = sh.title + " S" + season.n.toStr() + "E" + ep.e.toStr()
    n = cellNode(label, epThumbUri(sh, ep), progressFor(ws, ep.id), { kind: "episode", showId: sh.id, epId: ep.id })
    n.wide = true
    return n
end function

function progressFor(ws as object, id as string) as integer
    if not ws.DoesExist(id) then return 0
    v = ws[id]
    if v.w = 1 then return 100
    if v.d < 60 then return 0
    p = Int(100 * v.p / v.d)
    if p > 100 then p = 100
    return p
end function

' ---------- home ----------

sub showHome(resetFocus as boolean)
    m.view = "home"
    m.stack = []
    m.crumb.text = ""
    m.backdrop.uri = ""
    hideAll()
    ws = wsLoadAll()

    content = CreateObject("roSGNode", "ContentNode")
    rowSizes = []

    ' Pinned utility row: always first, never scrolls out of reach
    util = CreateObject("roSGNode", "ContentNode")
    util.title = ""
    util.AppendChild(cellNode("Search", "pkg:/images/tile-search.png", 0, { kind: "search" }))
    util.AppendChild(cellNode("Play Something", "pkg:/images/tile-shuffle.png", 0, { kind: "shuffle" }))
    if m.kidsMode then
        util.AppendChild(cellNode("Exit Kids", "pkg:/images/tile-kids-exit.png", 0, { kind: "kidsoff" }))
    else
        util.AppendChild(cellNode("Kids", "pkg:/images/tile-kids.png", 0, { kind: "kidson" }))
    end if
    content.AppendChild(util)
    rowSizes.Push([196, 294])

    ' Continue Watching (movies + episodes, most recent first, cap 15)
    cw = buildContinueRow(ws)
    if cw <> invalid then
        content.AppendChild(cw)
        rowSizes.Push([348, 254])
    end if

    ' Shows row
    shows = visibleShows()
    if shows.Count() > 0 then
        row = CreateObject("roSGNode", "ContentNode")
        row.title = "Shows"
        for each sh in shows
            row.AppendChild(showCell(sh))
        end for
        content.AppendChild(row)
        rowSizes.Push([196, 294])
    end if

    ' Genre rows with Play Something as the first cell of the first genre row
    byGenre = {}
    genreOrder = []
    for each mv in visibleMovies()
        if not byGenre.DoesExist(mv.genre) then
            byGenre[mv.genre] = []
            genreOrder.Push(mv.genre)
        end if
        byGenre[mv.genre].Push(mv)
    end for
    genreOrder.Sort()
    for each g in genreOrder
        row = CreateObject("roSGNode", "ContentNode")
        row.title = g
        for each mv in byGenre[g]
            row.AppendChild(movieCell(mv, ws))
        end for
        content.AppendChild(row)
        rowSizes.Push([196, 294])
    end for
    if m.kidsMode then
        m.crumb.text = "Kids"
    end if

    m.rows.rowItemSize = rowSizes
    m.rows.content = content
    m.rows.visible = true
    m.rows.SetFocus(true)
    if resetFocus then
        m.rows.jumpToRowItem = [0, 0]
    end if
end sub

function buildContinueRow(ws as object) as dynamic
    entries = []
    for each mv in visibleMovies()
        if ws.DoesExist(mv.id) then
            v = ws[mv.id]
            if v.w = 0 and v.p > 120 and v.d > 0 and v.p < v.d * 0.95 then
                entries.Push({ t: v.t, node: movieWideCell(mv, ws) })
            end if
        end if
    end for
    for each sh in visibleShows()
        for each season in sh.seasons
            for each ep in season.eps
                if ws.DoesExist(ep.id) then
                    v = ws[ep.id]
                    if v.w = 0 and v.p > 120 and v.d > 0 and v.p < v.d * 0.95 then
                        entries.Push({ t: v.t, node: epCell(sh, season, ep, ws, true) })
                    end if
                end if
            end for
        end for
    end for
    if entries.Count() = 0 then return invalid
    entries.SortBy("t")
    entries.Reverse()
    row = CreateObject("roSGNode", "ContentNode")
    row.title = "Continue Watching"
    n = 0
    for each e in entries
        if n < 15 then row.AppendChild(e.node)
        n = n + 1
    end for
    return row
end function

' ---------- series / season ----------

sub showSeries(sh as object, resetFocus as boolean)
    m.view = "series"
    m.currentShow = sh
    m.crumb.text = sh.title
    hideAll()
    m.backdrop.uri = artUrl(sh.fanart)
    ws = wsLoadAll()
    content = CreateObject("roSGNode", "ContentNode")
    for each season in sh.seasons
        row = CreateObject("roSGNode", "ContentNode")
        row.title = "Season " + season.n.toStr()
        for each ep in season.eps
            row.AppendChild(epCell(sh, season, ep, ws, false))
        end for
        content.AppendChild(row)
    end for
    m.rows.rowItemSize = [[348, 254]]
    m.rows.content = content
    m.rows.visible = true
    m.rows.SetFocus(true)
    if resetFocus then m.rows.jumpToRowItem = [0, 0]
end sub

' ---------- detail overlay ----------

sub showDetail(item as object)
    ' item: { kind, title, meta, posterUri, videoUri, srtUri, id }
    m.view = "detail"
    m.detailItem = item
    m.detailTitle.text = item.title
    m.detailMeta.text = item.meta
    m.detailPoster.uri = item.posterUri
    ws = wsLoadAll()
    actions = CreateObject("roSGNode", "ContentNode")
    m.detailActionIds = []
    resume = 0
    if ws.DoesExist(item.id) then
        v = ws[item.id]
        if v.w = 0 and v.p > 120 and v.p < v.d * 0.95 then resume = v.p
    end if
    if resume > 0 then
        addAction(actions, "Resume from " + fmtTime(resume), "resume")
        addAction(actions, "Play from beginning", "restart")
    else
        addAction(actions, "Play", "play")
    end if
    watched = ws.DoesExist(item.id) and ws[item.id].w = 1
    if watched then
        addAction(actions, "Mark unwatched", "unwatch")
    else
        addAction(actions, "Mark watched", "watch")
    end if
    m.detailResume = resume
    m.detailActions.content = actions
    m.detail.visible = true
    m.detailActions.jumpToItem = 0
    m.detailActions.SetFocus(true)
end sub

sub addAction(parent as object, label as string, actionId as string)
    n = CreateObject("roSGNode", "ContentNode")
    n.title = label
    parent.AppendChild(n)
    m.detailActionIds.Push(actionId)
end sub

sub onDetailAction()
    idx = m.detailActions.itemSelected
    if idx < 0 or idx >= m.detailActionIds.Count() then return
    act = m.detailActionIds[idx]
    item = m.detailItem
    if act = "resume" then
        startPlayback(item, m.detailResume)
    else if act = "play" or act = "restart" then
        startPlayback(item, 0)
    else if act = "watch" then
        wsStore(item.id, 0, 1, 1)
        closeDetail()
    else if act = "unwatch" then
        wsDelete(item.id)
        closeDetail()
    end if
end sub

sub closeDetail()
    m.detail.visible = false
    popView()
end sub

' ---------- selection handlers ----------

sub onRowItemSelected()
    sel = m.rows.rowItemSelected
    row = m.rows.content.GetChild(sel[0])
    if row = invalid then return
    cell = row.GetChild(sel[1])
    if cell = invalid then return
    p = cell.payload
    if p = invalid then return
    if p.kind = "movie" then
        openMovie(p.id)
    else if p.kind = "show" then
        sh = findShow(p.id)
        if sh <> invalid then
            pushView()
            showSeries(sh, true)
        end if
    else if p.kind = "episode" then
        openEpisode(p.showId, p.epId)
    else if p.kind = "shuffle" then
        playSomething()
    else if p.kind = "search" then
        openSearch()
    else if p.kind = "kidson" then
        setKidsMode(true)
    else if p.kind = "kidsoff" then
        setKidsMode(false)
    end if
end sub

sub openMovie(id as string)
    mv = findMovie(id)
    if mv = invalid then return
    pushView()
    showDetail(movieItem(mv))
end sub

function titleFor(mv as object) as string
    if mv.year > 0 then return mv.title + " (" + mv.year.toStr() + ")"
    return mv.title
end function

' Detail / playback item: { kind, id, title, meta, posterUri, videoUri, fmt, srtUri }
function movieItem(mv as object) as object
    meta = mv.genre
    if mv.year > 0 then meta = mv.year.toStr() + "  ·  " + meta
    if mv.srt <> "" then meta = meta + "  ·  subtitles"
    return {
        kind: "movie", id: mv.id,
        title: titleFor(mv),
        meta: meta,
        posterUri: artUrl(firstOf(mv.poster, mv.fanart)),
        videoUri: artUrl(mv.video), fmt: mv.fmt,
        srtUri: artUrl(mv.srt)
    }
end function

function episodeItem(sh as object, season as object, ep as object) as object
    meta = sh.title + "  ·  Season " + season.n.toStr() + "  ·  Episode " + ep.e.toStr()
    if ep.srt <> "" then meta = meta + "  ·  subtitles"
    return {
        kind: "episode", id: ep.id,
        title: ep.title,
        meta: meta,
        posterUri: showPosterUri(sh),
        videoUri: artUrl(ep.video), fmt: ep.fmt,
        srtUri: artUrl(ep.srt)
    }
end function

sub openEpisode(showId as string, epId as string)
    sh = findShow(showId)
    if sh = invalid then return
    for each season in sh.seasons
        for each ep in season.eps
            if ep.id = epId then
                pushView()
                showDetail(episodeItem(sh, season, ep))
                return
            end if
        end for
    end for
end sub

sub playSomething()
    ' Movie-only by contract. Prefer unwatched.
    ws = wsLoadAll()
    pool = []
    for each mv in visibleMovies()
        if not (ws.DoesExist(mv.id) and ws[mv.id].w = 1) then pool.Push(mv)
    end for
    if pool.Count() = 0 then pool = visibleMovies()
    if pool.Count() = 0 then return
    pick = pool[Rnd(pool.Count()) - 1]
    print "SCENE: play something -> "; pick.title
    pushView()
    startPlayback(movieItem(pick), 0)
end sub

' ---------- search ----------

sub openSearch()
    m.keyboardDialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    m.keyboardDialog.title = "Search"
    m.keyboardDialog.buttons = ["Search", "Cancel"]
    m.keyboardDialog.observeField("buttonSelected", "onSearchButton")
    m.keyboardDialog.observeField("wasClosed", "onSearchClosed")
    m.top.dialog = m.keyboardDialog
end sub

sub onSearchButton()
    idx = m.keyboardDialog.buttonSelected
    query = ""
    if idx = 0 then query = m.keyboardDialog.text
    m.keyboardDialog.close = true
    if query <> "" then runSearch(query)
end sub

sub onSearchClosed()
    if m.keyboardDialog <> invalid then
        m.keyboardDialog.unobserveField("buttonSelected")
        m.keyboardDialog.unobserveField("wasClosed")
        m.keyboardDialog = invalid
    end if
end sub

sub runSearch(query as string)
    q = LCase(query)
    ws = wsLoadAll()
    movieRow = CreateObject("roSGNode", "ContentNode")
    movieRow.title = "Movies"
    nM = 0
    for each mv in visibleMovies()
        if LCase(mv.title).Instr(q) >= 0 then
            movieRow.AppendChild(movieCell(mv, ws))
            nM = nM + 1
        end if
    end for
    showRow = CreateObject("roSGNode", "ContentNode")
    showRow.title = "Shows"
    nS = 0
    for each sh in visibleShows()
        if LCase(sh.title).Instr(q) >= 0 then
            showRow.AppendChild(showCell(sh))
            nS = nS + 1
        end if
    end for
    epRow = CreateObject("roSGNode", "ContentNode")
    epRow.title = "Episodes"
    nE = 0
    for each sh in visibleShows()
        for each season in sh.seasons
            for each ep in season.eps
                if nE < 40 and LCase(ep.title).Instr(q) >= 0 then
                    epRow.AppendChild(epCell(sh, season, ep, ws, true))
                    nE = nE + 1
                end if
            end for
        end for
    end for
    content = CreateObject("roSGNode", "ContentNode")
    sizes = []
    if nM > 0 then
        content.AppendChild(movieRow)
        sizes.Push([196, 294])
    end if
    if nS > 0 then
        content.AppendChild(showRow)
        sizes.Push([196, 294])
    end if
    if nE > 0 then
        content.AppendChild(epRow)
        sizes.Push([348, 254])
    end if
    if sizes.Count() > 0 then m.searchRows.rowItemSize = sizes
    pushView()
    hideAll()
    m.view = "search"
    m.crumb.text = "Search: " + query
    total = nM + nS + nE
    if total = 0 then
        m.searchStatus.text = "Nothing matched " + Chr(34) + query + Chr(34)
        m.searchStatus.visible = true
        m.searchRows.visible = false
        ' keep remote alive: focus falls back to scene for Back handling
        m.top.SetFocus(true)
    else
        m.searchStatus.text = total.toStr() + " results"
        m.searchStatus.visible = true
        m.searchRows.content = content
        m.searchRows.visible = true
        m.searchRows.SetFocus(true)
        m.searchRows.jumpToRowItem = [0, 0]
    end if
end sub

sub onSearchItemSelected()
    sel = m.searchRows.rowItemSelected
    row = m.searchRows.content.GetChild(sel[0])
    if row = invalid then return
    cell = row.GetChild(sel[1])
    if cell = invalid then return
    p = cell.payload
    if p = invalid then return
    if p.kind = "movie" then
        openMovie(p.id)
    else if p.kind = "show" then
        sh = findShow(p.id)
        if sh <> invalid then
            pushView()
            showSeries(sh, true)
        end if
    else if p.kind = "episode" then
        openEpisode(p.showId, p.epId)
    end if
end sub

' ---------- playback ----------

sub startPlayback(item as object, resumeAt as integer)
    m.detail.visible = false
    hideAll()
    m.view = "player"
    m.playingItem = item
    m.lastSavedPos = -10
    m.autoNext = invalid
    if item.kind = "episode" then m.autoNext = nextEpisodeAfter(item.id)

    c = CreateObject("roSGNode", "ContentNode")
    c.title = item.title
    c.url = item.videoUri
    c.streamformat = item.fmt
    if item.srtUri <> "" then
        c.AddFields({ SubtitleTracks: [{ Language: "eng", Description: "English", TrackName: item.srtUri }] })
    end if
    m.player.content = c
    m.player.visible = true
    m.player.SetFocus(true)
    ' seek, not PlayStart: PlayStart would stop the viewer rewinding past it
    if resumeAt > 0 then m.player.seek = resumeAt
    m.player.control = "play"
    print "SCENE: play "; item.videoUri; " resume="; resumeAt
end sub

sub onPlayerState()
    st = m.player.state
    print "SCENE: player state="; st
    if st = "error" then
        code = m.player.errorCode
        print "SCENE: player errorCode="; code; " msg="; m.player.errorMsg
        stopPlayback(false)
        ' -1 network, -2 timeout, or an HTTP failure: the server, not the file
        info = m.player.errorInfo
        httpFail = info <> invalid and info.category = "http"
        if code = -1 or code = -2 or httpFail then
            m.stateLbl.text = "Can't reach the iMac's library right now. Marquee is looking for it again."
            m.scanner.kick = true
        else
            m.stateLbl.text = "This file would not play (codec not supported by the TV)."
        end if
        m.stateLbl.visible = true
    else if st = "finished" then
        if m.playingItem <> invalid then
            wsStore(m.playingItem.id, 0, 1, 1)
            wsPrune(wsBudget())
        end if
        if m.autoNext <> invalid then
            nxt = m.autoNext
            m.playingItem = invalid
            print "SCENE: autoplay next -> "; nxt.title
            startPlayback(nxt, 0)
        else
            stopPlayback(true)
        end if
    end if
end sub

sub onPlayerPosition()
    if m.playingItem = invalid then return
    curPos = Int(m.player.position)
    if curPos - m.lastSavedPos >= 10 then
        dur = Int(m.player.duration)
        if dur > 0 then wsStore(m.playingItem.id, curPos, dur, 0)
        m.lastSavedPos = curPos
    end if
end sub

sub stopPlayback(finished as boolean)
    if m.playingItem <> invalid and not finished then
        curPos = Int(m.player.position)
        dur = Int(m.player.duration)
        if dur > 0 and curPos > 0 then wsStore(m.playingItem.id, curPos, dur, 0)
    end if
    m.player.control = "stop"
    m.player.visible = false
    m.playingItem = invalid
    popView()
end sub

function nextEpisodeAfter(epId as string) as dynamic
    for each sh in visibleShows()
        prev = false
        for each season in sh.seasons
            for each ep in season.eps
                if prev then
                    item = episodeItem(sh, season, ep)
                    item.title = sh.title + "  S" + season.n.toStr() + "E" + ep.e.toStr() + "  " + ep.title
                    item.meta = ""
                    return item
                end if
                if ep.id = epId then prev = true
            end for
        end for
        if prev then return invalid ' last episode of the show
    end for
    return invalid
end function

' ---------- view stack ----------

sub hideAll()
    m.rows.visible = false
    m.searchRows.visible = false
    m.searchStatus.visible = false
    m.detail.visible = false
    m.stateLbl.visible = false
end sub

sub pushView()
    memo = { view: m.view, showId: "" }
    if m.currentShow <> invalid then memo.showId = m.currentShow.id
    if m.view = "home" or m.view = "series" then
        rf = m.rows.rowItemFocused
        memo.rowFocus = [rf[0], rf[1]]
        row = m.rows.content.GetChild(rf[0])
        if row <> invalid then memo.rowTitle = row.title
    end if
    m.stack.Push(memo)
end sub

sub restoreRowFocus(memo as object)
    if not memo.DoesExist("rowFocus") then return
    target = memo.rowFocus
    if memo.DoesExist("rowTitle") then
        for i = 0 to m.rows.content.GetChildCount() - 1
            if m.rows.content.GetChild(i).title = memo.rowTitle then
                target = [i, memo.rowFocus[1]]
                exit for
            end if
        end for
    end if
    m.rows.jumpToRowItem = target
end sub

sub popView()
    if m.stack.Count() = 0 then
        showHome(false)
        return
    end if
    memo = m.stack.Pop()
    if memo.view = "series" then
        sh = findShow(memo.showId)
        if sh <> invalid then
            showSeries(sh, false)
            restoreRowFocus(memo)
            return
        end if
    end if
    showHome(false)
    restoreRowFocus(memo)
end sub

' ---------- lookups ----------

function findMovie(id as string) as dynamic
    for each mv in visibleMovies()
        if mv.id = id then return mv
    end for
    return invalid
end function

function findShow(id as string) as dynamic
    for each sh in visibleShows()
        if sh.id = id then return sh
    end for
    return invalid
end function

' ---------- remote ----------

function onKeyEvent(key as string, press as boolean) as boolean
    if not press then return false
    if key = "back" then
        if m.view = "player" then
            stopPlayback(false)
            return true
        else if m.view = "detail" then
            closeDetail()
            return true
        else if m.view = "series" or m.view = "search" then
            popView()
            return true
        else if m.view = "home" then
            return false ' let Roku exit the channel
        end if
    end if
    return false
end function
