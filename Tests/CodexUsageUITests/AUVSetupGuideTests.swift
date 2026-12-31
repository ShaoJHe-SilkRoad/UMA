import AppKit
import SwiftUI
import Testing
@testable import CodexUsageUI

@MainActor
@Suite("The setup guide")
struct AUVSetupGuideTests {
    typealias Facts = AUVSetupFacts

    private func facts(_ states: [ProviderProductID: Facts.Site], helper: Facts.Helper = .ready, companion: Facts.Extension = .on,
                       browser: UsageBrowser = .safari) -> Facts {
        Facts(browser: browser, helper: helper, companion: companion,
              sites: AUVSetupGuide.webAgents.compactMap { agent in states[agent].map { .init(agent: agent, state: $0) } })
    }

    @Test("The browser's page shows the one thing that is missing, and never the same dead end twice")
    func browserStates() {
        typealias State = AUVSetupBrowserState
        let new: [ProviderProductID: Facts.Site] = [.claude: .waiting, .gemini: .waiting]
        #expect(State.of(facts(new, helper: .missing, companion: .unknown)) == .preparing)
        #expect(State.of(facts(new, helper: .working), .init(preparing: State.preparingLimit)) == .stuck)
        #expect(State.of(facts(new, helper: .failed(.copyFailed))) == .helperFailed(.copyFailed))
        #expect(State.of(facts(new, helper: .notInApplications)) == .moveToApplications)
        #expect(State.of(facts(new)) == .ready)
        #expect(State.of(facts(new, companion: .off)) == .turnOn)
        // No answer from Safari: the person may say it instead.
        #expect(State.of(facts(new, companion: .unknown)) == .preparing)
        #expect(State.of(facts(new, companion: .unknown), .init(answer: State.answerLimit)) == .turnOn)
        #expect(State.of(facts(new, companion: .unknown), .init(vouched: true)) == .ready)
        #expect(State.of(facts(new, companion: .off), .init(vouched: true)) == .turnOn, "Safari knows better")
        // Not listed: a moment, then Safari again, then the helper again.
        #expect(State.of(facts(new, companion: .asleep)) == .preparing)
        #expect(State.of(facts(new, companion: .asleep), .init(answer: State.findingLimit)) == .reopen)
        #expect(State.of(facts(new, companion: .asleep), .init(answer: State.findingLimit, reopened: true)) == .reinstall)
        #expect(State.of(facts(new, companion: .asleep, browser: .chrome), .init(answer: State.findingLimit, reopened: true)) == .turnOn)
        #expect(State.of(facts([.claude: .read, .gemini: .later], companion: .asleep)) == .ready)
        #expect(State.of(facts([.claude: .read], companion: .off)) == .turnOn, "unticked since")
        #expect(State.of(facts([.claude: .read], companion: .off, browser: .chrome)) == .ready)
        var gone = facts(new, browser: .chrome)
        gone.chromeInstalled = false
        #expect(State.of(gone) == .chromeMissing)
    }

    /// A Mac on which everything happens when the test says so.
    @MainActor private final class Mac {
        var facts = Facts(helper: .missing, companion: .unknown)
        var on: Set<ProviderProductID> = []
        var date = Date(timeIntervalSince1970: 1_800_000_000)
        var did: [String] = []
        var off: Set<ProviderProductID> = [], settled = 0, looked = 0
        /// What the other browser says once it is chosen, and whether one quits.
        var other = Facts.Extension.off, quits = true

        func guide(_ defaults: UserDefaults) -> AUVSetupGuide {
            AUVSetupGuide(actions: AUVSetupActions(
                agree: { self.did.append("agree") },
                withdraw: { self.did.append("withdraw") },
                lookAround: { self.looked += 1 },
                alreadyOn: { self.on },
                turnOn: { agents in
                    self.on.formUnion(agents)
                    self.facts.sites = AUVSetupGuide.webAgents.filter(self.on.contains).map { .init(agent: $0, state: .waiting) }
                },
                turnOff: { agents in
                    self.on.subtract(agents)
                    self.facts.sites.removeAll { agents.contains($0.agent) }
                    self.off = agents
                },
                settleIn: { self.settled += 1 },
                use: { if self.facts.browser != $0 { self.did.append("use \($0.rawValue)"); self.facts.browser = $0; self.facts.companion = self.other; } },
                wear: { self.did.append("wear \($0.rawValue)") },
                wearPlain: { self.did.append("plain") },
                installHelper: { self.did.append("install"); self.facts.helper = .working },
                reinstallHelper: { self.did.append("reinstall") },
                openExtensionPage: { self.did.append("extensions") },
                reopenBrowser: { self.did.append("reopen"); return self.quits },
                openSite: { self.did.append("open \($0.rawValue)") },
                showBrowser: { self.did.append("browser") },
                read: { self.did.append("read \($0.rawValue)"); self.set($0, .waiting) },
                beginCheck: { self.did.append("check") },
                facts: { self.facts },
                greet: { self.did.append("greet") }
            ), offersChrome: true, defaults: defaults, now: { self.date })
        }

        func set(_ agent: ProviderProductID, _ state: Facts.Site) {
            for index in facts.sites.indices where facts.sites[index].agent == agent { facts.sites[index].state = state }
        }

        func took() -> [String] { defer { did = [] }; return did }
    }

    private func withDefaults(_ body: @MainActor (UserDefaults) async throws -> Void) async throws {
        let name = "auv.setup.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try await body(defaults)
    }

    /// Someone who is through the first three pages, with the helper in place.
    private func atBrowser(_ mac: Mac, _ defaults: UserDefaults, _ companion: Facts.Extension = .off) -> AUVSetupGuide {
        mac.facts = Facts(companion: companion)
        let guide = mac.guide(defaults)
        guide.open()
        for agent in [ProviderProductID.claude, .gemini] { guide.toggle(agent) }
        for _ in 0..<3 { guide.proceed() }
        return guide
    }

    private func pass(_ seconds: TimeInterval, _ mac: Mac, _ guide: AUVSetupGuide) {
        for _ in 0..<Int(seconds) { mac.date += 1; guide.tick() }
    }

    @Test("From the first page to the last, AUV turns nothing on before the person agrees")
    func wholeWay() async throws {
        try await withDefaults { defaults in
            #expect(AUVSetupGuide.comesFirst(build: "5", added: Date(timeIntervalSince1970: 1_000), defaults: defaults))
            let mac = Mac(), guide = mac.guide(defaults)
            var ended = 0
            guide.ended = { ended += 1 }
            guide.show = { guide.open() }
            guide.welcome()
            #expect(guide.page == .choose && guide.picked.isEmpty && mac.took() == ["plain"])
            guide.proceed()
            #expect(guide.page == .choose, "nothing is chosen yet")
            for agent in [ProviderProductID.codex, .claude, .gemini, .grok] { guide.toggle(agent) }
            guide.proceed()
            #expect(guide.page == .privacy && mac.on.isEmpty && !guide.isUnfinished && mac.took().isEmpty)
            guide.proceed()
            #expect(guide.page == .look && mac.on == [.codex, .claude, .gemini, .grok] && mac.settled == 1 && guide.isUnfinished)
            guide.wear(.wabiSabi)
            mac.facts.helper = .ready
            mac.facts.companion = .off
            guide.proceed()
            #expect(guide.page == .browser && guide.browserState == .turnOn && guide.staysInFront)
            #expect(mac.took() == ["agree", "install", "wear wabiSabi", "extensions"], "agreed to before anything is put in place")
            pass(5, mac, guide)
            #expect(guide.page == .browser && mac.took().isEmpty, "opened once, not at every look")
            guide.proceed()
            #expect(guide.page == .browser, "nothing gets past Safari's own answer")

            // The tick itself turns the page.
            mac.facts.companion = .on
            pass(1, mac, guide)
            #expect(guide.page == .sites && !guide.staysInFront && !guide.isChecked)
            #expect(mac.took() == ["check", "read claude", "read gemini", "read grok"])

            mac.set(.claude, .read)
            mac.set(.gemini, .needsSignIn)
            mac.set(.grok, .needsAccess)
            guide.update()
            #expect(guide.isChecked && guide.staysInFront && mac.took().isEmpty)
            // Each has its own button; a second click opens nothing more.
            mac.date += AUVSetupGuide.openAgain
            for _ in 0..<3 { guide.help(.gemini); guide.help(.grok) }
            #expect(mac.took() == ["open gemini", "extensions", "browser", "browser"])
            mac.date += AUVSetupGuide.askAgain
            guide.tick()
            #expect(mac.took() == ["read grok"])
            // A site being read again keeps what it said meanwhile.
            mac.set(.grok, .waiting)
            guide.tick()
            #expect(guide.facts.sites.map(\.state) == [.read, .needsSignIn, .needsAccess])
            mac.set(.grok, .read)
            guide.update()
            // No page is opened again while the person signs in there; the
            // browser says when they have, and only what was missing is read.
            mac.date += 600
            guide.tick()
            #expect(mac.took().isEmpty)
            #expect(guide.signedIn(.claude) && mac.took().isEmpty)
            #expect(guide.signedIn(.gemini) && mac.took() == ["read gemini"])
            mac.set(.gemini, .waiting)
            guide.tick()
            #expect(!guide.isChecked)
            mac.set(.gemini, .read)
            guide.tick()
            #expect(guide.facts.sites.map(\.state) == [.read, .read, .read] && guide.isDone(.sites) && guide.isPending)
            #expect(!guide.signedIn(.jimeng), "not one of the person's")

            // The button at the top reads them all once more, one round at a time.
            for agent in [ProviderProductID.claude, .gemini, .grok] { mac.set(agent, .waiting) }
            guide.refreshAll()
            guide.refreshAll()
            #expect(mac.took() == ["read claude", "read gemini", "read grok"] && !guide.isChecked)
            mac.date += AUVSetupGuide.readWait
            guide.tick()
            #expect(guide.isChecked)

            guide.proceed()
            guide.proceed()
            #expect(guide.isGreeting && !guide.isPending && ended == 0 && mac.took() == ["greet"], "the greeting comes first")
            guide.close()
            #expect(ended == 1 && !guide.isPending && !guide.isUnfinished)
        }
    }

    @Test("Any page that was reached can be looked at again, and nothing that is done is done again")
    func backAndForth() async throws {
        try await withDefaults { defaults in
            let mac = Mac(), guide = atBrowser(mac, defaults)
            defer { guide.close() }
            #expect(!guide.canGo(to: .sites) && !guide.canGo(to: .done))
            guide.visit(.sites)
            #expect(guide.page == .browser)
            mac.facts.companion = .on
            pass(1, mac, guide)
            mac.set(.claude, .read)
            mac.set(.gemini, .needsAccess)
            guide.update()
            _ = mac.took()

            // The look and the notice, and straight back.
            for page in [AUVSetupPage.look, .privacy] {
                guide.visit(page)
                #expect(guide.page == page && guide.isDone(page))
                guide.proceed()
                #expect(guide.page == .sites)
            }
            #expect(mac.took() == ["read gemini", "read gemini"], "what was read stays read")

            // Step by step, all the way back and forth.
            var seen: [AUVSetupPage] = []
            while guide.pageBefore != nil { guide.back(); seen.append(guide.page) }
            #expect(seen == [.browser, .look, .privacy, .choose])
            _ = mac.took()

            // One more agent: only its site is new.
            guide.toggle(.grok)
            guide.visit(.look)
            #expect(mac.on == [.claude, .gemini, .grok])
            guide.proceed()
            #expect(guide.page == .sites && mac.took() == ["read gemini", "read grok"])
            // One less: it isn't read any more, and the others stay.
            guide.visit(.choose)
            guide.toggle(.gemini)
            guide.proceed()
            #expect(guide.page == .sites && mac.on == [.claude, .grok] && guide.facts.sites.map(\.agent) == [.claude, .grok])

            // With no agent left nothing else can be reached.
            guide.visit(.choose)
            for agent in [ProviderProductID.claude, .grok] { guide.toggle(agent) }
            guide.visit(.look)
            guide.proceed()
            #expect(guide.page == .choose)
            // Codex alone needs no browser.
            guide.toggle(.codex)
            guide.proceed()
            #expect(guide.page == .done && guide.pages == [.choose, .privacy, .look, .done])
            guide.back()
            #expect(guide.page == .look)

            guide.visit(.choose)
            guide.startOver()
            #expect(guide.picked.isEmpty && mac.on.isEmpty && !guide.canGo(to: .privacy) && !guide.isDone(.look))
        }
    }

    @Test("From Safari to Chrome and back, only what was never done is asked for")
    func otherBrowser() async throws {
        try await withDefaults { defaults in
            let mac = Mac(), guide = atBrowser(mac, defaults, .on)
            defer { guide.close() }
            #expect(guide.page == .sites, "ticked already: Safari's page is passed")
            mac.set(.claude, .read)
            mac.set(.gemini, .read)
            guide.update()
            _ = mac.took()
            guide.visit(.browser)
            #expect(guide.browserState == .ready && mac.took().isEmpty)
            pass(3, mac, guide)
            #expect(guide.page == .browser, "looked at, not left by itself")

            guide.use(.chrome)
            #expect(guide.browserState == .turnOn && !guide.canGo(to: .sites) && mac.took() == ["use chrome"])
            // What Safari read says nothing about Chrome.
            #expect(guide.facts.sites.allSatisfy { $0.state == .waiting })
            for agent in [ProviderProductID.claude, .gemini] { mac.set(agent, .waiting) }
            pass(2, mac, guide)
            #expect(mac.took() == ["extensions"])
            mac.facts.companion = .on
            pass(1, mac, guide)
            #expect(guide.page == .sites && mac.took() == ["check", "read claude", "read gemini"])

            // Back to Safari, still ticked: straight to the sites.
            mac.other = .on
            guide.visit(.browser)
            guide.use(.safari)
            pass(1, mac, guide)
            #expect(guide.page == .sites && mac.took() == ["use safari", "check", "read claude", "read gemini"])

            // To and fro in a hurry opens nothing on the way.
            mac.other = .off
            guide.visit(.browser)
            for browser in [UsageBrowser.chrome, .safari, .chrome, .safari] { guide.use(browser) }
            #expect(!mac.took().contains("extensions"))
            pass(2, mac, guide)
            #expect(mac.took() == ["extensions"] && guide.browser == .safari)
        }
    }

    @Test("Opening Safari again leads to its settings; if that doesn't help, something else is tried")
    func reopening() async throws {
        try await withDefaults { defaults in
            let mac = Mac(), guide = atBrowser(mac, defaults, .asleep)
            defer { guide.close() }
            #expect(guide.page == .browser && guide.browserState == .preparing)
            pass(AUVSetupBrowserState.findingLimit, mac, guide)
            #expect(guide.browserState == .reopen)
            _ = mac.took()
            @MainActor func reopen() async throws {
                guide.act()
                guide.act()
                #expect(guide.isReopening && !guide.canGo(to: .look) && guide.pageBefore == nil)
                while guide.isReopening { try await Task.sleep(for: .milliseconds(5)) }
            }
            mac.quits = false
            try await reopen()
            #expect(guide.didNotQuit && guide.browserState == .reopen && mac.took() == ["reopen"])
            mac.quits = true
            try await reopen()
            #expect(!guide.didNotQuit && mac.took() == ["reopen", "extensions"])
            pass(AUVSetupBrowserState.findingLimit, mac, guide)
            #expect(guide.browserState == .reinstall)
            guide.act()
            #expect(mac.took() == ["reinstall"])
            mac.facts.companion = .off
            pass(1, mac, guide)
            #expect(guide.browserState == .turnOn && mac.took() == ["extensions"])
        }
    }

    @Test("With Safari closed and AUV ticked from before, its extension settings still come up for the sites")
    func closedSafari() async throws {
        try await withDefaults { defaults in
            let mac = Mac(), guide = atBrowser(mac, defaults, .on)
            defer { guide.close() }
            // The browser's page was passed, so nothing has opened them.
            #expect(guide.page == .sites && !mac.took().contains("extensions"))
            mac.facts.browserSince = nil
            pass(2, mac, guide)
            #expect(mac.took().isEmpty)
            // The first read has started it, and finds what is missing.
            mac.facts.browserSince = mac.date
            mac.set(.claude, .needsAccess)
            mac.set(.gemini, .needsAccess)
            guide.update()
            #expect(mac.took() == ["extensions"])
            pass(3, mac, guide)
            #expect(!mac.took().contains("extensions"), "once, not at every look")
            // Closed by the person, it isn't started behind their back.
            mac.facts.browserSince = nil
            pass(30, mac, guide)
            #expect(mac.took().isEmpty)
            guide.help(.claude)
            #expect(mac.took() == ["extensions"], "but by the button")

            // Opened for the tick a moment ago, they are there already.
            let other = Mac(), second = atBrowser(other, defaults)
            defer { second.close() }
            #expect(other.took().contains("extensions"))
            other.facts.browserSince = other.date + 2
            other.facts.companion = .on
            pass(4, other, second)
            other.set(.claude, .needsAccess)
            pass(2, other, second)
            #expect(second.page == .sites && !other.took().contains("extensions"))
        }
    }

    @Test("Someone who doesn't agree leaves nothing behind")
    func disagree() async throws {
        try await withDefaults { defaults in
            #expect(AUVSetupGuide.comesFirst(build: "5", added: Date(timeIntervalSince1970: 1_000), defaults: defaults))
            #expect(!AUVSetupGuide.hasAgreed(defaults: defaults))
            let mac = Mac()
            mac.on = [.claude]
            let guide = mac.guide(defaults)
            guide.show = { guide.open() }
            guide.welcome()
            guide.toggle(.claude)
            guide.use(.chrome)
            guide.proceed()
            pass(30, mac, guide)
            #expect(guide.page == .privacy && mac.took() == ["plain"] && mac.on.isEmpty)
            await withCheckedContinuation { left in guide.disagree { left.resume() } }
            guide.disagree { Issue.record("left twice") }
            #expect(mac.took() == ["withdraw"] && mac.on.isEmpty && mac.looked == 0)
            #expect(!AUVSetupGuide.hasAgreed(defaults: defaults) && AUVSetupGuide.comesFirst(build: "5", added: Date(timeIntervalSince1970: 1_000), defaults: defaults))
            guide.close()
        }
    }

    @Test("Without figures a site is read again first; its page opens once, however often it is asked for")
    func onePage() async throws {
        try await withDefaults { defaults in
            let mac = Mac(), guide = atBrowser(mac, defaults, .on)
            defer { guide.close() }
            mac.set(.gemini, .read)
            mac.date += AUVSetupGuide.readWait
            guide.tick()
            #expect(guide.facts.sites.map(\.state) == [.later, .read] && guide.triesAgain(.claude))
            _ = mac.took()
            guide.help(.claude)
            #expect(mac.took() == ["read claude"] && guide.facts.sites[0].state == .waiting)
            mac.date += AUVSetupGuide.readWait
            guide.tick()
            #expect(!guide.triesAgain(.claude))
            guide.help(.claude)
            #expect(mac.took() == ["open claude"] && guide.triesAgain(.claude), "then the way back is to read it")
            guide.help(.claude)
            mac.date += AUVSetupGuide.readWait
            guide.tick()
            guide.help(.claude)
            #expect(mac.took() == ["read claude", "browser"], "no second page")
        }
    }

    @Test("No page keeps anyone: what hangs says so, and later is not the end")
    func neverStuck() async throws {
        try await withDefaults { defaults in
            let mac = Mac(), guide = atBrowser(mac, defaults)
            defer { guide.close() }
            guide.skip()
            #expect(guide.page == .done && guide.leftOut && guide.canGo(to: .browser))
            guide.visit(.look)
            guide.proceed()
            #expect(guide.page == .done, "put off stays put off")
            guide.back()
            #expect(guide.page == .browser)
            mac.facts.helper = .working
            pass(AUVSetupBrowserState.preparingLimit, mac, guide)
            #expect(guide.browserState == .stuck && guide.pageBefore == .look)
            _ = mac.took()
            guide.act()
            #expect(mac.took().first == "install" && guide.browserState != .stuck)

            // Safari that never answers: the person's word goes.
            mac.facts.helper = .ready
            mac.facts.companion = .unknown
            pass(AUVSetupBrowserState.answerLimit + 1, mac, guide)
            #expect(guide.browserState == .turnOn && guide.asksThePerson)
            guide.act()
            #expect(guide.page == .sites)

            mac.date += AUVSetupGuide.readWait
            guide.tick()
            #expect(guide.isChecked && guide.facts.sites.map(\.state) == [.later, .later])
            mac.set(.claude, .read)
            guide.tick()
            #expect(guide.facts.sites.map(\.state) == [.read, .later])
            // Unticked in Safari meanwhile: back to that page.
            mac.facts.companion = .off
            pass(AUVSetupGuide.lostWait + 1, mac, guide)
            #expect(guide.page == .browser && guide.browserState == .turnOn)
        }
    }

    @Test("Setting up comes first on a new Mac and after each installation, until it is through; an update changes nothing")
    func comesFirst() async throws {
        try await withDefaults { defaults in
            let day = Date(timeIntervalSince1970: 1_000)
            @MainActor func first(_ build: String, _ added: Date?) -> Bool { AUVSetupGuide.comesFirst(build: build, added: added, defaults: defaults) }
            let mac = Mac()
            mac.on = [.codex, .claude]
            mac.facts = Facts()
            #expect(first("5", day))
            #expect(first("5", day), "AUV quit before the person was through")
            let guide = mac.guide(defaults)
            var ended = 0
            guide.ended = { ended += 1 }
            guide.show = { guide.open() }
            guide.welcome()
            #expect(guide.page == .choose && guide.picked.isEmpty, "what was on before is not taken for a choice")
            guide.close()
            #expect(ended == 0 && first("5", day), "closing the window is not the end")
            guide.welcome()
            #expect(mac.on.isEmpty, "nothing is read for what an earlier copy watched")
            guide.toggle(.claude)
            guide.proceed()
            guide.proceed()
            #expect(guide.page == .look && mac.on == [.claude] && mac.off.contains(.codex))
            guide.close()

            // The next launch goes on with the looks.
            mac.facts.companion = .off
            #expect(first("5", day))
            let again = mac.guide(defaults)
            again.show = { again.open() }
            again.welcome()
            #expect(again.page == .look)
            again.proceed()
            again.skip()
            #expect(again.page == .done)
            again.finish()
            again.close()
            #expect(!first("5", day), "an ordinary launch")

            defaults.set("6", forKey: AUVSetupGuide.updatedKey)
            #expect(!first("6", day + 30) && !first("6", day + 30), "AUV updated itself")
            #expect(first("6", day + 60), "the same build put back by hand")
            #expect(!defaults.bool(forKey: AUVSetupGuide.agreedKey))
            again.finish()
            #expect(first("7", day + 120), "a newer one put in by hand")
            again.finish()
            #expect(!first("8", nil), "a copy outside Applications")
        }
    }

    @Test("The notice names every official source, the signer and the way out, in both languages")
    func notice() {
        for language in [AppLanguage.simplifiedChinese, .english] {
            let text = AUVPrivacyNotice(language: language).sections.flatMap { [$0.title] + $0.lines }.joined(separator: "\n")
            for word in ["github.com/ShaoJHe-SilkRoad/UMA", "shaotinghe.com", "AUV Browser Companion", "C6TUZVJ6SJ", "Cookie".lowercased()] {
                #expect(text.lowercased().contains(word.lowercased()), "\(language) \(word)")
            }
            #expect(!text.contains("你"))
        }
    }

    @Test("Every page fits, in every look and language")
    func fits() throws {
        let before = AUVLook.current
        defer { AUVLook.current = before }
        for look in AUVLook.allCases {
            AUVLook.current = look
            for language in [AppLanguage.simplifiedChinese, .english] {
                for chrome in [false, true] {
                    for name in ["choose", "look", "preparing", "stuck", "failed", "move", "nochrome", "extension", "reopen", "noquit", "reinstall", "ready",
                                 "allow", "checking", "check", "read", "done", "later", "greeting"] {
                        let guide = AUVSetupGuide.preview(name, chrome: chrome, showsHelp: true)
                        let pages = AUVSetupPages(guide: guide, language: language)
                            .frame(width: AUVSetupGuideView.size.width)
                        let host = NSHostingView(rootView: pages)
                        let height = host.fittingSize.height
                        #expect(height > 150 && height <= AUVSetupGuideView.size.height, "\(look) \(language) \(name) chrome \(chrome): \(height)")
                    }
                }
            }
        }
    }
}
