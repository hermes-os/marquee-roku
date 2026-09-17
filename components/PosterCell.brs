sub init()
    m.art = m.top.findNode("art")
    m.caption = m.top.findNode("caption")
    m.progress = m.top.findNode("progress")
    m.card = m.top.findNode("card")
    m.caption.font = "font:SmallestSystemFont"
    m.caption.font.size = 19
end sub

sub onContent()
    c = m.top.itemContent
    if c = invalid then return
    wide = c.HasField("wide") and c.wide

    if wide then
        ' 16:9 episode thumb, caption always under the art
        m.card.width = 348
        m.card.height = 196
        m.art.width = 348
        m.art.height = 196
        m.art.loadWidth = 348
        m.art.loadHeight = 196
        m.caption.translation = [0, 200]
        m.caption.width = 348
        m.progress.translation = [0, 190]
        barW = 348
    else
        m.card.width = 196
        m.card.height = 264
        m.art.width = 196
        m.art.height = 264
        m.art.loadWidth = 196
        m.art.loadHeight = 264
        m.caption.translation = [0, 268]
        m.caption.width = 196
        m.progress.translation = [0, 258]
        barW = 196
    end if

    m.caption.text = c.title
    if c.HasField("posterUri") and c.posterUri <> "" then
        m.art.uri = c.posterUri
        m.caption.visible = wide
    else
        m.art.uri = ""
        m.caption.visible = true
    end if
    w = 0
    if c.HasField("progressPct") then w = Int(barW * c.progressPct / 100)
    m.progress.width = w
end sub

sub onFocus()
    m.caption.color = &h9b8fb0FF
    if m.top.focusPercent > 0.5 then m.caption.color = &hf5f0ebFF
end sub
