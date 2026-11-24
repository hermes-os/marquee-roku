' The story harness's entry point (tests/test_story_player.py): one scenario,
' named by the deep link, then exit.
sub main(args as object)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.setMessagePort(port)
    scene = screen.CreateScene("StoryHarness")
    screen.show()
    scene.observeField("done", port)
    scene.scenario = args.scenario
    scene.go = true
    while true
        msg = wait(0, port)
        if type(msg) = "roSGNodeEvent" and msg.getField() = "done" then return
    end while
end sub
