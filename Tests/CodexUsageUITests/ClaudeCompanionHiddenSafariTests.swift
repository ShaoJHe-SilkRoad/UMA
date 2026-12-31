import ClaudeBrowserNativeHostCore
import ClaudeBrowserBridgeProtocol
import ClaudeSafariHostIPC
import Foundation
import JavaScriptCore
import Testing
@testable import CodexUsageUI

/// No read may put a page in front of the person, whatever Safari's windows do.
/// These run the shipped background page against a stand-in for Safari's API,
/// the containing app and the clock
/// (Tests/Fixtures/ClaudeCompanion/background-harness.js).
@Suite("Claude companion with Safari hidden")
struct ClaudeCompanionHiddenSafariTests {
    private static let firstRead = "11111111-1111-4111-8111-111111111111"
    private static let secondRead = "22222222-2222-4222-8222-222222222222"

    @Test("A hidden Safari gets the read in a window that starts in the Dock")
    func temporaryPlacementOpensItsOwnWindow() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: "temporaryWindow")
        #expect(page.log.contains("windows.create focused=false state=minimized"))
        #expect(!page.log.contains { $0.hasPrefix("tabs.create") || $0.hasPrefix("windows.update") })
    }

    /// Asked for a tab with no window there, Safari would open one, in view.
    @Test("Without a window a read opens one in the Dock; a minimized one takes the tab", arguments: [
        ([], true), (["private"], true), (["minimized"], false), (["minimized", "normal"], false),
    ] as [([String], Bool)])
    func windowOnlyWhenThereIsNone(windows: [String], opensOne: Bool) throws {
        let page = try CompanionPage()
        page.setPersonsWindows(windows)
        page.dispatchRead(Self.firstRead, placement: "existingWindow")
        #expect(page.log.contains("windows.create focused=false state=minimized") == opensOne)
        #expect(page.log.contains("tabs.create background") == !opensOne)
        #expect(!page.log.contains { $0.contains("active") || $0.contains("focused=true") || $0.hasPrefix("windows.update") })
    }

    @Test("A window Safari opened in view is put into the Dock at once")
    func windowIsMinimizedAfterwards() throws {
        let page = try CompanionPage()
        page.setWindowBehavior("minimizedLater")
        page.dispatchRead(Self.firstRead, placement: "temporaryWindow")
        #expect(page.log.contains("windows.update 901 state=minimized"))
        #expect(page.openOwnWindows == 1)
        #expect(page.terminals.isEmpty)
    }

    /// Better no figures this time than a window in view; the next read opens
    /// a tab, and no receipt holds it back.
    @Test("A window that stays in view, or is refused, ends the read, and no read tries one again",
          arguments: ["visible", "refused"])
    func noWindowStaysInView(behavior: String) throws {
        let page = try CompanionPage()
        page.setWindowBehavior(behavior)
        page.dispatchRead(Self.firstRead, placement: "temporaryWindow")
        page.advance(milliseconds: 1_000)
        #expect(page.openOwnWindows == 0)
        #expect(page.terminals.last?["status"] as? String == "tabUnavailable")
        #expect(page.log.contains("receipt-removed FAILED"))

        page.clearLog()
        page.dispatchRead(Self.secondRead, placement: "temporaryWindow")
        #expect(page.log.contains("tabs.create background"))
        #expect(!page.log.contains { $0.hasPrefix("windows.create") })
    }

    @Test("With no window at all and none allowed, nothing opens")
    func nothingOpensWithoutAWindow() throws {
        let page = try CompanionPage()
        page.setPersonsWindows([])
        page.setWindowBehavior("refused")
        for read in [Self.firstRead, Self.secondRead] {
            page.dispatchRead(read, placement: "existingWindow")
            #expect(page.terminals.last?["status"] as? String == "tabUnavailable")
        }
        #expect(!page.log.contains { $0.hasPrefix("tabs.create") })
    }

    /// A tab Safari never loaded still shows the read's one-time code, or no
    /// address at all while it stays behind the others. Before, it stayed open
    /// and its receipt held the next read back for two minutes.
    @Test("A tab that never loaded is closed and does not hold the next read", arguments: ["address", "behind"])
    func unloadedTabIsClosed(shown: String) throws {
        let page = try CompanionPage()
        page.showTabs(shown)
        page.dispatchRead(Self.firstRead, placement: "existingWindow")
        page.advance(milliseconds: 31_000)
        #expect(page.log.contains("tabs.remove 71"))
        #expect(page.terminals.last?["status"] as? String == "tabUnavailable")
        page.clearLog()
        page.dispatchRead(Self.secondRead, placement: "temporaryWindow")
        #expect(page.log.contains("automation refreshStarted"))
        #expect(page.log.contains("windows.create focused=false state=minimized"))
    }

    @Test("A visible Safari keeps the read in a background tab", arguments: [nil, "existingWindow"])
    func existingPlacementKeepsABackgroundTab(placement: String?) throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: placement)
        #expect(page.log.contains("tabs.create background"))
        #expect(!page.log.contains { $0.hasPrefix("windows.create") })
    }

    @Test("An unknown placement is not a read command")
    func unknownPlacementIsIgnored() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: "minimizedWindow")
        #expect(!page.log.contains("automation refreshStarted"))
    }

    /// Signed out, claude.ai sends the read's page to its sign-in page and the
    /// read's marker is lost. Before, the read waited out its 30 seconds, then
    /// closed the page under the person signing in and held the next read
    /// with its receipt.
    @Test("A read sent to claude.ai's sign-in page ends at once as sign-in needed", arguments: [nil, "temporaryWindow"])
    func signInPageEndsTheRead(placement: String?) throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: placement)
        page.signInPage(tabID: 71)
        let terminal = try #require(page.terminals.last)
        #expect(terminal["status"] as? String == "signInRequired")
        #expect(terminal["providerFailureReason"] as? String == "PROVIDER_SESSION_UNAVAILABLE")
        #expect(page.log.contains(placement == nil ? "tabs.remove 71" : "windows.remove 901"))
        #expect(page.log.contains("receipt-removed FAILED"))

        // Nothing is left to hold the next read.
        page.dispatchRead(Self.secondRead, placement: nil)
        #expect(page.log.filter { $0.hasPrefix("tabs.create") || $0.hasPrefix("windows.create") }.count == 2)
    }

    @Test("A sign-in page in a tab the read did not open changes nothing")
    func signInPageInAnotherTabIsIgnored() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: nil)
        page.signInPage(tabID: 5)
        page.signInPage(tabID: 71, url: "https://claude.ai/new")
        #expect(page.terminals.isEmpty)
        #expect(!page.log.contains { $0.hasPrefix("tabs.remove") })
    }

    /// A page that never loads gives no proof of ownership, so its tab is not
    /// closed. The temporary window the read itself made, still holding only
    /// that tab, is closed instead of being left on screen.
    @Test("A temporary window whose page never reports back is closed")
    func unansweredTemporaryWindowIsClosed() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: "temporaryWindow")
        page.advance(milliseconds: 31_000)
        #expect(page.log.contains("windows.remove 901"))
    }

    /// Before, one spent reconnect left the page deaf to every wake until
    /// Safari reloaded it, which AUV showed as "Companion starting" for hours.
    @Test("A lost native port keeps reconnecting with back-off")
    func lostPortKeepsReconnecting() throws {
        let page = try CompanionPage()
        #expect(page.portCount == 1)
        page.disconnectNewestPort()
        #expect(page.portCount == 2)
        page.disconnectNewestPort()
        #expect(page.portCount == 2)
        page.advance(milliseconds: 1_000)
        #expect(page.portCount == 3)
        page.disconnectNewestPort()
        page.advance(milliseconds: 4_000)
        #expect(page.portCount == 3)
        page.advance(milliseconds: 1_000)
        #expect(page.portCount == 4)
        for _ in 0..<3 {
            page.disconnectNewestPort()
            page.advance(milliseconds: 60_000)
        }
        #expect(page.portCount == 7)
    }

    /// Safari can hold back a background page's timers, so the receipt of a
    /// read whose page never loaded may outlive its expiry. The next read
    /// settles it instead of being refused as an ownership loss.
    @Test("An expired receipt does not block the next read when timers stalled")
    func expiredReceiptIsSettledByTheNextRead() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.firstRead, placement: nil)
        page.advance(milliseconds: 31_000)
        page.clearLog()
        page.suspendTimers(true)
        page.advance(milliseconds: 3 * 60_000)
        page.dispatchRead(Self.secondRead, placement: nil)
        #expect(page.log.contains("receipt-removed EXPIRED"))
        #expect(!page.log.contains("automation ownedTabOwnershipLost"))
        #expect(page.log.contains("tabs.create background"))
    }

    /// Live on macOS 27.2, removing a temporary window's only tab left the
    /// empty window open, so a finished read closes the window itself.
    @Test("A finished read closes its temporary window, not only the tab")
    func finishedReadClosesTheWholeWindow() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let background = try String(
            contentsOf: root.appendingPathComponent("BrowserExtension/Shared/background-core.js"),
            encoding: .utf8
        )
        #expect(background.contains("""
              if (!await closeTemporaryProviderWindow(read)) {
                await api.tabs.remove(read.providerOwnedTabID);
              }
        """))
        #expect(background.contains("const expectedTabID = read.providerOwnedTabID"))
    }

    @Test("AUV asks for a temporary window only when Safari has none on screen")
    func placementFollowsSafariVisibility() {
        #expect(SafariWindowVisibility.placement(hasWindowOnCurrentDesktop: false) == .temporaryWindow)
        #expect(SafariWindowVisibility.placement(hasWindowOnCurrentDesktop: true) == .existingWindow)
        #expect(SafariWindowVisibility.placement(hasWindowOnCurrentDesktop: nil) == .existingWindow)
    }

    /// Seen on Nov 15 2026: with Safari on screen, a third of reads ended as
    /// tabUnavailable because Safari suspended the hidden background tab, and
    /// the automatic retry opened another background tab that went the same way.
    @Test("After a silent tab the retry goes to the Dock once, and only for that site")
    func silentBackgroundTabRetriesInTheDock() {
        var policy = ClaudeSafariReadPlacementPolicy()
        #expect(policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: true) == .existingWindow)
        #expect(policy.placementForNextRead(of: .gemini, hasWindowOnCurrentDesktop: nil) == .existingWindow)
        policy.readEnded(.tabUnavailable, of: .claude)
        policy.readEnded(.refreshCompleted, of: .gemini)
        #expect(policy.placementForNextRead(of: .gemini, hasWindowOnCurrentDesktop: true) == .existingWindow)
        #expect(policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: true) == .temporaryWindow)
        // That failed too: from here on a silent tab is followed by a tab.
        policy.readEnded(.tabUnavailable, of: .claude)
        for _ in 0..<3 {
            #expect(policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: true) == .existingWindow)
            policy.readEnded(.tabUnavailable, of: .claude)
        }

        // Other endings leave placement alone.
        for status in [ClaudeBrowserAutomationStatus.usageUnavailable, .signInRequired,
                       .permissionRequired, .ownedTabOwnershipLost] {
            var policy = ClaudeSafariReadPlacementPolicy()
            _ = policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: true)
            policy.readEnded(status, of: .claude)
            #expect(policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: true) == .existingWindow)
        }
    }

    @Test("With no window on screen, the way that brought figures is used first from then on")
    func hiddenSafariKeepsWhatWorks() {
        var policy = ClaudeSafariReadPlacementPolicy()
        #expect(policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: false) == .temporaryWindow)
        policy.readEnded(.ownedTabOwnershipLost, of: .claude)
        #expect(policy.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: false) == .existingWindow)
        policy.readEnded(.refreshCompleted, of: .claude)
        for provider in [BrowserUsageProvider.claude, .grok] {
            #expect(policy.placementForNextRead(of: provider, hasWindowOnCurrentDesktop: false) == .existingWindow)
        }
        // While neither brings figures, both keep being tried.
        var failing = ClaudeSafariReadPlacementPolicy()
        let tried = (0..<4).map { _ in
            let placement = failing.placementForNextRead(of: .claude, hasWindowOnCurrentDesktop: false)
            failing.readEnded(.tabUnavailable, of: .claude)
            return placement
        }
        #expect(tried == [.temporaryWindow, .existingWindow, .temporaryWindow, .existingWindow])
    }

    @Test("Only a full-size, visible Safari window counts as on screen")
    func browserWindowDetection() {
        func window(pid: pid_t, layer: Int = 0, alpha: Double = 1, width: CGFloat = 1_200) -> [String: Any] {
            [
                kCGWindowOwnerPID as String: pid,
                kCGWindowLayer as String: layer,
                kCGWindowAlpha as String: alpha,
                kCGWindowBounds as String: CGRect(x: 0, y: 0, width: width, height: 800)
                    .dictionaryRepresentation,
            ]
        }
        let safari: Set<pid_t> = [707]
        #expect(SafariWindowVisibility.containsBrowserWindow([window(pid: 707)], ownedBy: safari))
        #expect(!SafariWindowVisibility.containsBrowserWindow([window(pid: 12)], ownedBy: safari))
        #expect(!SafariWindowVisibility.containsBrowserWindow([window(pid: 707, layer: 25)], ownedBy: safari))
        #expect(!SafariWindowVisibility.containsBrowserWindow([window(pid: 707, alpha: 0)], ownedBy: safari))
        #expect(!SafariWindowVisibility.containsBrowserWindow([window(pid: 707, width: 120)], ownedBy: safari))
        #expect(!SafariWindowVisibility.containsBrowserWindow([], ownedBy: safari))
    }

    @Test("A read request carries its placement; other requests cannot")
    func requestCarriesPlacement() throws {
        let read = ClaudeSafariHostIPCRequest(
            requestID: Self.firstRead,
            runtimeGenerationID: "3828ea01-d15a-47dc-8d2b-9ee20967da71",
            operation: .automaticRefresh,
            providerPlacement: .temporaryWindow
        )
        #expect(read.isStructurallyValid)
        let decoded = try JSONDecoder().decode(
            ClaudeSafariHostIPCRequest.self, from: JSONEncoder().encode(read)
        )
        #expect(decoded.providerPlacement == .temporaryWindow)
        let verify = ClaudeSafariHostIPCRequest(
            requestID: Self.secondRead,
            runtimeGenerationID: "3828ea01-d15a-47dc-8d2b-9ee20967da71",
            operation: .verifyCompanion,
            providerPlacement: .temporaryWindow
        )
        #expect(!verify.isStructurallyValid)
    }
}

/// On Nov 1 2026 the installed companion stopped answering wakes while Safari kept
/// running, and every sync then stopped at the handshake. Why it went quiet was
/// not established, so these cover each way the page can recover by itself.
@Suite("Claude companion self-recovery")
struct ClaudeCompanionSelfRecoveryTests {
    private static let firstWake = "11111111-1111-4111-8111-111111111111"
    private static let secondWake = "22222222-2222-4222-8222-222222222222"
    private static let read = "33333333-3333-4333-8333-333333333333"

    @Test("A native message that is never answered stops holding back later ones")
    func unansweredNativeMessageExpires() throws {
        let page = try CompanionPage()
        page.clearLog()
        page.setNativeAnswers(false)
        page.dispatchWake(Self.firstWake)
        page.advance(milliseconds: 7_000)
        page.setNativeAnswers(true)
        page.dispatchWake(Self.secondWake)
        #expect(!page.log.contains("automation extensionBackgroundReady"))
        page.advance(milliseconds: 1_000)
        #expect(page.log.contains("automation extensionBackgroundReady"))
    }

    @Test("A command releases an overdue native message when timers are held back")
    func commandReleasesOverdueMessage() throws {
        let page = try CompanionPage()
        page.setNativeAnswers(false)
        page.dispatchWake(Self.firstWake)
        page.suspendTimers(true)
        page.advance(milliseconds: 9_000)
        page.setNativeAnswers(true)
        page.clearLog()
        page.dispatchWake(Self.secondWake)
        #expect(page.log.contains("automation extensionBackgroundReady"))
    }

    @Test("Two missed liveness checks reload the page; one does not")
    func missedChecksReload() throws {
        let page = try CompanionPage()
        page.setNativeAnswers(false)
        page.advance(milliseconds: 68_000)
        #expect(!page.log.contains("runtime.reload"))
        page.advance(milliseconds: 68_000)
        #expect(page.log.contains("runtime.reload"))
    }

    @Test("An answered check clears a missed one")
    func answeredCheckClearsMiss() throws {
        let page = try CompanionPage()
        page.setNativeAnswers(false)
        page.advance(milliseconds: 68_000)
        page.setNativeAnswers(true)
        page.advance(milliseconds: 60_000)
        page.setNativeAnswers(false)
        page.advance(milliseconds: 60_000)
        #expect(!page.log.contains("runtime.reload"))
    }

    /// A native side that stays gone must not restart the page every two minutes.
    @Test("Reloads are at least 30 minutes apart")
    func reloadsAreSpaced() throws {
        let page = try CompanionPage()
        page.setNativeAnswers(false)
        page.advance(milliseconds: 136_000)
        #expect(page.log.filter { $0 == "runtime.reload" }.count == 1)
        page.advance(milliseconds: 20 * 60_000)
        #expect(page.log.filter { $0 == "runtime.reload" }.count == 1)
        page.advance(milliseconds: 12 * 60_000)
        #expect(page.log.filter { $0 == "runtime.reload" }.count == 2)
    }

    @Test("The liveness check leaves a read in progress alone")
    func checkSkipsARead() throws {
        let page = try CompanionPage()
        page.advance(milliseconds: 50_000)
        page.dispatchRead(Self.read, placement: nil)
        let loads = page.receiptLoads
        page.advance(milliseconds: 15_000)
        #expect(page.receiptLoads == loads)
        #expect(!page.log.contains("runtime.reload"))
    }

    @Test("A port with no commands for five minutes is replaced, without announcing itself")
    func idlePortIsRenewed() throws {
        let page = try CompanionPage()
        #expect(page.portCount == 1)
        page.advance(milliseconds: 4 * 60_000)
        page.dispatchWake(Self.firstWake)
        page.advance(milliseconds: 2 * 60_000)
        #expect(page.portCount == 1)
        page.clearLog()
        page.advance(milliseconds: 4 * 60_000)
        #expect(page.portCount == 2)
        #expect(page.log.contains("port.disconnect"))
        #expect(!page.log.contains("automation extensionBackgroundReady"))
        page.dispatchWake(Self.secondWake)
        #expect(page.log.contains("automation extensionBackgroundReady"))
    }

    /// A slow native reply can save a receipt after the page stopped waiting for
    /// it. Nothing else would ever settle that receipt without a reload.
    @Test("The check settles a receipt the page does not know about")
    func unknownReceiptIsSettled() throws {
        let page = try CompanionPage()
        page.plantExpiredReceipt(Self.read)
        page.advance(milliseconds: 60_000)
        #expect(page.log.contains("receipt-removed EXPIRED"))
    }

    /// Seen live on 2026-11-15: a read whose page went silent closed its tab and
    /// wrote FAILED, but the reply to the removal never came back. The receipt
    /// still named the tab, recovery only knew how to clean up a tab that was
    /// not yet terminal, and every later read was refused as an ownership loss,
    /// so no usage page was opened again.
    @Test("A FAILED receipt whose removal was lost no longer blocks every read")
    func terminalReceiptWithTabIsSettled() throws {
        let page = try CompanionPage()
        page.plantExpiredReceipt(Self.read, state: "FAILED", ownedTabID: 83_818)
        page.advance(milliseconds: 60_000)
        #expect(page.log.contains("receipt-removed FAILED"))
        // Its tab was already closed during cleanup; nothing is closed again.
        #expect(!page.log.contains("tabs.remove 83818"))

        page.clearLog()
        page.dispatchRead(Self.firstWake, placement: nil)
        #expect(page.log.contains("automation refreshStarted"))
        #expect(page.log.contains("tabs.create background"))
        #expect(!page.log.contains("automation ownedTabOwnershipLost"))
    }

    /// Seen live on 2026-11-23: an expired EXTRACTING receipt still named a tab
    /// Safari had open, and no page came back to prove it. Every read for over
    /// an hour was refused as an ownership loss before any tab was opened,
    /// until the person closed that tab.
    @Test("An expired receipt whose tab stays open and unproven stops blocking reads")
    func unprovableOpenTabReceiptIsGivenUp() throws {
        let page = try CompanionPage()
        page.plantExpiredReceipt(Self.read, state: "EXTRACTING", ownedTabID: 83_818)
        page.advance(milliseconds: 60_000)
        #expect(!page.log.contains { $0.hasPrefix("receipt-removed") })

        // Its page still has a while to come back through the recovery port.
        page.clearLog()
        page.dispatchRead(Self.firstWake, placement: nil)
        #expect(page.log.contains("automation ownedTabOwnershipLost"))
        #expect(!page.log.contains("tabs.create background"))

        page.advance(milliseconds: 61_000)
        #expect(page.log.contains("receipt-removed FAILED"))
        #expect(page.log.contains("trace status=staleReceiptAbandoned tab=present"))
        // Nothing proves the open tab is still the read's, so it is left alone.
        #expect(!page.log.contains("tabs.remove 83818"))

        page.clearLog()
        page.dispatchRead(Self.secondWake, placement: nil)
        #expect(page.log.contains("automation refreshStarted"))
        #expect(page.log.contains("tabs.create background"))
        #expect(!page.log.contains("automation ownedTabOwnershipLost"))
    }

    /// Safari can hold back a background page's timers; the next read then
    /// gives the receipt up itself once the page has had its while.
    @Test("An unproven open tab's receipt is given up by a read when timers stalled")
    func unprovableOpenTabReceiptIsGivenUpWithStalledTimers() throws {
        let page = try CompanionPage()
        page.plantExpiredReceipt(Self.read, state: "RESULT_READY", ownedTabID: 83_818)
        page.advance(milliseconds: 60_000)
        page.suspendTimers(true)
        page.advance(milliseconds: 61_000)
        page.clearLog()
        page.dispatchRead(Self.firstWake, placement: nil)
        #expect(page.log.contains("receipt-removed FAILED"))
        #expect(!page.log.contains("tabs.remove 83818"))
        #expect(page.log.contains("automation refreshStarted"))
        #expect(!page.log.contains("automation ownedTabOwnershipLost"))
    }

    /// Before, a cleanup the receipt refused to record returned before closing
    /// the tab, which is how a proven tab could outlive its receipt.
    @Test("A cleanup the receipt does not record still closes the proven tab")
    func unrecordedCleanupStillClosesTheTab() throws {
        let page = try CompanionPage()
        page.refuseTransitions(to: "CLEANUP_REQUESTED")
        page.dispatchRead(Self.read, placement: nil)
        page.connectProvider(tabID: 71)
        page.providerSend("""
        { type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: "uma-v2-\(String(repeating: "a", count: 43))" }
        """)
        page.providerSendCorrelated(type: "umaClaudeProviderReadyV2", requestID: Self.read)
        page.advance(milliseconds: 10_000)
        #expect(page.log.contains("tabs.remove 71"))
        #expect(page.log.contains("trace status=cleanupUnrecorded tabGone=1"))
        #expect(page.log.contains { $0.hasPrefix("trace status=tabUnavailable") })
    }

    /// Seen live after the native process was killed: each command arrived
    /// twice, both copies started a read, and the read was refused.
    /// Safari suspends a background tab's process when its page goes quiet, and
    /// the read used to wait out its whole deadline with nothing able to answer.
    @Test("A read ends early once its page stops answering, and leaves a trace")
    func silentPageEndsTheReadEarly() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.read, placement: nil)
        page.connectProvider(tabID: 71)
        page.providerSend("""
        { type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: "uma-v2-\(String(repeating: "a", count: 43))" }
        """)
        page.providerSendCorrelated(type: "umaClaudeProviderReadyV2", requestID: Self.read)
        let extract = "umaClaudeExtractProviderUsageV2"
        #expect(page.providerPosted.filter { $0 == extract }.count == 1)

        page.advance(milliseconds: 3_000)
        #expect(page.providerPosted.filter { $0 == extract }.count == 4)
        #expect(page.providerPosted.filter { $0 == "umaClaudeProviderRouteEventV2" }.count >= 3)
        #expect(page.providerPosted.filter { $0 == "umaClaudeProviderResendResultV2" }.count == 3)
        page.providerSendProgress("extractReceived", requestID: Self.read)
        page.providerSendProgress("not-a-step", requestID: Self.read)
        #expect(!page.log.contains { $0.hasPrefix("trace ") })

        // Six seconds after it was last heard from, at second nine.
        page.advance(milliseconds: 5_000)
        #expect(!page.log.contains { $0.hasPrefix("trace ") })
        page.advance(milliseconds: 1_000)
        let trace = try #require(page.log.first { $0.hasPrefix("trace ") })
        #expect(trace.contains("status=tabUnavailable"))
        #expect(trace.contains("ports=1"))
        #expect(trace.contains("extractSent+0"))
        #expect(trace.contains("extractReceived+3000"))
        #expect(trace.contains("pageSilent+9000"))
        #expect(!trace.contains("not-a-step"))
        #expect(page.log.contains("tabs.remove 71"))

        // Finishing stops the asking.
        page.providerClearPosted()
        page.advance(milliseconds: 5_000)
        #expect(!page.providerPosted.contains(extract))
    }

    @Test("A page that keeps answering is given the whole deadline")
    func answeringPageIsNotCutShort() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.read, placement: nil)
        page.connectProvider(tabID: 71)
        page.providerSend("""
        { type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: "uma-v2-\(String(repeating: "a", count: 43))" }
        """)
        page.providerSendCorrelated(type: "umaClaudeProviderReadyV2", requestID: Self.read)
        for _ in 0..<25 {
            page.advance(milliseconds: 1_000)
            page.providerSendCorrelated(type: "umaClaudeProviderAliveV2", requestID: Self.read)
        }
        #expect(!page.log.contains { $0.hasPrefix("trace ") })
        page.advance(milliseconds: 6_000)
        let trace = try #require(page.log.first { $0.hasPrefix("trace ") })
        #expect(trace.contains("status=tabUnavailable"))
        #expect(!trace.contains("pageSilent"))
    }

    @Test("A command delivered twice is handled once")
    func repeatedCommandsAreDropped() throws {
        let page = try CompanionPage()
        page.clearLog()
        page.dispatchWake(Self.firstWake)
        page.dispatchWake(Self.firstWake)
        #expect(page.log.filter { $0 == "automation extensionBackgroundReady" }.count == 1)
        page.dispatchRead(Self.read, placement: nil)
        page.dispatchRead(Self.read, placement: nil)
        #expect(page.log.filter { $0 == "automation refreshStarted" }.count == 1)
        #expect(page.log.filter { $0 == "tabs.create background" }.count == 1)
        #expect(!page.log.contains("automation ownedTabOwnershipLost"))
    }

    /// Both pass the first in-progress check while waiting on the receipt load.
    @Test("Two different read requests at once start only one read")
    func concurrentReadsStartOne() throws {
        let page = try CompanionPage()
        page.clearLog()
        page.dispatchReadsTogether(Self.firstWake, Self.secondWake)
        #expect(page.log.filter { $0 == "automation refreshStarted" }.count == 1)
        #expect(page.log.filter { $0 == "tabs.create background" }.count == 1)
        #expect(page.log.contains("automation usageUnavailable"))
    }

    @Test("A disconnected port whose reconnect timer was lost is restored by the check")
    func lostReconnectIsRestored() throws {
        let page = try CompanionPage()
        page.disconnectNewestPort()
        #expect(page.portCount == 2)
        page.disconnectNewestPort()
        page.suspendTimers(true)
        page.advance(milliseconds: 500)
        page.suspendTimers(false)
        page.advance(milliseconds: 60_000)
        #expect(page.portCount == 3)
    }

    /// With no answer the receipt's state is unknown, so reads are refused, but
    /// only until the native side answers.
    @Test("Reads resume once the native side answers after a silent start")
    func silentStartDoesNotBlockForever() throws {
        let page = try CompanionPage(nativeAnswersAtStart: false)
        page.advance(milliseconds: 8_000)
        page.dispatchRead(Self.read, placement: nil)
        page.advance(milliseconds: 8_000)
        #expect(!page.log.contains("tabs.create background"))
        page.setNativeAnswers(true)
        page.advance(milliseconds: 60_000)
        page.dispatchRead(Self.secondWake, placement: nil)
        #expect(page.log.contains("tabs.create background"))
    }
}

/// One background page in its own JavaScriptCore context. JavaScriptCore runs
/// every pending promise job when a script evaluation returns, so each call
/// here leaves the page settled.
final class CompanionPage {
    private let context: JSContext

    init(nativeAnswersAtStart: Bool = true, packagedWithGemini: Bool = false) throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        let context = try #require(JSContext())
        var failure: String?
        context.exceptionHandler = { _, exception in failure = exception?.toString() }
        context.evaluateScript("globalThis.UMACompanionHarnessNativeAnswersAtStart = \(nativeAnswersAtStart)")
        context.evaluateScript("globalThis.UMACompanionHarnessGemini = \(packagedWithGemini)")
        let geminiFiles = packagedWithGemini
            ? ["gemini", "grok", "jimeng"].map { "BrowserExtension/Shared/\($0)-usage-extractor.js" } : []
        for file in geminiFiles + [
            "BrowserExtension/Shared/claude-usage-extractor.js",
            "BrowserExtension/Shared/owned-provider-tab-v2-reducer.js",
            "Tests/Fixtures/ClaudeCompanion/background-harness.js",
            "BrowserExtension/Shared/background-core.js",
        ] {
            let source = try String(contentsOf: root.appendingPathComponent(file), encoding: .utf8)
            context.evaluateScript(source, withSourceURL: URL(string: "file:///\(file)"))
            #expect(failure == nil, "\(file): \(failure ?? "")")
        }
        self.context = context
    }

    var log: [String] {
        context.evaluateScript("UMACompanionHarness.entries()")?.toArray() as? [String] ?? []
    }

    var portCount: Int {
        Int(context.evaluateScript("UMACompanionHarness.portCount()")?.toInt32() ?? 0)
    }

    var receiptLoads: Int {
        Int(context.evaluateScript("UMACompanionHarness.receiptLoads()")?.toInt32() ?? 0)
    }

    func plantExpiredReceipt(_ requestID: String, state: String? = nil, ownedTabID: Int? = nil) {
        let stateArgument = state.map { "\"\($0)\"" } ?? "undefined"
        let tabArgument = ownedTabID.map(String.init) ?? "undefined"
        context.evaluateScript("""
        UMACompanionHarness.plantExpiredReceipt("\(requestID)", \(stateArgument), \(tabArgument))
        """)
    }

    func plantReceipt(_ requestID: String, state: String, tabID: Int, provider: String, generation: String? = nil) {
        context.evaluateScript("""
        UMACompanionHarness.plantExpiredReceipt("\(requestID)", "\(state)", \(tabID), "\(provider)", \(generation.map { "\"\($0)\"" } ?? "undefined"))
        """)
    }

    func plantUnreadableReceipt(provider: String) {
        context.evaluateScript("UMACompanionHarness.plantUnreadableReceipt(\"\(provider)\")")
    }

    func removePlantedReceipt(provider: String) {
        context.evaluateScript("UMACompanionHarness.removePlantedReceipt(\"\(provider)\")")
    }

    /// The states of the person's own windows; "private" is a private one.
    func setPersonsWindows(_ states: [String]) {
        context.evaluateScript("UMACompanionHarness.setPersonsWindows(\(states))")
    }

    func setWindowBehavior(_ behavior: String) {
        context.evaluateScript("UMACompanionHarness.setWindowBehavior(\"\(behavior)\")")
    }

    func showTabs(_ what: String) { context.evaluateScript("UMACompanionHarness.showTabs(\"\(what)\")") }

    var openOwnWindows: Int {
        Int(context.evaluateScript("UMACompanionHarness.openOwnWindows()")?.toInt32() ?? 0)
    }

    func providerSend(_ message: String, from tabID: Int) {
        context.evaluateScript("UMACompanionHarness.providerSendFrom(\(tabID), \(message))")
    }

    func providerPosted(in tabID: Int) -> [String] {
        context.evaluateScript("UMACompanionHarness.providerPostedIn(\(tabID))")?.toArray() as? [String] ?? []
    }

    func dispatch(_ command: String) {
        context.evaluateScript("UMACompanionHarness.dispatch(\(command))")
    }

    func refuseTransitions(to state: String) {
        context.evaluateScript("UMACompanionHarness.refuseTransitionsTo(\"\(state)\")")
    }

    func setNativeAnswers(_ answers: Bool) {
        context.evaluateScript("UMACompanionHarness.setNativeAnswers(\(answers))")
    }

    func dispatchWake(_ requestID: String) {
        context.evaluateScript("""
        UMACompanionHarness.dispatch({ command: "umaClaudeWakeBridge", requestID: "\(requestID)" })
        """)
    }

    /// One script evaluation, so no promise job runs between the two commands.
    func dispatchReadsTogether(_ first: String, _ second: String) {
        context.evaluateScript("""
        UMACompanionHarness.dispatch({ command: "umaClaudeAutomaticRefresh", requestID: "\(first)" });
        UMACompanionHarness.dispatch({ command: "umaClaudeAutomaticRefresh", requestID: "\(second)" });
        """)
    }

    func dispatchRead(_ requestID: String, placement: String?) {
        let placementField = placement.map { ", placement: \"\($0)\"" } ?? ""
        context.evaluateScript("""
        UMACompanionHarness.dispatch({
          command: "umaClaudeAutomaticRefresh", requestID: "\(requestID)"\(placementField)
        })
        """)
    }

    /// Advances in one-second steps so promise jobs started by one timer run
    /// before the next timer is due.
    func advance(milliseconds: Int) {
        var remaining = milliseconds
        while remaining > 0 {
            let step = min(remaining, 1_000)
            context.evaluateScript("UMACompanionHarness.advance(\(step))")
            remaining -= step
        }
    }

    func disconnectNewestPort() {
        context.evaluateScript("UMACompanionHarness.disconnectNewestPort()")
    }

    func connectProvider(tabID: Int, url: String = "https://claude.ai/new") {
        context.evaluateScript("UMACompanionHarness.connectProvider(\(tabID), \"\(url)\")")
    }

    func signInPage(tabID: Int, url: String = "https://claude.ai/login?returnTo=%2Fnew%3F") {
        context.evaluateScript("UMACompanionHarness.signInPage(\(tabID), \"\(url)\")")
    }

    func signedInPage(tabID: Int, url: String) {
        context.evaluateScript("UMACompanionHarness.signedInPage(\(tabID), \"\(url)\")")
    }

    /// Without a URL the tab is on a site AUV has no access to.
    func pageLoaded(tabID: Int, url: String? = nil) {
        context.evaluateScript("UMACompanionHarness.pageLoaded(\(tabID), \(url.map { "\"\($0)\"" } ?? "undefined"))")
    }

    func dispatchRead(_ requestID: String, provider: String) {
        context.evaluateScript("""
        UMACompanionHarness.dispatch({
          command: "umaClaudeAutomaticRefresh", requestID: "\(requestID)", provider: "\(provider)"
        })
        """)
    }

    /// Each terminal packet sent to the native side, as JSON objects.
    var terminals: [[String: Any]] {
        context.evaluateScript("UMACompanionHarness.terminals()")?.toArray() as? [[String: Any]] ?? []
    }

    var createdURLs: [String] {
        context.evaluateScript("UMACompanionHarness.createdURLs()")?.toArray() as? [String] ?? []
    }

    func denyOrigin(_ origin: String) {
        context.evaluateScript("UMACompanionHarness.denyOrigin(\"\(origin)\")")
    }

    func providerSend(_ message: String) {
        context.evaluateScript("UMACompanionHarness.providerSend(\(message))")
    }

    func providerSendCorrelated(type: String, requestID: String) {
        providerSend("""
        { type: "\(type)", requestID: "\(requestID)", runtimeGenerationID: UMA_BROWSER_CONFIG.runtimeGenerationID }
        """)
    }

    func providerSendProgress(_ step: String, requestID: String) {
        providerSend("""
        { type: "umaClaudeProviderProgressV2", step: "\(step)", requestID: "\(requestID)", runtimeGenerationID: UMA_BROWSER_CONFIG.runtimeGenerationID }
        """)
    }

    var providerPosted: [String] {
        context.evaluateScript("UMACompanionHarness.providerPosted()")?.toArray() as? [String] ?? []
    }

    func providerClearPosted() {
        context.evaluateScript("UMACompanionHarness.providerClearPosted()")
    }

    func suspendTimers(_ suspended: Bool) {
        context.evaluateScript("UMACompanionHarness.suspendTimers(\(suspended))")
    }

    func clearLog() {
        context.evaluateScript("UMACompanionHarness.clearLog()")
    }
}

/// Gemini reads share the companion's lifecycle, receipt and cleanup with
/// Claude; only the page, its extractor and the observation field differ.
@Suite("Gemini reads through the shared Safari companion")
struct GeminiCompanionReadTests {
    private static let read = "44444444-4444-4444-8444-444444444444"
    private static let claudeRead = "55555555-5555-4555-8555-555555555555"
    private static let nonce = "uma-v2-\(String(repeating: "a", count: 43))"
    private static let geminiPage = "https://gemini.google.com/usage"
    private static let observation = """
    { buckets: [{ bucketID: "weekly", period: "weekly", usedPercentage: 4, resetAt: null }],
      planLabel: "pro", observedAt: new Date().toISOString(),
      extractorSchemaVersion: 1, sourceLayoutVersion: 1 }
    """

    private func provePage(_ page: CompanionPage, tabID: Int, url: String) {
        page.connectProvider(tabID: tabID, url: url)
        page.providerSend("""
        { type: "umaClaudeProviderDocumentDiscoveredV2", ownershipNonce: "\(Self.nonce)" }
        """)
    }

    @Test("A Gemini read opens the Gemini Usage page and returns its observation in its own field")
    func geminiReadCompletes() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.dispatchRead(Self.read, provider: "gemini")
        #expect(page.log.contains("tabs.create background"))
        #expect(page.createdURLs.last?.hasPrefix("https://gemini.google.com/usage#uma_ot=") == true)

        provePage(page, tabID: 71, url: Self.geminiPage)
        #expect(page.providerPosted.contains("umaClaudeProviderOwnershipAcceptedV2"))
        page.providerSendCorrelated(type: "umaClaudeProviderReadyV2", requestID: Self.read)
        #expect(page.providerPosted.contains("umaClaudeExtractProviderUsageV2"))
        page.providerSend("""
        { type: "umaClaudeProviderResultV2", status: "success", requestID: "\(Self.read)",
          runtimeGenerationID: UMA_BROWSER_CONFIG.runtimeGenerationID, observation: \(Self.observation) }
        """)

        #expect(page.log.contains("tabs.remove 71"))
        #expect(page.log.contains("receipt-removed COMPLETE"))
        let terminal = try #require(page.terminals.last)
        #expect(terminal["status"] as? String == "refreshCompleted")
        #expect(terminal["sourceID"] as? String == "claude-browser-usage")
        #expect(terminal["observation"] is NSNull)
        let gemini = try #require(terminal["geminiObservation"] as? [String: Any])
        #expect(gemini["kind"] as? String == "geminiUsageObservation")
        #expect(gemini["sourceID"] as? String == "gemini-browser-usage")
        #expect(gemini["schemaVersion"] as? Int == 1)
        #expect(gemini["requestID"] as? String == Self.read)
    }

    @Test("A Grok or Jimeng read opens its own page and returns its observation in its own field", arguments: [
        ("grok", "https://grok.com/dashboard/usage",
         #"[{ bucketID: "monthly", period: "monthly", usedPercentage: 42.4, resetAt: null }]"#),
        ("jimeng", "https://jimeng.jianying.com/ai-tool/home", #"[{ bucketID: "available", remainingCredits: 12000 }]"#),
    ])
    func pageReadCompletes(provider: String, url: String, buckets: String) throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.dispatchRead(Self.read, provider: provider)
        #expect(page.createdURLs.last?.hasPrefix("\(url)#uma_ot=") == true)
        // Another agent's page in the same tab is not taken for it.
        provePage(page, tabID: 71, url: Self.geminiPage)
        #expect(!page.providerPosted.contains("umaClaudeProviderOwnershipAcceptedV2"))

        provePage(page, tabID: 71, url: url)
        #expect(page.providerPosted.contains("umaClaudeProviderOwnershipAcceptedV2"))
        page.providerSendCorrelated(type: "umaClaudeProviderReadyV2", requestID: Self.read)
        page.providerSend("""
        { type: "umaClaudeProviderResultV2", status: "success", requestID: "\(Self.read)",
          runtimeGenerationID: UMA_BROWSER_CONFIG.runtimeGenerationID,
          observation: { buckets: \(buckets), planLabel: null, observedAt: new Date().toISOString(),
            extractorSchemaVersion: 1, sourceLayoutVersion: 1 } }
        """)
        #expect(page.log.contains("tabs.remove 71"))
        // What the page sent is what the native side's strict decoder takes.
        let terminal = try #require(page.terminals.last)
        let packet = try ClaudeBrowserTerminalPacketDecoder.decode(JSONSerialization.data(withJSONObject: terminal))
        #expect(packet.status == .refreshCompleted)
        #expect(packet.observedProvider?.rawValue == provider)
    }

    @Test("A Claude page cannot take ownership of a Gemini read, even from its tab")
    func otherProvidersPageIsRefused() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.dispatchRead(Self.read, provider: "gemini")
        provePage(page, tabID: 71, url: "https://claude.ai/new")
        #expect(!page.providerPosted.contains("umaClaudeProviderOwnershipAcceptedV2"))
    }

    @Test("A Claude read's terminal packet keeps exactly its old keys")
    func claudeTerminalIsUnchanged() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.denyOrigin("https://claude.ai/new*")
        page.dispatchRead(Self.claudeRead, placement: nil)
        let terminal = try #require(page.terminals.last)
        #expect(terminal["status"] as? String == "permissionRequired")
        #expect(terminal["geminiObservation"] == nil)
        #expect(Set(terminal.keys) == [
            "kind", "schemaVersion", "sourceID", "browserFamily", "requestID", "targetRequestID",
            "runtimeGenerationID", "status", "occurredAt", "observation", "providerFailureReason",
        ])
    }

    @Test("Without gemini.google.com access a Gemini read asks for it, and Claude still reads")
    func geminiSiteAccessIsItsOwn() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.denyOrigin("https://gemini.google.com/usage*")
        page.dispatchRead(Self.read, provider: "gemini")
        let terminal = try #require(page.terminals.last)
        #expect(terminal["status"] as? String == "permissionRequired")
        #expect(!page.log.contains("tabs.create background"))

        page.dispatchRead(Self.claudeRead, placement: nil)
        #expect(page.log.contains("tabs.create background"))
        #expect(page.createdURLs.last?.hasPrefix("https://claude.ai/new") == true)
    }

    @Test("A companion packaged without Gemini refuses a Gemini read at once")
    func unpackagedProviderIsRefused() throws {
        let page = try CompanionPage()
        page.dispatchRead(Self.read, provider: "gemini")
        #expect(page.log.contains("automation usageUnavailable"))
        #expect(!page.log.contains("tabs.create background"))
    }

    @Test("A provider the companion does not know is not a read command")
    func unknownProviderIsIgnored() throws {
        let page = try CompanionPage(packagedWithGemini: true)
        page.clearLog()
        page.dispatchRead(Self.read, provider: "openai")
        #expect(!page.log.contains { $0.hasPrefix("automation ") })
        #expect(!page.log.contains("tabs.create background"))
    }
}
