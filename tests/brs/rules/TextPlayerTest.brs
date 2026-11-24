function suite_text() as object
    return [
        ["normalized text folds accents and punctuation", tTextNormalize],
        ["franchise keys", tTextFranchise],
        ["browse order: franchise, then year (unknown last), then title", tTextBrowseOrder],
        ["holiday score", tTextHoliday],
        ["stable hash and unit interval", tTextHash],
        ["runtime label", tTextRuntime]
    ]
end function

sub tTextNormalize(t as object)
    tEq(t, normText("Amélie: A Story!"), "amelie a story", "accents and punctuation")
    tEq(t, normText("  The  Matrix  "), "the matrix", "spaces")
    tEq(t, normText("Spider-Man: No Way Home"), "spider man no way home", "hyphen")
end sub

sub tTextFranchise(t as object)
    tEq(t, franchiseKey("Star Wars: A New Hope"), "star wars", "compact rule")
    tEq(t, franchiseKey("The Dark Knight Rises"), "batman", "dark knight is batman")
    tEq(t, franchiseKey("Spider-Man: Into the Spider-Verse"), "spider man", "spider-verse")
    tEq(t, franchiseKey("Gladiator"), "gladiator", "a leading word of five letters")
    tEq(t, franchiseKey("The Big Lebowski"), "big lebowski", "two meaningful words")
    tEq(t, franchiseKey("Up"), "", "no family")
end sub

sub tTextBrowseOrder(t as object)
    items = [
        { id: "c", bk: browseKey("Star Wars: Return of the Jedi", 1983, franchiseKey("Star Wars: Return of the Jedi")) },
        { id: "d", bk: browseKey("Alien", 0, franchiseKey("Alien")) },
        { id: "a", bk: browseKey("Star Wars", 1977, franchiseKey("Star Wars")) },
        { id: "e", bk: browseKey("Alien", 1979, franchiseKey("Alien")) },
        { id: "b", bk: browseKey("Star Wars: The Empire Strikes Back", 1980, franchiseKey("Star Wars: The Empire Strikes Back")) },
        { id: "f", bk: browseKey("Star", 1990, franchiseKey("Star")) }
    ]
    sorted = txSorted(items, "bk")
    ids = []
    for each it in sorted
        ids.Push(it.id)
    end for
    tEq(t, ids.Join(""), "edfabc", "alien by year with the unknown year last; 'star' before 'star wars'; star wars by year")
end sub

sub tTextHoliday(t as object)
    tEq(t, holidayScore("A Christmas Story", "", []), 100, "title word")
    tEq(t, holidayScore("Gremlins", "Set on christmas eve.", []), 100, "overview word")
    tEq(t, holidayScore("Elf", "", []), 86, "named holiday film")
    tEq(t, holidayScore("Heat", "", ["Crime"]), 0, "none")
    tEq(t, holidayScore("Plain", "", ["Holiday"]), 100, "genre word")
    tEq(t, normList(["Zoë Saldaña", "  Ben  Affleck!", "", "J.K. Simmons"]).Join("|"), "zoe saldana|ben affleck||j k simmons", "a list normalized in one pass")
    tEq(t, normList([]).Count(), 0, "an empty list")
end sub

sub tTextHash(t as object)
    tEq(t, stableHash("a"), stableHash("a"), "stable")
    tTrue(t, stableHash("a") <> stableHash("b"), "differs")
    u = stableUnit("m1|home")
    tTrue(t, u > 0 and u < 1, "inside (0, 1)")
    tEq(t, stableHash(""), 2166136261&, "FNV offset basis for empty text")
    tEq(t, stableHash("a"), 3826002220&, "FNV-1a of 'a'")
end sub

sub tTextRuntime(t as object)
    tEq(t, runtimeLabel(6720), "1h 52m", "hours")
    tEq(t, runtimeLabel(2879), "47m", "minutes cut down")
    tEq(t, runtimeLabel(0), "", "unknown")
end sub

function suite_player() as object
    return [
        ["next-episode lead times", tPlayerLead],
        ["the card shows inside the lead window and goes on a seek back", tPlayerCardWindow],
        ["hide keeps the card away for the episode", tPlayerCardHide],
        ["Still watching after 3 auto-plays and 90 idle minutes", tPlayerStill],
        ["a tap steps 10 back and 30 forward", tPlayerTap],
        ["a hold over half a second scrubs", tPlayerHold],
        ["rewind and fast-forward latch a scrub", tPlayerLatch],
        ["track names lose Roku's #uniq: prefix and index", tPlayerTrackLabel]
    ]
end function

sub tPlayerLead(t as object)
    tEq(t, nextLeadSeconds(599), 0, "under ten minutes: no card")
    tEq(t, nextLeadSeconds(600), 30, "ten minutes: 30 s")
    tEq(t, nextLeadSeconds(2399), 30, "just under 40 minutes")
    tEq(t, nextLeadSeconds(2400), 35, "40 minutes: 35 s")
    tEq(t, nextLeadSeconds(2999), 35, "just under 50 minutes")
    tEq(t, nextLeadSeconds(3000), 40, "50 minutes: 40 s")
    tEq(t, nextLeadSeconds(0), 0, "unknown length")
end sub

sub tPlayerCardWindow(t as object)
    c = nextCardNew()
    c.allowed = true
    nextCardUpdate(c, 1769, 1800)
    tFalse(t, c.shown, "31 s left: not yet")
    nextCardUpdate(c, 1770, 1800)
    tTrue(t, c.shown, "30 s left: shown")
    tEq(t, c.secondsLeft, 30, "next episode in 30")
    nextCardUpdate(c, 1785.5, 1800)
    tEq(t, c.secondsLeft, 15, "rounds the wait up")
    nextCardUpdate(c, 1700, 1800)
    tFalse(t, c.shown, "a seek back before the lead takes it away")
    d = nextCardNew()
    nextCardUpdate(d, 1790, 1800)
    tFalse(t, d.shown, "not allowed (no next episode): never")
    e = nextCardNew()
    e.allowed = true
    nextCardUpdate(e, 3200, 3240)
    tTrue(t, e.shown, "54 minutes, 40 s left")
    nextCardUpdate(e, 3199, 3240)
    tFalse(t, e.shown, "54 minutes, 41 s left")
end sub

sub tPlayerCardHide(t as object)
    c = nextCardNew()
    c.allowed = true
    nextCardUpdate(c, 1790, 1800)
    nextCardHide(c)
    tFalse(t, c.shown, "hidden")
    nextCardUpdate(c, 1700, 1800)
    nextCardUpdate(c, 1795, 1800)
    tFalse(t, c.shown, "still hidden after seeking back and forth")
end sub

sub tPlayerStill(t as object)
    s = stillNew(0)
    stillNoteAutoPlayed(s)
    stillNoteAutoPlayed(s)
    tFalse(t, stillDue(s, 10000000), "two auto-plays are not enough")
    stillNoteAutoPlayed(s)
    tFalse(t, stillDue(s, 5399999), "a millisecond short of 90 minutes")
    tTrue(t, stillDue(s, 5400000), "three auto-plays and 90 minutes")
    stillNoteInput(s, 5400000)
    tFalse(t, stillDue(s, 5400001), "a key press starts both counts over")
    stillNoteAutoPlayed(s)
    stillNoteAutoPlayed(s)
    stillNoteAutoPlayed(s)
    tFalse(t, stillDue(s, 10799999), "idle counts from the last press")
    tTrue(t, stillDue(s, 10800000), "due again")
end sub

sub tPlayerTap(t as object)
    s = scrubNew()
    s.position = 100
    scrubPress(s, -1, 0)
    tEq(t, scrubPoll(s, 499), invalid, "499 ms is still a tap")
    a = scrubRelease(s, -1, 499)
    tEq(t, a.kind, "skip", "tap")
    tEq(t, a.by, -10, "back 10")
    scrubPress(s, 1, 1000)
    a = scrubRelease(s, 1, 1100)
    tEq(t, a.by, 30, "forward 30")
    scrubPress(s, 1, 2000)
    scrubPress(s, -1, 2010)
    tEq(t, scrubRelease(s, -1, 2020), invalid, "a second key while one is held is ignored")
end sub

sub tPlayerHold(t as object)
    s = scrubNew()
    s.position = 100
    s.duration = 1000
    scrubPress(s, 1, 0)
    a = scrubPoll(s, 500)
    tEq(t, a.kind, "begin", "500 ms begins the scrub")
    tEq(t, a.target, 101, "first tick at once")
    a = scrubPoll(s, 1400)
    tEq(t, a.target, 110, "ten ticks of 1 s")
    a = scrubPoll(s, 1500)
    tEq(t, a.target, 112, "then 2 s ticks")
    a = scrubRelease(s, 1, 1550)
    tEq(t, a.kind, "seek", "release seeks")
    tEq(t, a.to, 112, "to the landing")
    tTrue(t, a.resume, "a playing film carries on")
    s.position = 5
    scrubPress(s, -1, 0)
    scrubPoll(s, 3000)
    a = scrubRelease(s, -1, 3000)
    tEq(t, a.to, 0, "never before the start")
end sub

sub tPlayerLatch(t as object)
    s = scrubNew()
    s.position = 600
    s.duration = 3600
    a = scrubLatch(s, 1, 0)
    tEq(t, a.kind, "begin", "fast-forward begins")
    a = scrubPoll(s, 1000)
    tEq(t, a.target, 620, "speed 1: 2 s per tick")
    scrubLatch(s, 1, 1000)
    a = scrubPoll(s, 2000)
    tEq(t, a.target, 670, "speed 2: 5 s per tick")
    a = scrubCommit(s)
    tEq(t, a.to, 670, "OK lands it")
    tEq(t, scrubCommit(s), invalid, "nothing to land after")
end sub

sub tPlayerTrackLabel(t as object)
    tEq(t, trackLabel("#uniq:AC3 5.1(1)"), "AC3 5.1", "prefix and index")
    tEq(t, trackLabel("#uniq:Commentary(2)"), "Commentary", "a titled track")
    tEq(t, trackLabel("English"), "English", "a plain name")
    tEq(t, trackLabel("Dolby (Stereo)"), "Dolby (Stereo)", "brackets that are not an index")
    tEq(t, trackLabel(invalid), "", "no name")
end sub
