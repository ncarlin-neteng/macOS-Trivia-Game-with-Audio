import AppKit

/// Developer checks, used by test.sh. They run silently and never touch the player's settings or decks.
enum SelfTest {
    static func parser() -> Never {
        var failures = 0
        func check(_ name: String, _ text: String, _ expected: [(String, String)], skipped: Int = 0) {
            let r = DeckParser.parse(text)
            let ok = r.cards == expected.map { Card(front: $0.0, back: $0.1) } && r.skipped == skipped
            if !ok { failures += 1 }
            print(ok ? "PASS" : "FAIL", name, ok ? "" : "\(r)")
        }
        check("semicolons", "Q1?;A1\nQ2?;A2", [("Q1?", "A1"), ("Q2?", "A2")])
        check("tabs, semicolon inside question", "Red; or blue?\tRed\nQ2\tA2\n", [("Red; or blue?", "Red"), ("Q2", "A2")])
        check("Windows line endings, BOM, blank lines", "\u{FEFF}Q1;A1\r\n\r\nQ2;A2\r\n", [("Q1", "A1"), ("Q2", "A2")])
        check("Anki header and metadata columns", "#separator:tab\n#html:true\n#guid column:1\n#tags column:4\nabc\tQ\tA\ttag", [("Q", "A")])
        check("quoted fields", "\"Say \"\"hi\"\"; now\";\"A\nB\"", [("Say \"hi\"; now", "A B")])
        check("question that starts with a quotation", "\"To be\" is from?;Hamlet\nQ;A", [("\"To be\" is from?", "Hamlet"), ("Q", "A")])
        check("HTML", "<b>Q</b><br>two &amp; three;A&nbsp;1[sound:x.mp3]", [("Q two & three", "A 1")])
        check("ampersand without an entity", "Who founded AT&T;Bell", [("Who founded AT&T", "Bell")])
        check("math signs kept", "Is 3 < 5 and 7 > 2?;Yes", [("Is 3 < 5 and 7 > 2?", "Yes")])
        check("bad lines counted", "no delimiter\nQ;A\nQ only;", [("Q", "A")], skipped: 2)
        check("empty file", "", [])
        exit(failures == 0 ? 0 : 1)
    }

    private static var output: URL? { ProcessInfo.processInfo.environment["TRIVIA_TEST_DIR"].map { URL(fileURLWithPath: $0) } }

    static func makeGame() -> Game? {
        guard let output else { return nil }
        let suite = "local.trivianight.test"
        let defaults = UserDefaults(suiteName: suite)!
        defaults.removePersistentDomain(forName: suite)
        let game = Game(defaults: defaults, decksFolder: output.appendingPathComponent("Decks"), muted: true)
        game.seconds = 12
        return game
    }

    /// Plays card 1 in full, pauses then reveals card 2, skips card 3, and checks card 4 is asked.
    static func runGameIfRequested(_ game: Game) {
        guard let output else { return }
        // Stray clicks and key presses must not steer the scripted game.
        NSApp.setActivationPolicy(.accessory)
        NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .leftMouseUp, .keyDown]) { _ in nil }
        let begin = ProcessInfo.processInfo.systemUptime
        func log(_ s: String) {
            print(String(format: "%6.2f  %@", ProcessInfo.processInfo.systemUptime - begin, s))
            fflush(stdout)
        }
        func after(_ s: Double, _ f: @escaping () -> Void) { DispatchQueue.main.asyncAfter(deadline: .now() + s, execute: f) }
        func snapshot(_ name: String) {
            guard let view = NSApp.windows.first(where: { $0.isVisible })?.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return log("no window to capture") }
            view.cacheDisplay(in: view.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: output.appendingPathComponent(name + ".png"))
        }
        game.onBeep = { n in
            log("beep \(n)")
            if n == 8, game.index == 0 { snapshot("countdown") }
        }
        game.onPhaseChange = { phase in
            log("card \(game.index + 1) \(phase.rawValue)")
            switch (game.index, phase) {
            case (0, .gap): after(0.5) { snapshot("answer") }
            case (1, .countdown):
                after(0.5) {
                    game.togglePause()
                    let held = game.remaining
                    after(1.5) {
                        log(game.remaining == held ? "pause held the timer" : "FAIL pause did not hold")
                        game.showAnswer()
                    }
                }
            case (2, .question): after(0.5) { log("skip"); game.skip() }
            case (3, .question): after(0.5) { game.endGame(); log("done"); exit(0) }
            default: break
            }
        }
        after(1.5) { snapshot("setup"); game.start() }
        after(90) { log("FAIL timed out"); exit(1) }
    }
}
