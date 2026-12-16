' Test driver for ArtTask's picture cache: tests/brs_runner.py runs it under
' brs-cli with components/ArtTask.brs and the libraries ArtTask.xml loads,
' against the stand-in /api/v1 server (tests/mock_api.py). The task's own
' want, pump, start, finished and resetAll run; only its message loop is
' this driver's.
' Input: ext1:/input.json { settings, url, keys, maxFiles }. Output: one
' "RESULT:" line of JSON.

sub main()
    inp = ParseJson(ReadAsciiFile("ext1:/input.json"))
    sec = CreateObject("roRegistrySection", "mq-settings")
    sec.Write("cfg", inp.settings)
    sec.Flush()
    m.top = { server: inp.url, ready: invalid }
    artInit(CreateObject("roMessagePort"))
    m.maxFiles = inp.maxFiles
    out = { first: [] }
    ' one picture more than the folder keeps: the first one is deleted
    for each key in inp.keys
        out.first.Push(artFetch(key))
    end for
    out.files = m.files.Count()
    ' a card scrolled back to the first picture
    out.again = artFetch(inp.keys[0])
    ' a download cancelled half way (the server changed): nothing of it stays
    key = inp.keys[1]
    m.top.ready = invalid
    want(key)
    pump()
    path = ""
    for each id in m.active
        path = m.active[id].path
    end for
    out["cancelPath"] = path
    ' the part that had arrived (brs-cli writes nothing before the event)
    if path <> "" then WriteAsciiFile(path, "half a picture")
    resetAll(false)
    out["leftAfterCancel"] = m.fs.Exists(path)
    out["afterCancel"] = artFetch(key)
    print "RESULT:" + FormatJson(out)
end sub

' Asks for one picture and runs the task until it answers.
function artFetch(key as string) as object
    m.top.ready = invalid
    want(key)
    pump()
    while m.active.Count() > 0
        msg = Wait(10000, m.port)
        if type(msg) <> "roUrlEvent" then exit while
        finished(msg)
        pump()
    end while
    r = m.top.ready
    if r = invalid then return { uri: invalid, exists: false }
    return { uri: r.uri, exists: r.uri <> "" and m.fs.Exists(r.uri) }
end function
