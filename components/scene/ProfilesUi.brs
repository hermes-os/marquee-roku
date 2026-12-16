' Who is watching: the profile picker at launch and from the profile tile in
' the utility row. Each profile has its own watch progress; a Kids profile
' sees only what Kids may see on every path (the LibraryTask filters every
' row, search and Play Something, and mayOpen refuses the rest).
'
' On the picker: OK chooses, the options key (*) on a profile deletes it,
' and the last tile adds one.

sub initProfiles()
    m.profStore = regStore("mq-profiles")
    m.watchStore = regStore("mq-watch")
    m.profiles = invalid
    m.profile = invalid
    m.ws = {}
    m.picker = m.top.findNode("picker")
    m.pickerRow = m.top.findNode("pickerRow")
    m.pickerHint = m.top.findNode("pickerHint")
    m.pickerRow.observeField("rowItemSelected", "onPickerSelected")
    m.pickerFromSwitch = false
    m.profileDialog = invalid
end sub

' Opens the profiles once the first catalog is here. CatalogTask has re-keyed
' the USB build's watch state to the catalog's ids by then (Legacy.brs), so
' the move into the first adult profile carries it under the ids it plays by.
sub openProfiles()
    if m.profiles <> invalid then return
    m.profiles = profOpen(m.profStore, m.watchStore, regStore("marquee"), regStore("marqueeflags"), invalid)
    m.profile = profFind(m.profiles.list, m.profiles.active)
end sub

sub applyProfileFonts()
    setFont(m.top.findNode("pickerTitle"), "font:LargeBoldSystemFont", 44)
    setFont(m.pickerHint, "font:SmallSystemFont", 20)
end sub

' The first screen once the library is here: the picker when more than one
' profile exists, else Home for the only one.
sub startAfterLibrary()
    if m.profiles.list.Count() = 1 then
        chooseProfile(m.profiles.list[0].id)
        return
    end if
    showPicker(false)
end sub

sub showPicker(fromSwitch as boolean)
    if fromSwitch and m.view <> "picker" then pushView()
    m.pickerFromSwitch = fromSwitch
    m.view = "picker"
    print "SCENE: profile picker"
    hideAll()
    m.crumb.text = ""
    setPosterUri(m.backdrop, "")
    content = CreateObject("roSGNode", "ContentNode")
    row = CreateObject("roSGNode", "ContentNode")
    focusCol = 0
    col = 0
    for each p in m.profiles.list
        art = "pkg:/images/pick-profile.png"
        if p.mat = 0 then art = "pkg:/images/pick-profile-kids.png"
        n = CreateObject("roSGNode", "ContentNode")
        n.title = p.name
        n.AddFields({ posterUri: art, progressPct: 0, payload: { k: "profile", id: p.id }, wide: false, hero: false, tileLabel: p.name })
        row.AppendChild(n)
        if m.profile <> invalid and p.id = m.profile.id then focusCol = col
        col = col + 1
    end for
    if m.profiles.list.Count() < PROFILE_MAX() then
        n = CreateObject("roSGNode", "ContentNode")
        n.title = "Add Profile"
        n.AddFields({ posterUri: "pkg:/images/pick-add.png", progressPct: 0, payload: { k: "add", id: "" }, wide: false, hero: false, tileLabel: "Add Profile" })
        row.AppendChild(n)
    end if
    content.AppendChild(row)
    m.pickerRow.content = content
    count = row.GetChildCount()
    width = count * 196 + (count - 1) * 24
    left = Int((1160 - width) / 2)
    if left < 0 then left = 0
    m.pickerRow.translation = [60 + left, 260]
    m.pickerRow.jumpToRowItem = [0, focusCol]
    m.pickerHint.text = "OK to choose   ·   * on a profile to delete it"
    m.picker.visible = true
    m.pickerRow.SetFocus(true)
end sub

sub onPickerSelected()
    sel = m.pickerRow.rowItemSelected
    cell = m.pickerRow.content.GetChild(0).GetChild(sel[1])
    if cell = invalid then return
    if cell.payload.k = "add" then
        askProfileName()
    else
        chooseProfile(cell.payload.id)
    end if
end sub

' A profile choice rebuilds Home from the top, on that profile's own progress.
sub chooseProfile(id as string)
    p = profFind(m.profiles.list, id)
    if p = invalid then return
    if m.profile <> invalid and m.wsDirty then saveWatch(true)
    profSetActive(m.profStore, m.profiles, id)
    m.profile = p
    applyProfileToLibrary()
    reloadWatch()
    m.wsSent = {}
    pullWatch(true)
    m.stack = []
    m.picker.visible = false
    m.rows.content = invalid
    showBrowse("home")
end sub

function pickerBack() as boolean
    if m.pickerFromSwitch and m.profile <> invalid then
        m.picker.visible = false
        popView()
        return true
    end if
    return false
end function

function pickerKey(key as string) as boolean
    if key = "options" then
        sel = m.pickerRow.rowItemFocused
        if sel = invalid or sel.Count() < 2 then return true
        cell = m.pickerRow.content.GetChild(0).GetChild(sel[1])
        if cell <> invalid and cell.payload.k = "profile" then confirmDelete(cell.payload.id)
        return true
    end if
    return false
end function

' ---------- add and delete ----------

sub askProfileName()
    d = CreateObject("roSGNode", "StandardKeyboardDialog")
    d.title = "New profile name"
    d.buttons = ["Next", "Cancel"]
    d.observeField("buttonSelected", "onProfileNameButton")
    m.profileDialog = d
    m.top.dialog = d
end sub

sub onProfileNameButton()
    d = m.profileDialog
    name = ""
    if d.buttonSelected = 0 then name = d.text.Trim()
    d.close = true
    m.profileDialog = invalid
    if name = "" then return
    m.newProfileName = name
    k = CreateObject("roSGNode", "StandardMessageDialog")
    k.title = "Is " + name + " a Kids profile?"
    k.message = ["A Kids profile sees only titles rated for kids and family."]
    k.buttons = ["No, all titles", "Yes, Kids"]
    k.observeField("buttonSelected", "onProfileKidsButton")
    m.profileDialog = k
    m.top.dialog = k
end sub

sub onProfileKidsButton()
    d = m.profileDialog
    mat = 3
    if d.buttonSelected = 1 then mat = 0
    d.close = true
    m.profileDialog = invalid
    profAdd(m.profStore, m.profiles, m.newProfileName, mat)
    showPicker(m.pickerFromSwitch)
end sub

sub confirmDelete(id as string)
    p = profFind(m.profiles.list, id)
    if p = invalid or m.profiles.list.Count() <= 1 then return
    m.deleteId = id
    d = CreateObject("roSGNode", "StandardMessageDialog")
    d.title = "Delete " + p.name + "?"
    d.message = ["Their watch history goes with them."]
    d.buttons = ["Cancel", "Delete"]
    d.observeField("buttonSelected", "onDeleteButton")
    m.profileDialog = d
    m.top.dialog = d
end sub

sub onDeleteButton()
    d = m.profileDialog
    doIt = d.buttonSelected = 1
    d.close = true
    m.profileDialog = invalid
    if not doIt then return
    wasActive = m.profile <> invalid and m.profile.id = m.deleteId
    if profDelete(m.profStore, m.watchStore, m.profiles, m.deleteId) then storyForget(m.storyStore, m.deleteId)
    if wasActive then
        m.profile = invalid
        m.ws = {}
        m.stack = []
        m.pickerFromSwitch = false
    end if
    showPicker(m.pickerFromSwitch)
end sub
