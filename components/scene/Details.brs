' The Details page (a movie, or one episode) and the show page, like the
' desktop's: overview, cast, director, rating and votes, certification,
' genres and More Like This; a show's seasons and episodes under its facts.

sub initDetails()
    m.detail = m.top.findNode("detail")
    m.detailBackdrop = m.top.findNode("detailBackdrop")
    m.detailPoster = m.top.findNode("detailPoster")
    m.detailTitle = m.top.findNode("detailTitle")
    m.detailMeta = m.top.findNode("detailMeta")
    m.detailGenres = m.top.findNode("detailGenres")
    m.detailOverview = m.top.findNode("detailOverview")
    m.detailCredits = m.top.findNode("detailCredits")
    m.detailActions = m.top.findNode("detailActions")
    m.similarRows = m.top.findNode("similarRows")
    m.showHeader = m.top.findNode("showHeader")
    m.showTitle = m.top.findNode("showTitle")
    m.showFacts = m.top.findNode("showFacts")
    m.showOverview = m.top.findNode("showOverview")
    m.showActions = m.top.findNode("showActions")
    m.detailActions.observeField("itemSelected", "onDetailAction")
    m.similarRows.observeField("rowItemSelected", "onSimilarSelected")
    m.showActions.observeField("itemSelected", "onShowAction")
    m.detailItem = invalid
    m.detailActionIds = []
end sub

sub applyDetailFonts()
    setFont(m.detailTitle, "font:LargeBoldSystemFont", 40)
    setFont(m.detailMeta, "font:MediumSystemFont", 24)
    setFont(m.detailGenres, "font:MediumSystemFont", 22)
    setFont(m.detailOverview, "font:SmallSystemFont", 22)
    setFont(m.detailCredits, "font:SmallSystemFont", 20)
    setListFonts(m.detailActions, 24)
    setFont(m.showTitle, "font:LargeBoldSystemFont", 44)
    setFont(m.showFacts, "font:MediumSystemFont", 24)
    setFont(m.showOverview, "font:SmallSystemFont", 22)
    setListFonts(m.showActions, 24)
end sub

sub hideDetailViews()
    m.detail.visible = false
    m.similarRows.visible = false
    m.showHeader.visible = false
end sub

' "2019  ·  2h 8m  ·  PG-13  ·  ★ 7.4 (3,120)"
function factsLine(item as object, ws as object) as string
    parts = []
    if item.year <> invalid and item.year > 0 then parts.Push(item.year.toStr())
    f = item.meta
    rt = 0
    if item.k = "m" then rt = libRuntime(item, ws)
    if rt <= 0 and f <> invalid and f.rt <> invalid and f.rt > 0 then rt = f.rt * 60
    if item.k = "s" then
        parts.Push(item.seasons.Count().toStr() + " Season" + plural(item.seasons.Count()))
    else if rt > 0 then
        parts.Push(runtimeLabel(rt))
    end if
    if f <> invalid then
        if f.ce <> invalid and f.ce <> "" then parts.Push(f.ce)
        if f.va <> invalid and f.va > 0 then
            stars = "★ " + Str(Int(f.va * 10 + 0.5) / 10).Trim()
            if f.vc <> invalid and f.vc > 0 then stars = stars + " (" + thousands(f.vc) + ")"
            parts.Push(stars)
        end if
    end if
    return txJoin(parts, "  ·  ")
end function

function plural(n as integer) as string
    if n = 1 then return ""
    return "s"
end function

function thousands(n as dynamic) as string
    s = Int(n).toStr()
    out = ""
    while Len(s) > 3
        out = "," + Right(s, 3) + out
        s = Left(s, Len(s) - 3)
    end while
    return s + out
end function

function creditsLine(item as object) as string
    f = item.meta
    if f = invalid then return ""
    parts = []
    if f.dr <> invalid and f.dr <> "" then
        if item.k = "s" then
            parts.Push("Created by " + f.dr)
        else
            parts.Push("Directed by " + f.dr)
        end if
    end if
    if f.c <> invalid and f.c.Count() > 0 then
        cast = []
        for i = 0 to f.c.Count() - 1
            if i = 5 then exit for
            cast.Push(f.c[i])
        end for
        parts.Push("Starring " + cast.Join(", "))
    end if
    if f.co <> invalid and f.co <> "" then parts.Push(f.co)
    return txJoin(parts, "   ·   ")
end function

' Opens a movie's or an episode's details. Refused for a title the active
' profile may not see, whatever path asked.
sub openTitle(id as string)
    if not mayOpen(id) then return
    item = m.lib.byId[id]
    if item = invalid then return
    if item.k = "s" then
        showShowPage(item, invalid, invalid)
        return
    end if
    m.view = "detail"
    m.detailItem = item
    hideAll()
    m.crumb.text = crumbFor("")
    m.detail.visible = true
    if item.k = "m" then
        m.detailTitle.text = item.title
        m.detailMeta.text = factsLine(item, m.ws)
        m.detailGenres.text = item.genres.Join("  ·  ")
        ov = ""
        if item.meta <> invalid and item.meta.ov <> invalid then ov = item.meta.ov
        m.detailOverview.text = ov
        m.detailCredits.text = creditsLine(item)
        m.detailPoster.width = 220
        m.detailPoster.height = 330
        setPosterUri(m.detailPoster, contentPosterUri(item))
        setPosterUri(m.detailBackdrop, item.backdrop)
    else
        sh = m.lib.byId[item.showId]
        m.detailTitle.text = item.title
        facts = [sh.title, episodeLabel(item)]
        rt = libDuration(item, m.ws)
        if rt > 0 then facts.Push(runtimeLabel(rt))
        if sh.meta <> invalid and sh.meta.ce <> invalid and sh.meta.ce <> "" then facts.Push(sh.meta.ce)
        m.detailMeta.text = txJoin(facts, "  ·  ")
        m.detailGenres.text = sh.genres.Join("  ·  ")
        m.detailOverview.text = ""
        m.detailCredits.text = ""
        m.detailPoster.width = 220
        m.detailPoster.height = 124
        setPosterUri(m.detailPoster, item.thumb)
        setPosterUri(m.detailBackdrop, sh.backdrop)
    end if
    buildDetailActions(item)
    m.similarRows.content = invalid
    m.similarRows.visible = false
    if item.k = "m" then requestRows("similar", { itemId: item.id })
    m.detailActions.jumpToItem = 0
    m.detailActions.SetFocus(true)
end sub

function contentPosterUri(item as object) as string
    if item.poster <> invalid and item.poster <> "" then return item.poster
    if item.meta <> invalid then return tmdbImage("w342", item.meta.pp)
    return ""
end function

sub buildDetailActions(item as object)
    actions = CreateObject("roSGNode", "ContentNode")
    m.detailActionIds = []
    resume = wsResumeAt(m.ws, item.id)
    if storySavedOf(item) <> invalid then
        ' An interactive film goes on from its story's segment and choices.
        addAction(actions, "Continue the story", "resume")
        addAction(actions, "Start over", "restart")
    else if resume > 0 then
        addAction(actions, "Resume from " + fmtTime(resume), "resume")
        addAction(actions, "Play from the beginning", "restart")
    else
        addAction(actions, "Play", "play")
    end if
    if wsWatched(m.ws, item.id) then
        addAction(actions, "Mark unwatched", "unwatch")
    else
        addAction(actions, "Mark watched", "watch")
    end if
    m.detailResume = resume
    m.detailActions.content = actions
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
    if item = invalid or not mayOpen(item.id) then return
    if act = "resume" then
        pushView()
        startPlayback(item, m.detailResume, false)
    else if act = "play" or act = "restart" then
        if act = "restart" then storyStartOver(item)
        pushView()
        startPlayback(item, 0, false)
    else if act = "watch" then
        wsMarkWatched(m.ws, item.id, nowSecs())
        saveWatch(true)
        buildDetailActions(item)
    else if act = "unwatch" then
        wsMarkUnwatched(m.ws, item.id, nowSecs())
        saveWatch(true)
        buildDetailActions(item)
    end if
end sub

sub onSimilarResponse(res as object)
    if m.view = "detail" and m.detailItem <> invalid and res.itemId = m.detailItem.id then
        if res.count > 0 then
            m.similarRows.content = res.content
            m.similarRows.visible = true
        end if
    else if m.view = "show" and m.currentShow <> invalid and res.itemId = m.currentShow.id then
        if res.count > 0 and res.content <> invalid then
            ' More Like This joins the show page as its last row.
            row = res.content.GetChild(0)
            if row <> invalid and m.rows.content <> invalid and rowIndexOf("more-like-this") < 0 then
                m.rows.content.AppendChild(row)
                m.rowIds.Push("more-like-this")
                ' Arrays read back from node fields are fixed-size on the TV
                ' (Push is ignored), so copy each into a new array first.
                sizes = []
                sizes.Append(m.rows.rowItemSize)
                sizes.Push([196, 294])
                heights = []
                heights.Append(m.rows.rowHeights)
                heights.Push(294)
                spacing = []
                spacing.Append(m.rows.rowItemSpacing)
                spacing.Push([18, 0])
                labels = []
                labels.Append(m.rows.showRowLabel)
                labels.Push(true)
                m.rows.rowItemSize = sizes
                m.rows.rowHeights = heights
                m.rows.rowItemSpacing = spacing
                m.rows.showRowLabel = labels
            end if
        end if
    end if
end sub

sub onSimilarSelected()
    sel = m.similarRows.rowItemSelected
    row = m.similarRows.content.GetChild(sel[0])
    if row = invalid then return
    cell = row.GetChild(sel[1])
    if cell = invalid or cell.payload = invalid then return
    pushView()
    openTitle(cell.payload.id)
end sub

function detailKey(key as string) as boolean
    if key = "down" and m.detailActions.HasFocus() and m.similarRows.visible then
        m.similarRows.SetFocus(true)
        return true
    end if
    if key = "up" and m.similarRows.HasFocus() then
        m.detailActions.SetFocus(true)
        return true
    end if
    return false
end function

' ---------- the show page ----------

' Opens a show: its facts, Continue or Start watching, a row per season of
' wide episode cards, then More Like This. `focusEpisode` lands the remote on
' that episode (an episode card opens its show there).
sub showShowPage(sh as object, focusEpisode as dynamic, focus as dynamic)
    if sh = invalid or not mayOpen(sh.id) then return
    m.view = "show"
    m.currentShow = sh
    print "SCENE: show page "; sh.title
    m.crumb.text = crumbFor("shows")
    hideAll()
    setPosterUri(m.backdrop, sh.backdrop)
    m.showHeader.visible = true
    m.showTitle.text = sh.title
    m.showFacts.text = factsLine(sh, m.ws) + "  ·  " + sh.genres.Join(", ")
    ov = ""
    if sh.meta <> invalid and sh.meta.ov <> invalid then ov = sh.meta.ov
    cr = creditsLine(sh)
    if cr <> "" then ov = ov + "  " + cr
    m.showOverview.text = ov.Trim()

    up = showUpNextIndex(m.lib, sh, m.ws)
    actions = CreateObject("roSGNode", "ContentNode")
    a = CreateObject("roSGNode", "ContentNode")
    m.showUpNext = invalid
    if up >= 0 then
        ep = m.lib.byId[sh.eps[up]]
        m.showUpNext = ep
        if wsHasState(m.ws, sh.eps[0]) or up > 0 then
            a.title = "Continue Watching  " + episodeLabel(ep)
        else
            a.title = "Start Watching  " + episodeLabel(ep)
        end if
    else
        m.showUpNext = m.lib.byId[sh.eps[0]]
        a.title = "Watch Again from " + episodeLabel(m.showUpNext)
    end if
    actions.AppendChild(a)
    m.showActions.content = actions

    content = CreateObject("roSGNode", "ContentNode")
    ids = []
    target = invalid
    rowIndex = 0
    for each season in sh.seasons
        row = CreateObject("roSGNode", "ContentNode")
        row.title = "Season " + season.n.toStr()
        row.AddFields({ rowId: "season-" + season.n.toStr(), style: "episode" })
        col = 0
        for each epId in season.eps
            ep = m.lib.byId[epId]
            label = ep.title
            if Left(label, 8) <> "Episode " then label = "E" + ep.e.toStr() + "  " + label
            n = CreateObject("roSGNode", "ContentNode")
            n.title = label
            n.AddFields({ posterUri: ep.thumb, progressPct: libProgressPct(m.ws, ep.id), payload: { k: "ep", id: ep.id }, wide: true, hero: false, tileLabel: "" })
            row.AppendChild(n)
            if focusEpisode <> invalid and epId = focusEpisode then target = [rowIndex, col]
            if focusEpisode = invalid and focus = invalid and m.showUpNext <> invalid and epId = m.showUpNext.id then target = [rowIndex, col]
            col = col + 1
        end for
        content.AppendChild(row)
        ids.Push("season-" + season.n.toStr())
        rowIndex = rowIndex + 1
    end for
    applyRows(content, ids)
    m.rows.translation = [60, 330]
    if focus <> invalid then
        restoreRowFocus(focus)
    else if target <> invalid then
        m.rows.jumpToRowItem = target
    end if
    if focusEpisode = invalid and focus = invalid then
        m.showActions.SetFocus(true)
    else
        m.rows.SetFocus(true)
    end if
    requestRows("similar", { itemId: sh.id })
end sub

sub onShowPageSelect(p as object)
    if p.k = "ep" then
        if mayOpen(p.id) then
            pushView()
            openTitle(p.id)
        end if
    else if p.k = "s" then
        sh = m.lib.byId[p.id]
        if sh <> invalid and mayOpen(sh.id) then
            pushView()
            showShowPage(sh, invalid, invalid)
        end if
    end if
end sub

sub onShowAction()
    ep = m.showUpNext
    if ep = invalid or not mayOpen(ep.id) then return
    pushView()
    startPlayback(ep, wsResumeAt(m.ws, ep.id), false)
end sub

function showPageKey(key as string) as boolean
    if key = "up" and m.rows.HasFocus() then
        f = m.rows.rowItemFocused
        if f <> invalid and f.Count() > 0 and f[0] = 0 then
            m.showActions.SetFocus(true)
            return true
        end if
    end if
    if key = "down" and m.showActions.HasFocus() then
        m.rows.SetFocus(true)
        return true
    end if
    return false
end function
