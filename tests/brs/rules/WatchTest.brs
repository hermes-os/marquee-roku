function suite_watch() as object
    return [
        ["watched at nine tenths", tWatchNineTenths],
        ["watched inside the last five minutes", tWatchCredits],
        ["resume point from 120 s", tWatchResume120],
        ["no resume point under five minutes", tWatchShortTitle],
        ["a stop before 120 s keeps the older point", tWatchKeepsOlder],
        ["completion writes watched at zero", tWatchCompletion],
        ["a peek inside the credits of a short file writes nothing", tWatchPeek],
        ["no expiry: an old resume point still resumes", tWatchNoExpiry],
        ["encode and decode keep every state", tWatchRoundTrip],
        ["watched episodes fold into season bitmaps", tWatchBitmaps],
        ["several profiles and 1,000+ episodes stay within the registry", tWatchBudget],
        ["a full registry loses year-old resume points, then the longest unplayed", tWatchSqueezeOrder]
    ]
end function

sub tWatchNineTenths(t as object)
    tTrue(t, wsWatchedToTheEnd(1080, 1200), "1080 of 1200 is 90%")
    tFalse(t, wsWatchedToTheEnd(899, 1200), "899 of 1200 is short of both")
    tTrue(t, wsWatchedToTheEnd(270, 300), "270 of 300 is 90%")
    tFalse(t, wsWatchedToTheEnd(269, 300), "269 of 300 is under 90% and the file is not longer than the credits")
    tFalse(t, wsWatchedToTheEnd(100, 0), "an unknown length is never watched")
end sub

sub tWatchCredits(t as object)
    ' 20 minutes: the credits stretch starts at 900, before nine tenths (1080).
    tTrue(t, wsWatchedToTheEnd(900, 1200), "exactly five minutes left")
    tFalse(t, wsWatchedToTheEnd(899, 1200), "five minutes and a second left")
    ' A file of exactly five minutes is judged by its fraction alone.
    tFalse(t, wsWatchedToTheEnd(1, 300), "300 s file: the credits rule needs a longer file")
    tTrue(t, wsWatchedToTheEnd(1, 301), "301 s file: one second in is inside the last five minutes")
end sub

sub tWatchResume120(t as object)
    tTrue(t, wsIsResumePoint(120, 3600), "120 s is a resume point")
    tFalse(t, wsIsResumePoint(119, 3600), "119 s is not")
    tTrue(t, wsIsResumePoint(500, 0), "an unknown length does not disqualify")
    ws = {}
    tFalse(t, wsRecord(ws, "a", 119, 3600, 1000), "119 s writes nothing")
    tEq(t, ws.Count(), 0, "nothing stored")
    tTrue(t, wsRecord(ws, "a", 120, 3600, 1000), "120 s writes")
    tEq(t, ws.a.p, 120, "position kept")
    tEq(t, ws.a.w, 0, "not watched")
end sub

sub tWatchShortTitle(t as object)
    tFalse(t, wsIsResumePoint(200, 299), "a 299 s title never resumes")
    tTrue(t, wsIsResumePoint(200, 300), "a 300 s title may resume")
    ws = {}
    tFalse(t, wsRecord(ws, "a", 200, 299, 1), "nothing for 200 s of 299")
end sub

sub tWatchKeepsOlder(t as object)
    ws = {}
    wsRecord(ws, "a", 1500, 6000, 100)
    tFalse(t, wsRecord(ws, "a", 60, 6000, 200), "60 s does not replace")
    tEq(t, ws.a.p, 1500, "the older point stays")
    tEq(t, ws.a.t, 100, "its time stays")
    tEq(t, wsResumeAt(ws, "a"), 1500, "resumes at the older point")
end sub

sub tWatchCompletion(t as object)
    ws = {}
    tTrue(t, wsRecord(ws, "a", 5400, 6000, 100), "90% records")
    tEq(t, ws.a.w, 1, "watched")
    tEq(t, ws.a.p, 0, "watched starts from the beginning")
    tEq(t, wsResumeAt(ws, "a"), 0, "no resume")
    tTrue(t, wsRecord(ws, "b", 5700, 6000, 100), "inside the credits records")
    tEq(t, ws.b.w, 1, "watched in the credits")
end sub

sub tWatchPeek(t as object)
    ws = {}
    ' 400 s file, 110 s in: inside the last five minutes, not nine tenths,
    ' not a resume point.
    tFalse(t, wsRecord(ws, "a", 110, 400, 1), "a peek is not recorded")
end sub

sub tWatchNoExpiry(t as object)
    ws = {}
    wsRecord(ws, "a", 3000, 7200, 1)
    tEq(t, wsResumeAt(ws, "a"), 3000, "a resume point from 1970 still resumes")
end sub

sub tWatchRoundTrip(t as object)
    ws = { "m1": { p: 1234, d: 7000, w: 0, t: 1795393980 }, "m2": { p: 0, d: 6000, w: 1, t: 1795300020 }, "m3": { p: 0, d: 0, w: 1, t: 0 } }
    text = wsEncode(ws, invalid)
    back = wsDecode(text, invalid)
    tEq(t, back.Count(), 3, "three records")
    tEq(t, back.m1.p, 1234, "position")
    tEq(t, back.m1.d, 7000, "length")
    tEq(t, back.m1.t, 1795393980, "time to the minute")
    tEq(t, back.m2.w, 1, "watched")
    tEq(t, back.m3.w, 1, "bare watched mark")
end sub

sub tWatchBitmaps(t as object)
    cat = fxCatalog(2, 2, 25)
    lib = libBuild(cat, {})
    show = lib.shows[1]
    ws = {}
    for i = 0 to 19
        ws[show.eps[i]] = { p: 0, d: 1300, w: 1, t: 1795000000 + i * 60 }
    end for
    ws[show.eps[20]] = { p: 400, d: 1300, w: 0, t: 1795009999 }
    text = wsEncode(ws, lib)
    tTrue(t, Len(text) < 200, "20 watched episodes fold into a few characters: " + Len(text).toStr())
    back = wsDecode(text, lib)
    for i = 0 to 19
        tEq(t, back[show.eps[i]].w, 1, "episode " + i.toStr() + " still watched")
    end for
    tEq(t, back[show.eps[19]].t, (ws[show.eps[19]].t \ 60) * 60, "the newest watched keeps its time, to the minute")
    tEq(t, back[show.eps[20]].p, 400, "the episode in progress keeps its point")
    tEq(t, showUpNextIndex(lib, show, back), 20, "up next survives the fold")
end sub

function tFakeStore() as object
    return {
        data: {},
        read: function(key as string) as dynamic
            return m.data[key]
        end function,
        write: sub(key as string, value as string)
            m.data[key] = value
        end sub,
        remove: sub(key as string)
            m.data.Delete(key)
        end sub,
        keys: function() as object
            return m.data.Keys()
        end function,
        flush: sub()
        end sub
    }
end function

sub tWatchBudget(t as object)
    lib = tBigLib()
    store = tFakeStore()
    state = { list: [{ id: "a", name: "A", mat: 3 }, { id: "b", name: "B", mat: 3 }, { id: "c", name: "C", mat: 3 }, { id: "d", name: "D", mat: 0 }], active: "a" }
    episodes = 0
    for each p in state.list
        ws = {}
        for each sh in lib.shows
            for each id in sh.eps
                ws[id] = { p: 0, d: 1400, w: 1, t: 1790000000 + episodes }
                episodes = episodes + 1
            end for
        end for
        n = 0
        for each mv in lib.movies
            n = n + 1
            if n <= 300 then ws[mv.id] = { p: 0, d: 6000, w: 1, t: 1780000000 + n * 600 }
            if n > 300 and n <= 360 then ws[mv.id] = { p: 900 + n, d: 6000, w: 0, t: 1781000000 + n * 600 }
        end for
        profSaveWatch(store, state, p.id, ws, lib, true)
    end for
    total = 0
    for each p in state.list
        total = total + profEntryBytes(p.id, store.data[p.id])
    end for
    tTrue(t, episodes > 1000 * 4, "every profile watched over 1,000 episodes")
    print "    4 profiles x "; episodes \ 4; " episodes + 360 movies: "; total; " of "; wsBudget(); " registry bytes"
    tTrue(t, total <= wsBudget(), "all profiles together, keys and values: " + total.toStr() + " bytes")
    ' The last profile saved keeps its episodes watched.
    back = profLoadWatch(store, "d", lib)
    allWatched = true
    for each sh in lib.shows
        for each id in sh.eps
            if not wsWatched(back, id) then allWatched = false
        end for
    end for
    tTrue(t, allWatched, "episode marks survive compaction")
    ' A single profile with ordinary use loses nothing.
    one = { list: [{ id: "a", name: "A", mat: 3 }], active: "a" }
    store2 = tFakeStore()
    ws = {}
    for i = 0 to 120
        ws[lib.movies[i].id] = { p: 0, d: 6000, w: 1, t: 1780000000 + i * 600 }
    end for
    profSaveWatch(store2, one, "a", ws, lib, true)
    back = profLoadWatch(store2, "a", lib)
    tEq(t, back[lib.movies[50].id].t, (ws[lib.movies[50].id].t \ 60) * 60, "times kept when there is room")
end sub

sub tWatchSqueezeOrder(t as object)
    day = 86400
    now = 1790000000
    ws = {}
    ws["oldwatch"] = { p: 0, d: 6000, w: 1, t: now - 400 * day }
    ws["oldresume"] = { p: 900, d: 6000, w: 0, t: now - 366 * day }
    ws["recentwatch"] = { p: 0, d: 6000, w: 1, t: now - 30 * day }
    ws["newresume"] = { p: 1200, d: 6000, w: 0, t: now }
    full = Len(wsEncode(ws, invalid))
    ' Room for all but one record: the year-old resume point goes first,
    ' although a watched mark is older still.
    text = wsEncodeWithin(ws, invalid, full - 30)
    back = wsDecode(text, invalid)
    tFalse(t, back.DoesExist("oldresume"), "the year-old resume point goes")
    tTrue(t, back.DoesExist("oldwatch"), "the older watched mark stays (without its time)")
    tEq(t, back["newresume"].p, 1200, "the newest resume point stays")
    ' Tighter: then whatever was played longest ago.
    ws2 = {}
    ws2["oldwatch"] = { p: 0, d: 6000, w: 1, t: now - 400 * day }
    ws2["recentresume"] = { p: 900, d: 6000, w: 0, t: now - 20 * day }
    ws2["recentwatch"] = { p: 0, d: 6000, w: 1, t: now - 30 * day }
    ws2["newresume"] = { p: 1200, d: 6000, w: 0, t: now }
    back = wsDecode(wsEncodeWithin(ws2, invalid, 60), invalid)
    tEq(t, back.Count(), 2, "two records fit")
    tTrue(t, back.DoesExist("newresume") and back.DoesExist("recentresume"), "the two played last: " + FormatJson(back.Keys()))
end sub
