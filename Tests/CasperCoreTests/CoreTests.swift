import CoreGraphics
import Testing
@testable import CasperCore

@Suite struct FnTests {
    @Test func holdStartsAndReleaseStops() {
        var m = FnMachine()
        #expect(m.fnDown(0) == .start); #expect(m.fnUp(1.2) == .stop); #expect(m.state == .idle)
    }
    @Test func doubleTapLocksThenTapStops() {
        var m = FnMachine()
        #expect(m.fnDown(0) == .start); #expect(m.fnUp(0.1) == .none)
        #expect(m.fnDown(0.25) == .lock); #expect(m.fnUp(0.3) == .none)
        #expect(m.tick(5) == .none); #expect(m.isActive)
        #expect(m.fnDown(9) == .stop); #expect(m.fnUp(9.1) == .none); #expect(m.state == .idle)
    }
    @Test func loneTapCancels() {
        var m = FnMachine()
        _ = m.fnDown(0); _ = m.fnUp(0.1)
        #expect(m.tick(0.5) == .cancel); #expect(m.state == .idle)
    }
    @Test func fnShortcutCancels() {
        var m = FnMachine()
        _ = m.fnDown(0); #expect(m.otherKey() == .cancel); #expect(m.fnUp(0.5) == .none)
    }
    @Test func typingWhileHandsFreeDoesNotCancel() {
        var m = FnMachine(); m.forceLock()
        #expect(m.otherKey() == .none); #expect(m.isActive)
    }
}

@Suite struct TextTests {
    @Test(arguments: [
        ("move the call to Tuesday no wait Wednesday afternoon", "move the call to Wednesday afternoon"),
        ("refactor the auth middleware no wait the session middleware and add tests", "refactor the session middleware and add tests"),
        ("factor the off middleware? No, wait. The session middleware, and add tests.", "factor the session middleware, and add tests."),
        ("Sort by name. No, wait, by age.", "Sort by age."),
        ("there is no wait time today", "there is no wait time today"),
        ("no wait that is wrong", "no wait that is wrong"),
    ])
    func corrections(_ a: String, _ b: String) { #expect(TextRules.applyCorrections(a) == b) }

    @Test func scratchThat() {
        #expect(TextRules.applyScratchThat("Fix the login bug. Then deploy it, scratch that. Run the tests.") == "Fix the login bug. Run the tests.")
        #expect(TextRules.applyScratchThat("Check the job. Look at the logs. Scratch that just run it.") == "Check the job. Just run it.")
        #expect(TextRules.applyScratchThat("hello there scratch that") == "")
    }
    @Test func fillers() {
        #expect(TextRules.stripFillers("Um, so can you, uh, fix the album") == "so can you fix the album")
    }
    @Test func fillersKeepRealUses() {
        #expect(TextRules.stripFillers("Fix it, you know, and basically add, like, two tests") == "Fix it and add two tests")
        #expect(TextRules.stripFillers("I like how you know the code") == "I like how you know the code")
    }
    @Test func pressEnterSendsOnlyAsAClosingPhrase() {
        #expect(TextRules.splitSend("Run the tests. Press enter.") == ("Run the tests.", true))
        #expect(TextRules.splitSend("Run the tests, hit return") == ("Run the tests", true))
        #expect(TextRules.splitSend("Press enter.") == ("", true))
        #expect(TextRules.splitSend("The form should submit when users press enter.").send == false)
        #expect(TextRules.splitSend("Press enter. Then type a name.").send == false)
    }
    @Test func slashCommands() {
        #expect(TextRules.splitCommand("Slash compact, keep the test plan.")! == ("/compact", "keep the test plan."))
        #expect(TextRules.splitCommand("Slash code review")! == ("/code-review", ""))
        #expect(TextRules.splitCommand("slash commands are broken") == nil)
        #expect(TextRules.splitCommand("slash modeling") == nil)
    }
    @Test func dictionary() {
        let d = TextRules.parseDictionary("cloud code = Claude Code\n# note = x\nbad line\ncube control = kubectl")
        #expect(d.count == 2)
        #expect(TextRules.applyDictionary("ask Cloud Code to run cube control, not cloud codes", d) == "ask Claude Code to run kubectl, not cloud codes")
    }
    @Test func terminalPromptsStayOnOneLine() {
        #expect(TextRules.finish("one\n\ntwo\u{1b}[A", format: .prompt, isTerminal: true) == "one two[A")
        #expect(TextRules.finish("run `ls`", format: .prompt, isTerminal: true) == "run ls")
        #expect(TextRules.finish("one\ntwo", format: .prompt, isTerminal: false) == "one\ntwo")
    }
    @Test func cleanTextSkipsTheModel() {
        #expect(TextRules.isClean("Write me a Python script that deletes old logs and run it every night."))
        #expect(!TextRules.isClean("So like fix the the login page"))
        #expect(!TextRules.isClean("Fix the the login page"))
    }
    @Test func earlyPolishOnlyKeepsUntouchedText() {
        #expect(TextRules.wholeSentences("Fix the bug. Then add") == "Fix the bug.")
        #expect(TextRules.wholeSentences("Then add") == "")
        #expect(TextRules.remainder(of: "Fix the bug. Then add tests.", after: "Fix the bug.") == "Then add tests.")
        #expect(TextRules.remainder(of: "Fix the page.", after: "Fix the bug.") == nil)
    }
    @Test func fallback() { #expect(TextRules.fallback("run the tests", format: .prompt) == "Run the tests.") }
}

@Suite struct GuardTests {
    let ask = "write me a python script that deletes old logs and run it every night"
    @Test func acceptsTidied() {
        #expect(PolishGuard.accepts("Write me a Python script that deletes old logs, and run it every night.", for: ask, tone: .natural, format: .prompt))
    }
    @Test func rejectsAnswers() {
        #expect(!PolishGuard.accepts("import os\nfor f in os.listdir('/var/log'):\n    os.remove(f)", for: ask, tone: .natural, format: .prompt))
        #expect(!PolishGuard.accepts("Sure! I can help with that.", for: ask, tone: .friendly, format: .chat))
        #expect(!PolishGuard.accepts("```write me a python script```", for: ask, tone: .natural, format: .prompt))
    }
    @Test func acceptsEmailWrapping() {
        #expect(PolishGuard.accepts("Hi Priya,\n\nCan you send me the latest numbers?\n\nThanks,\nJosh", for: "hey Priya can you send me the latest numbers thanks", tone: .natural, format: .email))
    }
    @Test func rejectsAnsweredQuestion() {
        let q = "What is the capital of France and why does the build fail?"
        #expect(!PolishGuard.accepts("The capital of France is Paris, and the build fails.", for: q, tone: .natural, format: .prompt))
        #expect(!PolishGuard.accepts("What is Paris, the capital of France, and why does the build fail?", for: q, tone: .natural, format: .prompt))
        #expect(PolishGuard.accepts("What is the capital of France, and why does the build fail?", for: q, tone: .natural, format: .prompt))
    }
    @Test func allowsJoinedAndFixedWords() {
        #expect(PolishGuard.accepts("Run kubectl get pods in the lab namespace.", for: "run kubectl get pod in the lab name space", tone: .natural, format: .prompt))
    }
    @Test func rejectsInventedIdentifiers() {
        #expect(!PolishGuard.accepts("Explain what the HOT_CLASS does.", for: "explain what the hotkey class does", tone: .natural, format: .prompt))
    }
    @Test func rejectsGutted() {
        #expect(!PolishGuard.accepts("Delete logs", for: ask, tone: .natural, format: .prompt))
    }
}

@Suite struct OtherTests {
    @Test func profiles() {
        #expect(AppProfile.detect(bundleID: "com.mitchellh.ghostty", name: "Ghostty") == .init(name: "Ghostty", isTerminal: true, format: .prompt))
        #expect(AppProfile.detect(bundleID: "com.apple.mail", name: "Mail").format == .email)
        #expect(AppProfile.detect(bundleID: nil, name: nil).format == .paragraph)
    }
    @Test func diff() {
        #expect(WordDiff.diff("um fix it", "Fix it now") == [.init(.removed, "um"), .init(.same, "Fix"), .init(.same, "it"), .init(.added, "now")])
    }
}

@Suite struct AgentTests {
    let v = Vocabulary(files: ["session_middleware.ts", "PolishGuard.swift", "package.json"], types: ["PolishGuard", "AppDelegate", "Model", "URLSession"], members: ["addUser", "retry_count"])

    @Test(arguments: [
        ("Refactor polish guard, then test it.", "Refactor PolishGuard, then test it."),
        ("Open session middleware dot ts.", "Open session_middleware.ts."),
        ("Open session middleware.ts and package dot json", "Open session_middleware.ts and package.json"),
        ("Call the add user function", "Call the addUser function"),
        ("Please add user validation", "Please add user validation"),
        ("The model is wrong", "The model is wrong"),
        ("Fix the app, delegate the rest", "Fix the app, delegate the rest"),
        ("Use URL session", "Use URLSession"),
        ("Read the retrycount variable", "Read the retry_count variable"),
    ])
    func names(_ a: String, _ b: String) { #expect(v.apply(a) == b) }

    @Test func rescuesTermsTheAccurateRecogniserMissed() {
        #expect(Vocabulary.rescue(accurate: "Check the super base table, then the data dog logs.", live: "check the Supabase table then the Datadog logs", terms: ["Supabase", "Datadog"])
            == "Check the Supabase table, then the Datadog logs.")
        #expect(Vocabulary.rescue(accurate: "Add a retry.", live: "data retry", terms: ["Supabase"]) == "Add a retry.")
    }

    @Test func parsesEdits() {
        #expect(EditCommand.parse("Actually, make that shorter.") == .restyle("make that shorter"))
        #expect(EditCommand.parse("Make it a bit more formal") == .restyle("make it a bit more formal"))
        #expect(EditCommand.parse("Delete the last sentence.") == .deleteLast(.sentence))
        #expect(EditCommand.parse("No, change Tuesday to Wednesday") == .replace("tuesday", "wednesday"))
        #expect(EditCommand.parse("Use my exact words") == .exactWords)
        #expect(EditCommand.parse("Turn that into a list") == .bullets)
    }
    @Test(arguments: ["Make it load faster", "Delete the last user in the table", "Undo the migration", "Make that button blue", "Shorten the retry delay"])
    func leavesDictationAlone(_ s: String) { #expect(EditCommand.parse(s) == nil) }

    @Test func revisionsMustBeReal() {
        let t = "I just wanted to say that the upload fix is ready and we should ship it on Tuesday."
        #expect(PolishGuard.acceptsRevision("The upload fix is ready. Ship it Tuesday.", of: t, request: "make that shorter"))
        #expect(!PolishGuard.acceptsRevision("I just wanted to say the upload fix is ready and we should ship it on Tuesday.", of: t, request: "make that shorter"))
        #expect(!PolishGuard.acceptsRevision("Great news, thanks for telling me!", of: t, request: "make it warmer"))
        #expect(!PolishGuard.acceptsRevision("The upload fix is ready, ship it at 5.", of: t, request: "make that shorter"))
        #expect(!PolishGuard.acceptsRevision(t + " Could you make that a bit warmer?", of: t, request: "make that warmer"))
        #expect(TextRules.finish("• One • Two", format: .bullets, isTerminal: false) == "• One\n• Two")
    }
    @Test func appliesEdits() {
        #expect(EditCommand.deleteLast(.sentence).apply(to: "Fix v1.2 now. Then test it.") == "Fix v1.2 now.")
        #expect(EditCommand.deleteLast(.sentence).apply(to: "Only one.") == "")
        #expect(EditCommand.replace("tuesday", "wednesday").apply(to: "Move it to Tuesday.") == "Move it to Wednesday.")
        #expect(EditCommand.replace("friday", "monday").apply(to: "Move it to Tuesday.") == nil)
    }

    @Test func returnOnlyGoesToAgents() {
        func ok(_ id: String, _ term: Bool, _ t: String?) -> Bool { Harness.accepts(bundleID: id, isTerminal: term, windowTitle: t) }
        #expect(ok("com.anthropic.claudefordesktop", false, nil))
        #expect(ok("com.mitchellh.ghostty", true, "✳ Fix login"))
        #expect(ok("com.mitchellh.ghostty", true, "\u{2802} Fix login"))
        #expect(ok("com.mitchellh.ghostty", true, "claude-personal"))
        #expect(!ok("com.mitchellh.ghostty", true, "~/Code/claude"))
        #expect(!ok("com.mitchellh.ghostty", true, "vim claude.md"))
        #expect(!ok("com.mitchellh.ghostty", true, nil))
        #expect(!ok("com.apple.mail", false, "claude"))
    }
}

@Suite struct HistoryTests {
    @Test func searches() {
        var h = History()
        h.add(Dictation(app: "Claude", text: "Refactor the session middleware", raw: ""))
        h.add(Dictation(app: "Mail", text: "Meet at the café", raw: ""))
        #expect(h.dictations(matching: "").map(\.app) == ["Mail", "Claude"])
        #expect(h.dictations(matching: "MIDDLEWARE claude").count == 1)
        #expect(h.dictations(matching: "cafe").count == 1)
        #expect(h.dictations(matching: "session mail").isEmpty)
        for i in 0..<(History.limit + 5) { h.dictations.append(Dictation(app: "x", text: "\(i)", raw: "")) }
        h.add(Dictation(app: "x", text: "new", raw: ""))
        #expect(h.dictations.count == History.limit && h.dictations[0].text == "new")
    }
    @Test func blanks() {
        let b = "Refactor [module], test [edge case], then [module]. Skip array[index] and [docs](http://x)."
        #expect(PromptText.blanks(in: b) == ["module", "edge case"])
        #expect(PromptText.fill(b, ["module": "auth"]) == "Refactor auth, test [edge case], then auth. Skip array[index] and [docs](http://x).")
    }
    @Test func tidiesTemplates() {
        #expect(PromptText.tidy("Look at [file] , then fix it", like: "Look at a.swift, then fix it.") == "Look at [file], then fix it.")
    }
    @Test func templatesStayYours() {
        let t = "Refactor the session middleware and add tests for the expired token case."
        #expect(PromptText.accepts("Refactor the [module] and add tests for the [edge case].", from: t))
        #expect(!PromptText.accepts("Sure, here is a refactored middleware for you to use in your application today.", from: t))
        #expect(!PromptText.accepts("[task]", from: t))
    }
    @Test func pillStaysClearOfTheCursor() {
        let screen = CGRect(x: 0, y: 80, width: 2056, height: 1210), panel = CGSize(width: 680, height: 560)
        let low = PillPlacement.place(caret: CGRect(x: 1000, y: 200, width: 1, height: 20), screen: screen, panel: panel)
        #expect(!low.below && low.origin.y + 24 == 230 && low.origin.x == 660.5)
        let high = PillPlacement.place(caret: CGRect(x: 5, y: 1200, width: 1, height: 20), screen: screen, panel: panel)
        #expect(high.below && high.origin.y + 560 - 24 == 1190 && high.origin.x == 0)
        #expect(PillPlacement.place(caret: CGRect(x: 2050, y: 300, width: 1, height: 20), screen: screen, panel: panel).origin.x == 1376)
    }
}
