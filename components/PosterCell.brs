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
    m.caption.text = c.title
    if c.HasField("posterUri") and c.posterUri <> "" then
        m.art.uri = c.posterUri
        m.caption.visible = false
    else
        m.art.uri = ""
        m.caption.visible = true
    end if
    w = 0
    if c.HasField("progressPct") then w = Int(196 * c.progressPct / 100)
    m.progress.width = w
end sub

sub onFocus()
    m.caption.color = &h9b8fb0FF
    if m.top.focusPercent > 0.5 then m.caption.color = &hf5f0ebFF
end sub
