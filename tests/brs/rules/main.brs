sub main()
    suites = [
        ["text", suite_text()],
        ["watch", suite_watch()],
        ["player", suite_player()],
        ["policy", suite_policy()],
        ["rows", suite_rows()],
        ["library", suite_library()],
        ["search", suite_search()],
        ["tmdb", suite_tmdb()],
        ["profiles", suite_profiles()],
        ["story", suite_story()],
        ["settings", suite_settings()],
        ["remote", suite_remote()]
    ]
    t = tNew()
    total = 0
    for each s in suites
        for each tc in s[1]
            t.current = s[0] + "/" + tc[0]
            fn = tc[1]
            fn(t)
            total = total + 1
        end for
    end for
    for each f in t.failures
        print "FAIL "; f
    end for
    if t.failures.Count() = 0 then
        print "ALL PASSED: "; total; " tests, "; t.checks; " checks"
    else
        print "FAILED: "; t.failures.Count(); " of "; t.checks; " checks"
    end if
end sub
