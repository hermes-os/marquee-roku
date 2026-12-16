' Home, Movies, TV Shows and Search: one RowList whose row zero is the pinned
' utility row (Search, Play Something, Home, Movies, TV Shows, Settings and
' the profile switch). The LibraryTask builds the rest; this file swaps it in and keeps
' the remote where it was by row id, so a row that appears or goes away above
' never moves it to another title.

sub initBrowse()
    m.rows.observeField("rowItemSelected", "onRowItemSelected")
    m.rows.observeField("rowItemFocused", "onRowItemFocused")
    m.currentShow = invalid
    m.rowIds = []
    m.lastQuery = ""
    m.heroTimer = CreateObject("roSGNode", "Timer")
    m.heroTimer.duration = 15
    m.heroTimer.repeat = true
    m.heroTimer.observeField("fire", "onHeroTimer")
    m.keyboardDialog = invalid
end sub

function utilTile(label as string, art as string, kind as string) as object
    n = CreateObject("roSGNode", "ContentNode")
    n.title = label
    n.AddFields({ posterUri: art, progressPct: 0, payload: { k: kind, id: "" }, wide: false, hero: false, tileLabel: "" })
    return n
end function

' The pinned utility row: the same tiles in the same places on every browse
' screen and for every profile, so the remote finds them by habit.
function utilRow() as object
    row = CreateObject("roSGNode", "ContentNode")
    row.title = ""
    row.AddFields({ rowId: "util", style: "util" })
    row.AppendChild(utilTile("Search", "pkg:/images/tile-search.png", "search"))
    row.AppendChild(utilTile("Play Something", "pkg:/images/tile-shuffle.png", "shuffle"))
    row.AppendChild(utilTile("Home", "pkg:/images/tile-home.png", "home"))
    row.AppendChild(utilTile("Movies", "pkg:/images/tile-movies.png", "movies"))
    row.AppendChild(utilTile("TV Shows", "pkg:/images/tile-tv.png", "shows"))
    row.AppendChild(utilTile("Settings", "pkg:/images/tile-settings.png", "settings"))
    art = "pkg:/images/tile-profile.png"
    if m.profile <> invalid and m.profile.mat = 0 then art = "pkg:/images/tile-profile-kids.png"
    p = utilTile("Profile", art, "profile")
    if m.profile <> invalid then p.tileLabel = m.profile.name
    row.AppendChild(p)
    return row
end function

function crumbFor(kind as string) as string
    label = ""
    if kind = "movies" then label = "Movies"
    if kind = "shows" then label = "TV Shows"
    if m.profile <> invalid and m.profile.mat = 0 then
        if label = "" then return "Kids"
        return "Kids  ·  " + label
    end if
    return label
end function

' Opens a browse screen. Its rows arrive from the LibraryTask; until then the
' screen shows what it had.
sub showBrowse(kind as string, focus = invalid as dynamic)
    if m.view <> kind then m.rows.content = invalid
    m.view = kind
    if kind = "home" then m.stack = []
    m.currentShow = invalid
    m.crumb.text = crumbFor(kind)
    setPosterUri(m.backdrop, "")
    hideAll()
    m.pendingFocus = focus
    requestRows(kind)
end sub

sub onRowsResponse(res as object)
    if res.kind <> m.view then return
    if res.kind = "search" and res.query <> m.lastQuery then return
    focus = m.pendingFocus
    m.pendingFocus = invalid
    if focus = invalid and m.rows.content <> invalid and m.rows.visible then focus = currentRowFocus()
    content = res.content
    content.InsertChild(utilRow(), 0)
    applyRows(content, rowIdsOf(content))
    if res.kind = "search" then
        m.crumb.text = res.total.toStr() + " results for " + Chr(34) + res.query + Chr(34)
        if res.total = 0 then m.crumb.text = "Nothing matched " + Chr(34) + res.query + Chr(34)
    end if
    restoreRowFocus(focus)
    print "SCENE: rows "; res.kind; " "; m.rowIds.Join(",")
    m.heroTimer.control = "stop"
    if res.kind = "home" and m.rowIds.Count() > 1 and m.rowIds[1] = "hero" then m.heroTimer.control = "start"
end sub

' Sets the RowList content with each row sized by its style.
sub applyRows(content as object, ids as object)
    sizes = []
    heights = []
    spacing = []
    labels = []
    for i = 0 to content.GetChildCount() - 1
        style = content.GetChild(i).style
        if style = "util" then
            sizes.Push([170, 96])
            heights.Push(96)
            spacing.Push([16, 0])
            labels.Push(false)
        else if style = "hero" then
            sizes.Push([1160, 330])
            heights.Push(330)
            spacing.Push([24, 0])
            labels.Push(false)
        else if style = "wide" then
            sizes.Push([348, 230])
            heights.Push(230)
            spacing.Push([18, 0])
            labels.Push(true)
        else if style = "episode" then
            sizes.Push([300, 210])
            heights.Push(210)
            spacing.Push([18, 0])
            labels.Push(true)
        else
            sizes.Push([196, 294])
            heights.Push(294)
            spacing.Push([18, 0])
            labels.Push(true)
        end if
    end for
    m.rows.rowItemSize = sizes
    m.rows.rowHeights = heights
    m.rows.rowItemSpacing = spacing
    m.rows.showRowLabel = labels
    m.rows.itemSpacing = [0, 46]
    m.rows.content = content
    m.rowIds = ids
    m.rows.visible = true
    if m.view <> "show" then m.rows.translation = [60, 96]
    m.rows.SetFocus(true)
end sub

function rowIdsOf(content as object) as object
    ids = []
    for i = 0 to content.GetChildCount() - 1
        ids.Push(content.GetChild(i).rowId)
    end for
    return ids
end function

function currentRowFocus() as dynamic
    if m.rows.content = invalid then return invalid
    f = m.rows.rowItemFocused
    if f = invalid or f.Count() < 2 or f[0] < 0 or f[0] >= m.rowIds.Count() then return invalid
    return { rowId: m.rowIds[f[0]], col: f[1] }
end function

function rowIndexOf(rowId as string) as integer
    for i = 0 to m.rowIds.Count() - 1
        if m.rowIds[i] = rowId then return i
    end for
    return -1
end function

' Puts the remote back on the row it rested on (by id) and its card, or on
' the screen's first target when that row is gone: the hero on Home, else
' the first row of titles.
sub restoreRowFocus(focus as dynamic)
    target = invalid
    if focus <> invalid then
        idx = rowIndexOf(focus.rowId)
        if idx >= 0 then
            count = m.rows.content.GetChild(idx).GetChildCount()
            col = focus.col
            if col >= count then col = count - 1
            if col < 0 then col = 0
            target = [idx, col]
        end if
    end if
    if target = invalid then
        first = 0
        if m.rowIds.Count() > 1 then first = 1
        target = [first, 0]
    end if
    m.rows.jumpToRowItem = target
end sub

sub onRowItemFocused()
    if m.view <> "home" and m.view <> "movies" and m.view <> "shows" and m.view <> "search" then return
    f = m.rows.rowItemFocused
    if f = invalid or f.Count() < 2 then return
    ' Where the remote rests, for the console (and the end-to-end test, which
    ' presses the next key once the last one has landed).
    print "SCENE: focus " + m.view + " " + f[0].toStr() + " " + f[1].toStr()
    row = m.rows.content.GetChild(f[0])
    if row = invalid then return
    cell = row.GetChild(f[1])
    if cell <> invalid and cell.hero = true then setPosterUri(m.backdrop, "")
end sub

' The carousel moves on every 15 seconds while the remote is not on it.
sub onHeroTimer()
    if m.view <> "home" or m.rows.content = invalid then return
    idx = rowIndexOf("hero")
    if idx < 0 then return
    f = m.rows.rowItemFocused
    if f <> invalid and f.Count() > 0 and f[0] = idx then return
    hero = m.rows.content.GetChild(idx)
    if hero.GetChildCount() < 2 then return
    first = hero.GetChild(0)
    hero.RemoveChildIndex(0)
    hero.AppendChild(first)
end sub

sub onRowItemSelected()
    sel = m.rows.rowItemSelected
    if sel = invalid then return
    row = m.rows.content.GetChild(sel[0])
    if row = invalid then return
    cell = row.GetChild(sel[1])
    if cell = invalid or cell.payload = invalid then return
    p = cell.payload
    if m.view = "show" then
        onShowPageSelect(p)
        return
    end if
    if p.k = "m" then
        pushView()
        openTitle(p.id)
    else if p.k = "s" then
        sh = m.lib.byId[p.id]
        if sh <> invalid and mayOpen(sh.id) then
            pushView()
            showShowPage(sh, invalid, invalid)
        end if
    else if p.k = "e" then
        ep = m.lib.byId[p.id]
        if ep <> invalid and mayOpen(ep.id) then
            pushView()
            showShowPage(m.lib.byId[ep.showId], ep.id, invalid)
        end if
    else if p.k = "hero" then
        playSpotlight(p.id)
    else if p.k = "search" then
        openSearch()
    else if p.k = "shuffle" then
        playSomething()
    else if p.k = "home" then
        if m.view <> "home" then showBrowse("home")
    else if p.k = "movies" then
        if m.view <> "movies" then
            if m.view = "home" then pushView()
            showBrowse("movies")
        end if
    else if p.k = "shows" then
        if m.view <> "shows" then
            if m.view = "home" then pushView()
            showBrowse("shows")
        end if
    else if p.k = "settings" then
        openSettings(false)
    else if p.k = "profile" then
        showPicker(true)
    end if
end sub

' Return on the hero plays the spotlight in front: a movie from its resume
' point, a show at the episode it is up to.
sub playSpotlight(id as string)
    if not mayOpen(id) then return
    item = m.lib.byId[id]
    if item = invalid then return
    pushView()
    startPlayback(item, wsResumeAt(m.ws, id), false)
end sub

' ---------- Play Something ----------

' Movie-only, the desktop's weighted shuffle of the profile's unwatched movies;
' every press draws a fresh salt. Plays at once, from the resume point.
sub playSomething()
    if m.lib = invalid then return
    requestRows("playsomething", { salt: "press-" + nowMs().toStr() + "-" + Rnd(1000000).toStr() })
end sub

sub onPlaySomethingResponse(res as object)
    for each id in res.ids
        item = m.lib.byId[id]
        if item <> invalid and item.k = "m" and mayOpen(id) then
            print "SCENE: play something -> "; item.title
            pushView()
            startPlayback(item, wsResumeAt(m.ws, id), false)
            return
        end if
    end for
end sub

' ---------- search ----------

sub openSearch()
    m.keyboardDialog = CreateObject("roSGNode", "StandardKeyboardDialog")
    m.keyboardDialog.title = "Search movies, shows and episodes"
    m.keyboardDialog.buttons = ["Search", "Cancel"]
    m.keyboardDialog.observeField("buttonSelected", "onSearchButton")
    m.keyboardDialog.observeField("wasClosed", "onSearchClosed")
    m.top.dialog = m.keyboardDialog
end sub

sub onSearchButton()
    idx = m.keyboardDialog.buttonSelected
    query = ""
    if idx = 0 then query = m.keyboardDialog.text.Trim()
    m.keyboardDialog.close = true
    if query <> "" then
        if m.view <> "search" then pushView()
        runSearch(query, invalid)
    end if
end sub

sub onSearchClosed()
    if m.keyboardDialog <> invalid then
        m.keyboardDialog.unobserveField("buttonSelected")
        m.keyboardDialog.unobserveField("wasClosed")
        m.keyboardDialog = invalid
    end if
end sub

sub runSearch(query as string, focus as dynamic)
    m.lastQuery = query
    if m.view <> "search" then m.rows.content = invalid
    m.view = "search"
    m.currentShow = invalid
    m.crumb.text = "Searching for " + Chr(34) + query + Chr(34)
    setPosterUri(m.backdrop, "")
    hideAll()
    m.pendingFocus = focus
    requestRows("search", { query: query })
end sub
