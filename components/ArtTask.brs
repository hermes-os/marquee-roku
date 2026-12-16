' Artwork from a /api/v1 server, which serves it only with the device token.
' Poster nodes cannot be trusted with a header (the scene's HTTP agent would
' carry it to every host, TMDB's image server too), so this task fetches
' each picture with the token into tmp: and hands the cards the file.
'
' Fields: server (in: the catalog's server address), want (in: an art key
' "mqart:<rid>:<kind>"), reset (in: forget what was fetched, Refresh Catalog
' Cache), ready (out: { key, uri }; uri "" when the server has none).
' The newest wish goes first, so the cards on screen fill before the ones
' scrolled past; at most three downloads run at once. The folder (tmp:, the
' device's own scratch space, gone when the channel closes) keeps the last
' 250 pictures; a card that asks for an older one gets it fetched again.

sub init()
    m.top.functionName = "artMain"
end sub

' Pictures sit at the top of tmp: as mqart-<server>-<rid>-<kind>.jpg.
function artPrefix() as string
    return "mqart-"
end function

sub artMain()
    port = CreateObject("roMessagePort")
    m.top.observeField("want", port)
    m.top.observeField("reset", port)
    m.top.observeField("server", port)
    artInit(port)
    while true
        msg = Wait(0, port)
        if type(msg) = "roSGNodeEvent" then
            f = msg.getField()
            if f = "want" then
                want(msg.getData())
            else if f = "reset" then
                resetAll(true)
            else if f = "server" then
                resetAll(false)
            end if
        else if type(msg) = "roUrlEvent" then
            finished(msg)
        end if
        pump()
    end while
end sub

sub artInit(port as object)
    m.port = port
    ' pictures kept in tmp: (tests/brs/art_driver.brs keeps fewer)
    m.maxFiles = 250
    m.fs = CreateObject("roFileSystem")
    m.queue = []
    m.queued = {}
    m.done = {}
    m.active = {}
    m.activeKeys = {}
    m.srv = invalid
    m.announced = false
    m.files = []
    for each name in m.fs.GetDirectoryListing("tmp:/")
        if Left(name, Len(artPrefix())) = artPrefix() then m.files.Push("tmp:/" + name)
    end for
end sub

sub want(key as dynamic)
    if key = invalid or Left(key, 6) <> "mqart:" then return
    if m.done.DoesExist(key) then
        uri = m.done[key]
        ' a picture past the newest 250 was deleted: fetch it again
        if uri = "" or m.fs.Exists(uri) then
            m.top.ready = { key: key, uri: uri }
            return
        end if
        m.done.Delete(key)
    end if
    if m.activeKeys.DoesExist(key) then return
    if m.queued.DoesExist(key) then
        ' wanted again: to the front
        for i = 0 to m.queue.Count() - 1
            if m.queue[i] = key then
                m.queue.Delete(i)
                exit for
            end if
        end for
    end if
    m.queued[key] = true
    m.queue.Push(key)
end sub

sub resetAll(wipe as boolean)
    ' a cancelled download leaves part of a file, which start() would take
    ' for the whole picture
    for each id in m.active
        m.active[id].xfer.AsyncCancel()
        DeleteFile(m.active[id].path)
    end for
    m.active = {}
    m.activeKeys = {}
    m.queue = []
    m.queued = {}
    m.done = {}
    m.srv = invalid
    if wipe then
        for each path in m.files
            DeleteFile(path)
        end for
        m.files = []
        print "ART: cache cleared"
    end if
end sub

' The server and token the pictures come from, from the settings.
function currentServer() as dynamic
    if m.srv <> invalid then return m.srv
    url = m.top.server
    if url = invalid or url = "" then return invalid
    cfg = setLoad(regStore("mq-settings"))
    rec = setFind(cfg, url)
    tok = ""
    if rec <> invalid then tok = rec.tok
    m.srv = { url: url, tok: tok, tag: sha8(url) }
    return m.srv
end function

sub pump()
    while m.active.Count() < 3 and m.queue.Count() > 0
        key = m.queue.Pop()
        m.queued.Delete(key)
        start(key)
    end while
end sub

sub start(key as string)
    srv = currentServer()
    parts = key.Split(":")
    if srv = invalid or parts.Count() <> 3 or parts[1] = "" then
        m.done[key] = ""
        m.top.ready = { key: key, uri: "" }
        return
    end if
    path = "tmp:/" + artPrefix() + srv.tag + "-" + parts[1] + "-" + parts[2] + ".jpg"
    if m.fs.Exists(path) then
        m.done[key] = path
        m.top.ready = { key: key, uri: path }
        return
    end if
    xfer = CreateObject("roUrlTransfer")
    xfer.SetMessagePort(m.port)
    xfer.SetUrl(srv.url + "/api/v1/artwork/" + parts[1] + "/" + parts[2])
    if LCase(Left(srv.url, 8)) = "https://" then
        xfer.SetCertificatesFile("common:/certs/ca-bundle.crt")
        xfer.InitClientCertificates()
    end if
    if srv.tok <> "" then xfer.AddHeader("Authorization", "Bearer " + srv.tok)
    if not m.announced then
        print "ART: pictures from "; setHostLabel(srv.url)
        m.announced = true
    end if
    if xfer.AsyncGetToFile(path) then
        m.active[xfer.GetIdentity().ToStr()] = { key: key, xfer: xfer, path: path }
        m.activeKeys[key] = true
    else
        m.done[key] = ""
        m.top.ready = { key: key, uri: "" }
    end if
end sub

sub finished(ev as object)
    id = ev.GetSourceIdentity().ToStr()
    job = m.active[id]
    if job = invalid then return
    m.active.Delete(id)
    m.activeKeys.Delete(job.key)
    code = ev.GetResponseCode()
    uri = ""
    if code = 200 then
        uri = job.path
        m.files.Push(job.path)
        while m.files.Count() > m.maxFiles
            ' its key stays in m.done; want() finds the file gone
            DeleteFile(m.files.Shift())
        end while
    else
        DeleteFile(job.path)
        if code <> 404 then print "ART: "; code; " for "; job.key
    end if
    ' A picture that would not come stays blank until the next reset; a
    ' server that was unreachable is asked again on the next wish.
    if code = 200 or code = 404 or code = 403 then m.done[job.key] = uri
    m.top.ready = { key: job.key, uri: uri }
end sub
