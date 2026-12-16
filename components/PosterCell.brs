' One card in every RowList: a poster, a wide (16:9) card with its caption
' under the art, a utility or profile tile with its label, or the hero
' carousel's spotlight. Sized by the RowList (width and height).

sub init()
    m.art = m.top.findNode("art")
    m.caption = m.top.findNode("caption")
    m.progress = m.top.findNode("progress")
    m.card = m.top.findNode("card")
    m.tileLabel = m.top.findNode("tileLabel")
    m.heroText = m.top.findNode("heroText")
    m.artKey = ""
    m.artObserved = false
    m.caption.font = "font:SmallestSystemFont"
    m.caption.font.size = 19
    m.tileLabel.font = "font:MediumBoldSystemFont"
    m.tileLabel.font.size = 22
    fonts = [["heroCat", "font:MediumBoldSystemFont", 22], ["heroTitle", "font:LargeBoldSystemFont", 44], ["heroFacts", "font:MediumSystemFont", 22], ["heroOverview", "font:SmallSystemFont", 20], ["heroHint", "font:SmallestSystemFont", 18]]
    for each f in fonts
        n = m.top.findNode(f[0])
        n.font = f[1]
        n.font.size = f[2]
    end for
end sub

sub sizeArt(w as integer, h as integer)
    m.card.width = w
    m.card.height = h
    m.art.width = w
    m.art.height = h
    m.art.loadWidth = w
    m.art.loadHeight = h
end sub

sub layout()
    c = m.top.itemContent
    if c = invalid then return
    w = Int(m.top.width)
    h = Int(m.top.height)
    if w <= 0 then w = 196
    if h <= 0 then h = 294
    wide = c.HasField("wide") and c.wide = true
    hero = c.HasField("hero") and c.hero = true
    label = ""
    if c.HasField("tileLabel") and c.tileLabel <> invalid then label = c.tileLabel
    kind = ""
    if c.HasField("payload") and c.payload <> invalid then kind = c.payload.k
    tile = kind = "search" or kind = "shuffle" or kind = "home" or kind = "movies" or kind = "shows" or kind = "settings" or kind = "profile" or kind = "add"
    pct = 0
    if c.HasField("progressPct") then pct = c.progressPct
    art = ""
    if c.HasField("posterUri") and c.posterUri <> invalid then art = c.posterUri

    m.heroText.visible = hero
    m.tileLabel.visible = false
    setArt(art)
    if hero then
        sizeArt(w, h)
        m.caption.visible = false
        m.progress.width = 0
        m.top.findNode("heroShade").height = h
        m.top.findNode("heroCat").text = UCase(c.category)
        m.top.findNode("heroTitle").text = c.title
        m.top.findNode("heroFacts").text = c.facts
        m.top.findNode("heroOverview").text = c.overview
        return
    end if
    if tile then
        sizeArt(w, h)
        m.caption.visible = false
        m.progress.width = 0
        if label <> "" then
            m.tileLabel.text = label
            if h < 120 then
                ' A utility tile: the name sits right of the icon.
                m.tileLabel.horizAlign = "left"
                m.tileLabel.width = w - 66
                m.tileLabel.height = h
                m.tileLabel.translation = [60, 0]
            else
                m.tileLabel.horizAlign = "center"
                m.tileLabel.width = w
                m.tileLabel.height = 30
                m.tileLabel.translation = [0, h - 50]
            end if
            m.tileLabel.visible = true
        end if
        return
    end if
    if wide then
        artH = h - 34
        sizeArt(w, artH)
        m.caption.translation = [0, artH + 4]
        m.caption.width = w
        m.caption.text = c.title
        m.caption.visible = true
        m.progress.translation = [0, artH - 6]
        m.progress.width = Int(w * pct / 100)
        return
    end if
    ' A poster: the caption only when there is no art to name the title.
    artH = h
    if h > 200 then artH = h - 30
    sizeArt(w, artH)
    m.caption.translation = [0, artH + 4]
    m.caption.width = w
    m.caption.text = c.title
    m.caption.visible = art = ""
    m.progress.translation = [0, artH - 6]
    m.progress.width = Int(w * pct / 100)
end sub

' A /api/v1 server's picture ("mqart:<rid>:<kind>") comes from ArtTask, which
' fetches it with the device token; the card shows it once it is here.
sub setArt(art as string)
    if Left(art, 6) <> "mqart:" then
        m.artKey = ""
        m.art.uri = art
        return
    end if
    if m.artKey = art then return
    m.artKey = art
    m.art.uri = ""
    task = m.global.art
    if task = invalid then return
    if not m.artObserved then
        task.observeField("ready", "onArtReady")
        m.artObserved = true
    end if
    task.want = art
end sub

sub onArtReady()
    r = m.global.art.ready
    if r <> invalid and m.artKey <> "" and r.key = m.artKey then m.art.uri = r.uri
end sub

sub onFocus()
    m.caption.color = &h9b8fb0FF
    if m.top.focusPercent > 0.5 then m.caption.color = &hf5f0ebFF
end sub
