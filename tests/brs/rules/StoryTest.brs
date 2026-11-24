' The story engine (components/lib/Story.brs) over the shipped map
' (data/bandersnatch.json). Every path below was played by the reference web
' player (BandersnatchInteractive's scripts.js, run under node by
' tools/story_reference.js) with the same picks, and gave the same segments
' and ending.

function suite_story() as object
    return [
        ["the film by its title, year and length", tStoryMatch],
        ["all defaults from 1A", tStoryDefaults],
        ["leap through the window, then exit to credits", tStoryLeap],
        ["the phone code 20541", tStoryCode],
        ["kill Dad, chop up the body, exit to credits", tStoryChop],
        ["follow Colin, then exit at 'Who's there?'", tStoryColin],
        ["go back from an ending keeps the story's state", tStoryGoBack],
        ["accepting the job twice: the early ending and back", tStoryAccept],
        ["a choice only the remembered state offers", tStoryGatedChoice],
        ["P.A.C.S. or the Netflix logo, by the state", tStoryGatedPacs],
        ["a choice's group resolves before its own state is set", tStoryResolveFirst],
        ["a choice point that ends before its segment leaves nothing picked", tStoryFakeChoice],
        ["an ending's screen jumps at once, a story choice at the segment end", tStoryPickTiming],
        ["preconditions read as Netflix writes them", tStoryConditions],
        ["the countdown runs from the choices showing to the default", tStoryCountdown],
        ["seeking stays inside the segment and never skips a moment", tStorySeekRange],
        ["seeking back before a choice point asks it again", tStorySeekBack],
        ["a saved story comes back whole", tStorySaveRoundTrip],
        ["resume: where it was left, or from the choice point's start", tStoryResume],
        ["progress counts against 90 minutes, never the 5-hour master", tStoryProgress],
        ["jumps land on a segment's first frame, before the last one ends", tStoryTiming],
        ["the saved story per profile in the registry", tStoryStore]
    ]
end function

function tStoryMap() as object
    if m.storyMap = invalid then m.storyMap = storyMapLoad("pkg:/data/bandersnatch.json")
    return m.storyMap
end function

' The first choice point of a segment.
function tStoryChoiceIn(segId as string) as dynamic
    for each mo in storyMoments(tStoryMap(), segId)
        if mo.k = "c" then return mo
    end for
    return invalid
end function

sub tStoryPath(t as object, picks as object, expected as string, ending as string)
    r = storyPlayPath(tStoryMap(), picks, 400)
    tEq(t, r.path.Join(" "), expected, "segments")
    tEq(t, r.end, ending, "ending")
end sub

sub tStoryMatch(t as object)
    map = tStoryMap()
    tTrue(t, map <> invalid, "the map loads")
    tTrue(t, storyMatches(map, "Black Mirror Bandersnatch", 2018), "the library's folder name")
    tTrue(t, storyMatches(map, "Black Mirror: Bandersnatch", 2018), "with the colon")
    tTrue(t, storyMatches(map, "Bandersnatch", 2018), "the short title")
    tFalse(t, storyMatches(map, "Black Mirror Bandersnatch", 2017), "another year")
    tFalse(t, storyMatches(map, "Black Mirror", 2018), "another title")
    tFalse(t, storyMatches(map, "Bandersnatch Returns", 2018), "a title that only contains it")
    tTrue(t, storyIsMaster(map, 18734.24), "the 5:12:14 master")
    tTrue(t, storyIsMaster(map, 18740), "a remux a few seconds longer")
    tFalse(t, storyIsMaster(map, 5580), "the 93-minute single-path cut")
    tFalse(t, storyIsMaster(map, 18760), "26 seconds off")
    tFalse(t, storyIsMaster(map, 0), "no length yet")
    tFalse(t, storyIsMaster(map, invalid), "no length at all")
    tFalse(t, storyIsMaster(invalid, 18734.24), "no map")
end sub

sub tStoryDefaults(t as object)
    tStoryPath(t, [], "1A 1E 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vfs 3Y SS17 3Vx 3Z 3AH 4C2 7A 7B 7C 7D 7L SS51 R4 3M 3N 8L SS20 3Nx 3Q 3S ZHw6 3AC2 5A 5H 5V 5QA 5UA 5AD 5AF 8Q SS52 Z7c 5VA 5Mp 8K S37A R2 3AD3 8J 8JA SS57 R6 3AF1 6A 6D 8D 0Cr4", "exitToPostPlay")
end sub

sub tStoryLeap(t as object)
    tStoryPath(t, [["7D", "LEAP THROUGH THE WINDOW"], ["SS51", "EXIT TO CREDITS"]], "1A 1E 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vfs 3Y SS17 3Vx 3Z 3AH 4C2 7A 7B 7C 7D 7L SS51 0cr2", "exitToPostPlay")
end sub

sub tStoryCode(t as object)
    ' The credits after 0cr3 have no exit of their own: the film ends with the
    ' master's last segment.
    tStoryPath(t, [["6A", "20541"]], "1A 1E 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vfs 3Y SS17 3Vx 3Z 3AH 4C2 7A 7B 7C 7D 7L SS51 R4 3M 3N 8L SS20 3Nx 3Q 3S ZHw6 3AC2 5A 5H 5V 5QA 5UA 5AD 5AF 8Q SS52 Z7c 5VA 5Mp 8K S37A R2 3AD3 8J 8JA SS57 R6 3AF1 6A 6C 8D 0cr3 IDNT", "film")
end sub

sub tStoryChop(t as object)
    tStoryPath(t, [["5A", "KILL DAD"], ["5V", "CHOP UP BODY"], ["S59A", "EXIT TO CREDITS"]], "1A 1E 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vfs 3Y SS17 3Vx 3Z 3AH 4C2 7A 7B 7C 7D 7L SS51 R4 3M 3N 8L SS20 3Nx 3Q 3S ZHw6 3AC2 5A 5H 5V 5Mpc 8K S59A 0cr1", "exitToPostPlay")
end sub

sub tStoryColin(t as object)
    tStoryPath(t, [["3J", "FOLLOW COLIN"], ["SS54", "EXIT TO CREDITS"]], "1A 1E 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3M 3N 8L SS20 3Nx 3Q 3R 3U 3Xcd 3Wbs 3Y SS18 3Vx 3Z 3AB 4C2 7A 7B 7C 7D 7L SS54 0cr2", "exitToPostPlay")
end sub

sub tStoryGoBack(t as object)
    ' "Chop or bury?" goes back to the body, and the recap (Z7c) is the one
    ' the remembered choices call for.
    tStoryPath(t, [["1A", "FROSTIES"], ["5A", "KILL DAD"], ["5V", "CHOP UP BODY"], ["S59A", "CHOP OR BURY?"], ["5VA", "BURY BODY"]], "1A 1D 1H 8A 1HA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vff 3Y SS17 3Vx 3Z 3AH 4C2 7A 7B 7C 7D 7L SS51 R4 3M 3N 8L SS20 3Nx 3Q 3S ZHw6 3AC2 5A 5H 5V 5Mpc 8K S59A Z7c 5VA 5Q 5U 5AG 5AH 8M SS56 R2 3AD3 8J 8JA SS57 R6 3AF1 6A 6D 8D 0Cr4", "exitToPostPlay")
end sub

sub tStoryAccept(t as object)
    tStoryPath(t, [["1H", "ACCEPT"], ["1HA", "ACCEPT"]], "1A 1E 1H 8A 1HA 8Aa SS10 1PA 1Qtt 2B 1R 3B SS13 3Ax 3C 3J 3R 3U 3X 8B SS15 3Xxa 3Vfs 3Y SS17 3Vx 3Z 3AH 4C2 7A 7B 7C 7D 7L SS51 R4 3M 3N 8L SS20 3Nx 3Q 3S ZHw6 3AC2 5A 5H 5V 5QA 5UA 5AD 5AF 8Q SS52 Z7c 5VA 5Mp 8K S37A R2 3AD3 8J 8JA SS57 R6 3AF1 6A 6D 8D 0Cr4", "exitToPostPlay")
end sub

' The labels of the first choice point of the segment `group` resolves to,
' with `vars` set over the starting state.
function tStoryOffered(group as string, vars as object) as object
    map = tStoryMap()
    st = storyNew(map)
    storyApply(st.vars, vars)
    seg = storyGroup(map, st.vars, group)
    if seg = "" then return []
    storyEnter(map, st, seg)
    for each mo in storyMoments(map, seg)
        for each ev in storyTick(map, st, mo.s)
            if ev.kind = "choice" then
                labels = []
                for each c in storyOpenChoice(map, st).ch
                    labels.Push(c.l)
                end for
                return labels
            end if
        end for
    end for
    return []
end function

sub tStoryGatedChoice(t as object)
    ' Dr Haynes's pills: "THROW THEM AWAY" is there only once Stefan has
    ' looked into the conspiracy (p_cd).
    base = { p_vh: true, p_3s: true, p_tud: false, p_cd: false }
    tEq(t, tStoryOffered("VisitHaynesChoice", base).Join("/"), "TAKE THEM/FLUSH THEM", "without p_cd")
    base.p_cd = true
    tEq(t, tStoryOffered("VisitHaynesChoice", base).Join("/"), "THROW THEM AWAY/FLUSH THEM", "with p_cd")
end sub

sub tStoryGatedPacs(t as object)
    ' A study visited before: P.A.C.S. until Stefan learns of the program
    ' (p_pr), then the Netflix logo.
    tEq(t, tStoryOffered("PACStudyChoice", { p_3ab: false }).Join("/"), "THROW TEA OVER COMPUTER/DESTROY COMPUTER", "first visit")
    tEq(t, tStoryOffered("PACStudyChoice", { p_3ab: true, p_pr: false }).Join("/"), "P.A.C.S./'WHITE BEAR' GLYPH", "seen, no program")
    tEq(t, tStoryOffered("PACStudyChoice", { p_3ab: true, p_pr: true }).Join("/"), "THE NETFLIX 'N' LOGO/'WHITE BEAR' GLYPH", "seen, with the program")
end sub

sub tStoryResolveFirst(t as object)
    ' SS51's "FOLLOW COLIN" goes to the recap the buried body calls for
    ' (R4cd while p_bup holds), and only then clears p_bup.
    map = tStoryMap()
    st = storyNew(map)
    storyApply(st.vars, { p_bup: true, p_cd: true })
    storyEnter(map, st, "SS51")
    list = storyMoments(map, "SS51")
    for each mo in list
        storyTick(map, st, mo.s)
    end for
    mo = storyOpenChoice(map, st)
    tTrue(t, mo <> invalid, "the ending's screen is open")
    tEq(t, storyPick(map, st, storyLabelIndex(mo, "FOLLOW COLIN")), "now", "an ending's pick jumps at once")
    tEq(t, storyNext(map, st), "R4cd", "the recap with the buried body")
    tFalse(t, st.vars.p_bup, "then p_bup is cleared")
end sub

sub tStoryFakeChoice(t as object)
    ' 2B asks a question that is no choice ("NO") two minutes before the real
    ' one; picking it changes nothing.
    map = tStoryMap()
    st = storyNew(map)
    storyEnter(map, st, "2B")
    list = storyMoments(map, "2B")
    fake = invalid
    real = invalid
    for i = 0 to list.Count() - 1
        if list[i].k = "c" and fake = invalid then
            fake = list[i]
        else if list[i].k = "c" then
            real = list[i]
        end if
    end for
    storyTick(map, st, fake.s)
    tEq(t, storyOpenChoice(map, st).ch[0].l, "NO", "the 'NO' opens")
    tEq(t, storyPick(map, st, 0), "later", "it can be picked")
    events = storyTick(map, st, fake.e)
    tEq(t, events.Count(), 1, "it closes when it ends")
    tEq(t, st.choice, -1, "nothing open")
    tEq(t, st.pick, -1, "nothing picked")
    storyTick(map, st, real.s)
    tEq(t, storyOpenChoice(map, st).ch[1].l, "THE BERMUDA TRIANGLE", "the real question opens")
    tEq(t, st.pick, real.d, "with its default")
    tFalse(t, st.picked, "not picked yet")
    storyPick(map, st, 1)
    tEq(t, storyNext(map, st), "1S", "the pick decides")
end sub

sub tStoryPickTiming(t as object)
    map = tStoryMap()
    st = storyNew(map)
    tEq(t, storyPick(map, st, 0), "", "nothing to pick before a choice point")
    mo = tStoryChoiceIn("1A")
    storyTick(map, st, mo.s)
    tEq(t, storyPick(map, st, 5), "", "no such choice")
    tEq(t, storyPick(map, st, 1), "later", "Frosties waits for the end of 1A")
    tEq(t, storyNext(map, st), "1D", "then 1D")
    st = storyNew(map)
    storyEnter(map, st, "S44A")
    storyTick(map, st, tStoryChoiceIn("S44A").s)
    tEq(t, storyPick(map, st, 1), "now", "exit to credits jumps at once")
    tEq(t, storyNext(map, st), "0cr1", "to the credits")
    adv = storyAdvance(map, st)
    tTrue(t, adv.jump, "the credits sit elsewhere on the master")
    tEq(t, adv.to, map.segs["0cr1"].s, "at their start")
    tEq(t, map.segs["0cr1"].cr, 1, "they are credits")
    ' A segment the master holds right after its predecessor needs no seek.
    st = storyNew(map)
    adv = storyAdvance(map, st)
    tEq(t, adv.seg, "1E", "1A's default")
    tFalse(t, adv.jump, "1E follows 1A on the master")
    tEq(t, storyCodeChoice({ code: "20541", ok: 0, fail: 1 }, "20541"), 0, "the right code")
    tEq(t, storyCodeChoice({ code: "20541", ok: 0, fail: 1 }, "12345"), 1, "a wrong code")
end sub

sub tStoryConditions(t as object)
    map = tStoryMap()
    vars = { a: true, b: false, s: "k" }
    tTrue(t, storyEval(map, vars, ["persistentState", "a"]), "a variable")
    tFalse(t, storyEval(map, vars, ["persistentState", "nope"]), "an unknown variable is false")
    tTrue(t, storyEval(map, vars, ["not", ["persistentState", "b"]]), "not")
    tFalse(t, storyEval(map, vars, ["and", ["persistentState", "a"], ["persistentState", "b"]]), "and")
    tTrue(t, storyEval(map, vars, ["or", ["persistentState", "b"], ["persistentState", "a"]]), "or")
    tTrue(t, storyEval(map, vars, ["eql", ["persistentState", "s"], "k"]), "eql on a letter")
    tFalse(t, storyEval(map, vars, ["eql", ["persistentState", "s"], "n"]), "eql on another letter")
    tTrue(t, storyEval(map, vars, ["eql", ["persistentState", "b"], false]), "eql on false")
    tFalse(t, storyEval(map, vars, ["eql", ["persistentState", "s"], true]), "a letter is not true")
    tTrue(t, storyEval(map, vars, ["persistentState", "s"]), "a letter is truthy")
    tTrue(t, storyEval(map, vars, ["whatever", 1]), "a form the reference does not know passes")
    tTrue(t, storyCheck(map, vars, "no such precondition"), "an unnamed precondition holds")
end sub

sub tStoryCountdown(t as object)
    mo = tStoryChoiceIn("1A")
    tFalse(t, storyCountdown(mo, mo.show - 1).visible, "hidden before the choices show")
    c = storyCountdown(mo, mo.show)
    tTrue(t, c.visible, "shown at uiDisplay")
    tEq(t, c.left, 1, "the full bar")
    c = storyCountdown(mo, (mo.show + mo.hide) \ 2)
    tEq(t, c.left, 0.5, "half way")
    tEq(t, c.secs, 5, "five seconds left of ten")
    tFalse(t, storyCountdown(mo, mo.hide).visible, "gone at uiHide")
    tTrue(t, mo.hide - mo.show >= 7000, "at least seven seconds to read")
    ' Every choice point shows for six and a half seconds or more (the
    ' shortest are the 'NO's that are no choice).
    shortest = 999999
    for each segId in tStoryMap().moments
        for each x in tStoryMap().moments[segId]
            if x.k = "c" and x.hide - x.show < shortest then shortest = x.hide - x.show
        end for
    end for
    tTrue(t, shortest >= 6500, "the shortest choice point shows for " + shortest.toStr() + " ms")
end sub

sub tStorySeekRange(t as object)
    map = tStoryMap()
    st = storyNew(map)
    storyEnter(map, st, "1H")
    seg = map.segs["1H"]
    mo = tStoryChoiceIn("1H")
    storyTick(map, st, seg.s + 10000)
    r = storySeekRange(map, st)
    tEq(t, r.lo, seg.s, "back to the segment's start")
    tEq(t, r.hi, mo.s, "on to the choice point, not past it")
    storyTick(map, st, mo.s + 100)
    r = storySeekRange(map, st)
    tEq(t, r.hi, mo.s + 100, "an unanswered choice point: no further on")
    storyPick(map, st, 0)
    r = storySeekRange(map, st)
    tEq(t, r.hi, seg.e - 1000, "answered: up to the last second")
    st.picked = false
    storyTick(map, st, mo.hide)
    r = storySeekRange(map, st)
    tEq(t, r.hi, seg.e - 1000, "its countdown over: the same")
end sub

sub tStorySeekBack(t as object)
    map = tStoryMap()
    st = storyNew(map)
    mo = tStoryChoiceIn("1A")
    storyTick(map, st, mo.s + 2000)
    storyPick(map, st, 1)
    ' Back inside the choice point: still open, the pick stays.
    tEq(t, storySeek(map, st, mo.s + 1000).Count(), 0, "inside it nothing closes")
    tEq(t, st.pick, 1, "the pick stays")
    ' Back before it: it closes and opens again with its default.
    events = storySeek(map, st, mo.s - 5000)
    tEq(t, events.Count(), 1, "before it, it closes")
    tEq(t, st.choice, -1, "closed")
    events = storyTick(map, st, mo.s)
    tEq(t, events.Count(), 1, "and opens again when playback gets there")
    tEq(t, st.pick, mo.d, "with its default")
end sub

sub tStorySaveRoundTrip(t as object)
    map = tStoryMap()
    st = storyNew(map)
    storyEnter(map, st, "3AF1")
    storyApply(st.vars, { p_ps: "f", p_vs: "k", p_cd: true, p_sp: false })
    st.played = 4321
    text = storyEncode(map, st, "ab12cd34", 5000123)
    tTrue(t, Len(text) < 100, "small: " + Len(text).toStr() + " characters")
    got = storyDecode(map, text, "ab12cd34")
    tTrue(t, got <> invalid, "decodes")
    tEq(t, got.story.seg, "3AF1", "the segment")
    tEq(t, got.posMs, 5000123, "the position")
    tEq(t, got.story.played, 4321, "the time played")
    same = true
    for each pair in map.vars
        if not storySame(got.story.vars[pair[0]], st.vars[pair[0]]) then same = false
    end for
    tTrue(t, same, "every variable")
    tEq(t, got.story.vars.p_ps, "f", "a letter")
    tTrue(t, got.story.vars.p_cd, "a boolean")
    tTrue(t, storyDecode(map, text, "otherid1") = invalid, "another film's story is not this one's")
    tTrue(t, storyDecode(map, "", "ab12cd34") = invalid, "nothing saved")
    tTrue(t, storyDecode(map, "1|ab12cd34|nosuchseg|0|0|" + String(map.vars.Count(), "0"), "ab12cd34") = invalid, "an unknown segment")
    tTrue(t, storyDecode(map, "1|ab12cd34|1A|0|0|0101", "ab12cd34") = invalid, "a map with other variables")
    tTrue(t, storyDecode(map, "garbage", "ab12cd34") = invalid, "garbage")
end sub

sub tStoryResume(t as object)
    map = tStoryMap()
    st = storyNew(map)
    storyEnter(map, st, "1H")
    seg = map.segs["1H"]
    mo = tStoryChoiceIn("1H")
    tEq(t, storyResumeMs(map, st, seg.s + 60000), seg.s + 60000, "where it was left")
    tEq(t, storyResumeMs(map, st, mo.show + 3000), mo.s, "left during the choices: from the choice point's start")
    tEq(t, storyResumeMs(map, st, mo.e - 10), mo.s, "left in its last moment: the same")
    tEq(t, storyResumeMs(map, st, 3), seg.s, "a position outside the segment: its start")
    events = storyTick(map, st, mo.s)
    tEq(t, events.Count(), 1, "the choice point opens again")
    tEq(t, events[0].kind, "choice", "as a choice")
end sub

sub tStoryProgress(t as object)
    map = tStoryMap()
    tEq(t, map.runtime, 5400, "90 minutes")
    st = storyNew(map)
    st.played = 2700
    tEq(t, storyProgressSecs(map, st), 2700, "45 minutes in")
    st.played = 18000
    tEq(t, storyProgressSecs(map, st), 5340, "a long story stays short of the end")
    tEq(t, libProgressPct({ x: { p: storyProgressSecs(map, st), d: map.runtime, w: 0, t: 1 } }, "x"), 98, "the bar never reads watched")
    st.played = -5
    tEq(t, storyProgressSecs(map, st), 0, "never below nothing")
end sub

sub tStoryTiming(t as object)
    map = tStoryMap()
    onFrames = true
    for each id in map.segs
        if map.segs[id].s mod 40 <> 0 or map.segs[id].e mod 40 <> 0 then onFrames = false
    end for
    tTrue(t, onFrames, "every segment starts and ends on a 25 fps frame")
    ' The jump: half a frame into the segment, never at or before its start.
    st = storyNew(map)
    storyEnter(map, st, "S44A")
    storyTick(map, st, tStoryChoiceIn("S44A").s)
    storyPick(map, st, 1)
    adv = storyAdvance(map, st)
    target = Int(storySeekSecs(adv) * 1000 + 0.5)
    tTrue(t, target > adv.to and target < adv.to + 40, "inside the segment's first frame: " + target.toStr())
    tTrue(t, storyMapPathFor("Black Mirror Bandersnatch") <> "", "the film has a map")
    tEq(t, storyMapPathFor("Black Mirror Black Museum"), "", "another title has none")
    ' The move is due in the last frames, not before and not after.
    st = storyNew(map)
    e = map.segs["1A"].e
    tFalse(t, storyBoundaryDue(map, st, e - 500), "half a second before: not yet")
    tTrue(t, storyBoundaryDue(map, st, e - STORY_LEAD_MS()), "the lead before the end")
    tTrue(t, storyBoundaryDue(map, st, e + 300), "past the end: at once")
    tTrue(t, STORY_LEAD_MS() <= 4 * 40, "no more than four frames cut")
    tEq(t, storyTimerSecs(map, st, e - 2000), -1, "two seconds out: a later report arms the timer")
    tEq(t, storyTimerSecs(map, st, e - 1000), 0.88, "a second out: a timer for the rest")
    tEq(t, storyTimerSecs(map, st, e - 100), -1, "already due")
end sub

sub tStoryStore(t as object)
    store = tFakeStore()
    tTrue(t, storyLoadSaved(store, "a") = invalid, "nothing saved")
    storySave(store, "a", "1|x|1A|0|0|")
    storySave(store, "b", "1|x|1E|0|0|")
    tEq(t, storyLoadSaved(store, "a"), "1|x|1A|0|0|", "profile a's")
    tEq(t, storyLoadSaved(store, "b"), "1|x|1E|0|0|", "profile b's own")
    storyForget(store, "a")
    tTrue(t, storyLoadSaved(store, "a") = invalid, "forgotten")
    tEq(t, storyLoadSaved(store, "b"), "1|x|1E|0|0|", "the other stays")
end sub
