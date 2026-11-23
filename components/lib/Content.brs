' ContentNode trees for the browse RowList, built where the rows are (the
' LibraryTask thread) so the render thread only swaps them in.
'
' A row node: title, rowId, style ("poster", "wide" or "hero"). A card node:
' title, posterUri, progressPct, wide, hero, payload { k, id }.

function contentCard(title as string, art as string, pct as integer, k as string, id as string, wide as boolean) as object
    n = CreateObject("roSGNode", "ContentNode")
    n.title = title
    n.AddFields({ posterUri: art, progressPct: pct, payload: { k: k, id: id }, wide: wide, hero: false, tileLabel: "" })
    return n
end function

function contentPoster(item as object) as string
    if item.poster <> invalid and item.poster <> "" then return item.poster
    if item.meta <> invalid then return tmdbImage("w342", item.meta.pp)
    return ""
end function

function contentWideArt(item as object) as string
    if item.backdrop <> "" then return item.backdrop
    return contentPoster(item)
end function

function contentYearTitle(item as object) as string
    if item.year > 0 then return item.title + " (" + item.year.toStr() + ")"
    return item.title
end function

' One card for a row entry; invalid when the title is gone.
function contentCardFor(card as object, lib as object, ws as object, wide as boolean) as dynamic
    it = lib.byId[card.id]
    if it = invalid then return invalid
    if card.k = "m" then
        if wide then return contentCard(contentYearTitle(it), contentWideArt(it), libProgressPct(ws, it.id), "m", it.id, true)
        return contentCard(contentYearTitle(it), contentPoster(it), libProgressPct(ws, it.id), "m", it.id, false)
    else if card.k = "s" then
        return contentCard(it.title, contentPoster(it), 0, "s", it.id, false)
    else if card.k = "e" then
        sh = lib.byId[it.showId]
        return contentCard(sh.title + "  " + episodeLabel(it), it.thumb, libProgressPct(ws, it.id), "e", it.id, true)
    end if
    return invalid
end function

function contentRowStyle(row as object) as string
    for each c in row.cards
        if c.k = "e" then return "wide"
    end for
    if row.id = "continue-watching" or row.id = "recently-watched" then return "wide"
    return "poster"
end function

function contentHeroCard(h as object, lib as object) as object
    it = lib.byId[h.id]
    n = contentCard(h.title, h.backdrop, 0, "hero", h.play, true)
    n.hero = true
    overview = ""
    facts = []
    if it <> invalid then
        if it.meta <> invalid and it.meta.ov <> invalid then overview = it.meta.ov
        if it.year > 0 then facts.Push(it.year.toStr())
        if it.k = "s" then
            facts.Push(it.seasons.Count().toStr() + " Season" + txPlural(it.seasons.Count()))
        else if it.meta <> invalid and it.meta.rt <> invalid and it.meta.rt > 0 then
            facts.Push(runtimeLabel(it.meta.rt * 60))
        end if
        if it.meta <> invalid and it.meta.ce <> invalid and it.meta.ce <> "" then facts.Push(it.meta.ce)
        if it.genres.Count() > 0 then facts.Push(it.genres[0])
    end if
    art = h.backdrop
    if art = "" and it <> invalid then art = contentPoster(it)
    n.posterUri = art
    n.AddFields({ category: h.cat, overview: overview, facts: txJoin(facts, "  ·  "), showId: "" })
    if h.k = "s" then n.showId = h.id
    return n
end function

function txPlural(n as integer) as string
    if n = 1 then return ""
    return "s"
end function

' The RowList content: the hero row (when there are spotlights), then the rows.
function contentRows(rows as object, hero as object, lib as object, ws as object) as object
    root = CreateObject("roSGNode", "ContentNode")
    if hero.Count() > 0 then
        hr = CreateObject("roSGNode", "ContentNode")
        hr.title = ""
        hr.AddFields({ rowId: "hero", style: "hero" })
        for each h in hero
            hr.AppendChild(contentHeroCard(h, lib))
        end for
        root.AppendChild(hr)
    end if
    for each r in rows
        style = contentRowStyle(r)
        rn = CreateObject("roSGNode", "ContentNode")
        rn.title = r.title
        rn.AddFields({ rowId: r.id, style: style })
        for each c in r.cards
            node = contentCardFor(c, lib, ws, style = "wide")
            if node <> invalid then rn.AppendChild(node)
        end for
        if rn.GetChildCount() > 0 then root.AppendChild(rn)
    end for
    return root
end function
