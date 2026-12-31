import AppKit
import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import Foundation
import OSLog

struct SafariExtensionAnswer: Equatable, Sendable {
    let state: ClaudeSafariExtensionState
    let settingsShown: Bool
}

actor ClaudeSafariHostClientAdapter {
    /// The Host owns two explicit ten-second verification phases. This outer
    /// deadline bounds the complete transaction and mailbox delivery only;
    /// acknowledgements, not elapsed time, synchronize phase progress.
    static let verificationTransactionDeadline: Duration = .seconds(23)
    /// How long a read waits for each read ahead of it to finish. It is
    /// longer than the Host's whole provider operation, so a read that ends
    /// normally always lets the waiting one start.
    static let crossProviderWaitDeadline: Duration = .seconds(45)

    /// The whole wait: one deadline for the read now running and one for
    /// each read queued ahead. Claude's read can still go ahead of another
    /// provider's, so theirs allow one more.
    static func waitDeadline(queuedAhead: Int, provider: BrowserUsageProvider) -> Duration {
        crossProviderWaitDeadline * (1 + queuedAhead + (provider == .claude ? 0 : 1))
    }
    /// How long a Gemini read that waited for Claude's check leaves Claude's
    /// own read to start first.
    static let readAfterCheckGrace: Duration = .milliseconds(250)

    /// The way to the chosen browser's helper; `use(_:)` changes it.
    private var connection: BrowserBridgeConnection
    private let safariConnection: BrowserBridgeConnection
    private var client: ClaudeSafariHostIPCClient { connection.client }
    private var generation: String { connection.generation }
    private var listener: ClaudeSafariHostIPCResponseListener?
    private var consumer: ClaudeBrowserOrderedConsumer?
    private var geminiConsumer: SafariBridgeOrderedConsumer<GeminiBrowserInboundEvent>?
    private var workbuddyConsumer: SafariBridgeOrderedConsumer<WorkBuddyBrowserInboundEvent>?
    private var libtvConsumer: SafariBridgeOrderedConsumer<LibTVBrowserInboundEvent>?
    /// Grok's and Jimeng's listeners, each knowing its own observation.
    private var pageListeners: [BrowserUsageProvider: PageListener] = [:]
    private struct PageListener {
        let receive: (isolated ClaudeSafariHostClientAdapter, ClaudeSafariHostIPCResponse) -> Void
        let fail: (ClaudeBrowserAutomaticDispatchResult) -> Void
    }
    private var isListening: Bool {
        consumer != nil || geminiConsumer != nil || workbuddyConsumer != nil || libtvConsumer != nil
            || !pageListeners.isEmpty
    }
    /// The provider of each read in flight. Claude is every read without one.
    private var workProviders: [String: BrowserUsageProvider] = [:]
    private var readQueue = SafariBridgeReadQueue()
    /// Claude's checks that are past their wait but not yet answered for:
    /// other reads hold back from the moment a check claims the Bridge.
    private var checksStarting = 0
    /// Which read went when, by provider only; never page content.
    private static let log = Logger(subsystem: "com.silkrd.uma", category: "bridge-queue")
    private var idleWaiters: [UUID: CheckedContinuation<Bool, Never>] = [:]
    private var waiters: [String: CheckedContinuation<ClaudeSafariHostVerificationTrace, Never>] = [:]
    private var extensionWaiters: [String: CheckedContinuation<SafariExtensionAnswer?, Never>] = [:]
    private var acceptedResponseIDs: Set<String> = []
    private var acceptedResponseIDOrder: [String] = []
    private var controlRequestIDs: Set<String> = []
    private var controlRequestIDOrder: [String] = []
    private var activeWorkRequestIDs: Set<String> = []
    /// The app that was in front when a read opened a browser window in the Dock,
    /// so it can be brought back if the browser took the front while reading.
    private var focusReturnTargets: [String: pid_t] = [:]
    /// Decides where each read's page opens, from how the last ones ended.
    private var placementPolicy = ClaudeSafariReadPlacementPolicy()

    init?(
        bundle: Bundle = .main,
        browser: UsageBrowser = .current,
        chromeConnection: @escaping @Sendable () -> BrowserBridgeConnection = { .chrome() },
        safariWindowVisibility: @escaping @Sendable () -> Bool? = {
            SafariWindowVisibility.hasWindowOnCurrentDesktop()
        }
    ) {
        guard let context = ClaudeBrowserRuntimeContext.current(bundle: bundle),
              let endpoint = try? ClaudeSafariHostIPCEndpoint.appGroup(
                identifier: context.appGroupIdentifier
              )
        else { return nil }
        let hostApplicationIdentifier = context.identity.containingApplicationIdentifier
        self.init(
            safari: BrowserBridgeConnection(
                browser: .safari,
                client: ClaudeSafariHostIPCClient(endpoint: endpoint),
                generation: context.runtimeGenerationID,
                ready: {
                    await ClaudeSafariBridgeProcess.wake(bundleIdentifier: hostApplicationIdentifier)
                        ? .ready : .hostUnavailable
                },
                hasWindowOnCurrentDesktop: safariWindowVisibility
            ),
            chrome: chromeConnection,
            browser: browser
        )
    }

    init(
        safari: BrowserBridgeConnection,
        chrome: @escaping @Sendable () -> BrowserBridgeConnection,
        browser: UsageBrowser
    ) {
        safariConnection = safari
        chromeConnection = chrome
        connection = browser == .chrome ? chrome() : safari
    }

    private let chromeConnection: @Sendable () -> BrowserBridgeConnection

    /// Reads go through this browser from here on. Reads under way in the
    /// other one end here, and its tab is closed by its own extension.
    func use(_ browser: UsageBrowser) {
        guard browser != connection.browser else { return }
        listener?.stop()
        listener = nil
        for provider in Set(workProviders.values) {
            switch provider {
            case .claude: consumer?.submit(.dispatchFailure(.browserUnavailable))
            case .gemini: geminiConsumer?.submit(.dispatchFailure(.browserUnavailable))
            case .workbuddy: workbuddyConsumer?.submit(.dispatchFailure(.browserUnavailable))
            case .libtv: libtvConsumer?.submit(.dispatchFailure(.browserUnavailable))
            case .grok, .jimeng: pageListeners[provider]?.fail(.browserUnavailable)
            }
        }
        letGoOfEverythingInFlight()
        placementPolicy = ClaudeSafariReadPlacementPolicy()
        connection = browser == .chrome ? chromeConnection() : safariConnection
        if isListening { _ = listen() }
    }

    func start(_ handler: @escaping ClaudeBrowserProductionIntegration.MessageHandler) -> Bool {
        consumer = ClaudeBrowserOrderedConsumer(processor: handler)
        return listen()
    }

    /// Gemini reads report to their own handler; Claude's stays as it was.
    func startGemini(_ handler: @escaping @Sendable (GeminiBrowserInboundEvent) async -> Void) -> Bool {
        geminiConsumer = SafariBridgeOrderedConsumer(processor: handler)
        return listen()
    }

    /// WorkBuddy reads report to their own handler too.
    func startWorkBuddy(_ handler: @escaping @Sendable (WorkBuddyBrowserInboundEvent) async -> Void) -> Bool {
        workbuddyConsumer = SafariBridgeOrderedConsumer(processor: handler)
        return listen()
    }

    /// LibTV reads report to their own handler too.
    func startLibTV(_ handler: @escaping @Sendable (LibTVBrowserInboundEvent) async -> Void) -> Bool {
        libtvConsumer = SafariBridgeOrderedConsumer(processor: handler)
        return listen()
    }

    /// Grok and Jimeng reads report to their own handlers too.
    func startPage<Observation: WebPageObservation>(
        _: Observation.Type,
        _ handler: @escaping @Sendable (SafariBridgeInboundEvent<BrowserPageEnvelope<Observation>>) async -> Void
    ) -> Bool {
        let consumer = SafariBridgeOrderedConsumer(processor: handler)
        pageListeners[Observation.provider] = PageListener(
            receive: { adapter, response in
                adapter.receive(
                    response, for: Observation.provider, observation: Observation.envelope(in: response), consumer: consumer
                )
            },
            fail: { consumer.submit(.dispatchFailure($0)) }
        )
        return listen()
    }

    /// One page's side stops; the other listeners, if any, keep running.
    func stopPage(_ provider: BrowserUsageProvider) {
        pageListeners[provider] = nil
        guard !isListening else {
            forgetWork(of: provider)
            return
        }
        stopAll()
    }

    /// LibTV's side stops; the other listeners, if any, keep running.
    func stopLibTV() {
        libtvConsumer = nil
        guard !isListening else {
            forgetWork(of: .libtv)
            return
        }
        stopAll()
    }

    /// Claude's side stops. The adapter is shared with Gemini and WorkBuddy
    /// reads, so the response listener and the Bridge turn-taking stay up
    /// while either still listens; only Claude's reads and waits are let go.
    func stop() {
        consumer = nil
        guard !isListening else {
            forgetWork(of: .claude)
            resumeVerificationWaiters()
            return
        }
        stopAll()
    }

    /// Gemini's side stops; Claude's listener, if any, keeps running.
    func stopGemini() {
        geminiConsumer = nil
        guard !isListening else {
            forgetWork(of: .gemini)
            return
        }
        stopAll()
    }

    /// WorkBuddy's side stops; the other listeners, if any, keep running.
    func stopWorkBuddy() {
        workbuddyConsumer = nil
        guard !isListening else {
            forgetWork(of: .workbuddy)
            return
        }
        stopAll()
    }

    private func stopAll() {
        listener?.stop()
        listener = nil
        consumer = nil
        geminiConsumer = nil
        workbuddyConsumer = nil
        libtvConsumer = nil
        pageListeners.removeAll()
        letGoOfEverythingInFlight()
    }

    private func letGoOfEverythingInFlight() {
        controlRequestIDs.removeAll()
        controlRequestIDOrder.removeAll()
        activeWorkRequestIDs.removeAll()
        workProviders.removeAll()
        focusReturnTargets.removeAll()
        for waiter in idleWaiters.values { waiter.resume(returning: false) }
        idleWaiters.removeAll()
        readQueue = SafariBridgeReadQueue()
        resumeVerificationWaiters()
    }

    private func resumeVerificationWaiters() {
        let asked = extensionWaiters.values
        extensionWaiters.removeAll()
        for waiter in asked { waiter.resume(returning: nil) }
        let active = waiters.values
        waiters.removeAll()
        for waiter in active {
            waiter.resume(returning: .init(
                verification: .unavailable,
                requestID: nil,
                runtimeGenerationID: generation,
                occurredAt: ISO8601DateFormatter().string(from: Date()),
                reachedStages: [],
                firstFailureReason: .listenerStopped,
                runtimeDescriptor: nil
            ))
        }
    }

    /// Lets go of one provider's reads in flight and waiting, so they no
    /// longer hold the Bridge for the other provider.
    private func forgetWork(of provider: BrowserUsageProvider) {
        for (requestID, owner) in workProviders where owner == provider {
            finishWork(requestID)
        }
        for ticket in readQueue.waiting where ticket.provider == provider {
            abandonWait(ticket.id)
        }
    }

    /// How long the helper may take: Safari can need a moment to find a copy
    /// just installed, and the helper asks it a few times.
    static let extensionQuestionDeadline: Duration = .seconds(50)

    /// What Safari says about AUV's extension, asked by the helper, the only
    /// app Safari answers. Nil when Safari is not the browser in use or the
    /// helper gives no answer.
    func askAboutExtension(showingSettings: Bool = false) async -> SafariExtensionAnswer? {
        guard connection.browser == .safari, listen() else { return nil }
        let asked = connection
        guard await asked.ready() == .ready, connection.browser == .safari else { return nil }
        let request = ClaudeSafariHostIPCRequest(
            runtimeGenerationID: generation,
            operation: showingSettings ? .showExtensionSettings : .extensionState
        )
        return await withCheckedContinuation { continuation in
            extensionWaiters[request.requestID] = continuation
            do { try client.submit(request) }
            catch {
                extensionWaiters.removeValue(forKey: request.requestID)?.resume(returning: nil)
                return
            }
            Task {
                try? await Task.sleep(for: Self.extensionQuestionDeadline)
                self.extensionWaiters.removeValue(forKey: request.requestID)?.resume(returning: nil)
            }
        }
    }

    func verify() async -> ClaudeBrowserCompanionVerification {
        await diagnose().verification
    }

    func diagnose(
        allowSafariLaunch: Bool = false
    ) async -> ClaudeSafariHostVerificationTrace {
        guard listen() else {
            return localFailure(reason: .responseListenerUnavailable)
        }
        // The Host refuses a check while a page is being read, and Claude's
        // sync would then end before it began. A Gemini read is over soon.
        // A helper that reads several sites answers a check at any time.
        for _ in 0..<3 where connection.concurrentReads == 1 && SafariBridgeReadQueue.checkWaits(activeProviders: Array(workProviders.values)) {
            guard await waitForIdleBridge(.claude) else { break }
        }
        // Claimed before anything else can run here, so no read slips in
        // between this check's wait and its request.
        checksStarting += 1
        Self.log.notice("claude check starts, reads active: \(self.workProviders.count, privacy: .public)")
        let request = ClaudeSafariHostIPCRequest(
            runtimeGenerationID: generation,
            operation: .verifyCompanion,
            allowSafariLaunch: allowSafariLaunch
        )
        let initialStages: [ClaudeBrowserCompanionDiagnosticResult.Stage] = [
            .testAppRunning,
            .testRuntimeIdentityVerified,
            .listenerReady,
            .requestCreated,
            .wakeDispatchStarted,
        ]
        let readiness = await connection.ready()
        guard readiness == .ready, request.runtimeGenerationID == generation else {
            checksStarting -= 1
            letWaitingReadInAfterCheck()
            let (reason, verification): (ClaudeBrowserCompanionDiagnosticResult.FirstFailureReason,
                                         ClaudeBrowserCompanionVerification) = switch readiness {
            case .browserUnavailable: (.safariUnavailable, .browserUnavailable)
            case .companionUnavailable: (.extensionUnavailable, .disabled)
            case .hostUnavailable, .ready: (.hostApplicationUnavailable, .unavailable)
            }
            return localFailure(
                requestID: request.requestID,
                stages: initialStages,
                reason: reason,
                verification: verification
            )
        }
        let trace = await withCheckedContinuation { continuation in
            waiters[request.requestID] = continuation
            checksStarting -= 1
            do {
                try client.submit(request)
            }
            catch {
                waiters.removeValue(forKey: request.requestID)?.resume(returning:
                    localFailure(
                        requestID: request.requestID,
                        stages: initialStages,
                        reason: .requestSubmissionFailed
                    )
                )
                return
            }
            Task {
                try? await Task.sleep(for: Self.verificationTransactionDeadline)
                self.expire(request.requestID)
            }
        }
        Self.log.notice("claude check ended")
        letWaitingReadInAfterCheck()
        return trace
    }

    /// Claude's read usually follows its check at once and goes first. A
    /// check that leads to no read must not leave a Gemini read waiting.
    private func letWaitingReadInAfterCheck() {
        guard !readQueue.waiting.isEmpty else { return }
        Task {
            try? await Task.sleep(for: Self.readAfterCheckGrace)
            self.wakeWaitingReads()
        }
    }

    func submit(
        requestID: String,
        oneShot: Bool,
        provider: BrowserUsageProvider = .claude
    ) async -> ClaudeBrowserAutomaticDispatchResult {
        let normalizedRequestID = requestID.lowercased()
        guard UUID(uuidString: normalizedRequestID) != nil, listen() else {
            return .workDispatchFailed
        }
        // Asked again after every wait: a read woken just as Claude's check
        // or read took the Bridge waits its turn again instead of failing.
        var waits = 0
        admission: while true {
            let admission = SafariBridgeReadQueue.admission(
                for: provider,
                activeProviders: Array(workProviders.values),
                claudeCheckInFlight: !waiters.isEmpty || checksStarting > 0,
                concurrentReads: connection.concurrentReads
            )
            Self.log.notice("\(provider.rawValue, privacy: .public) read: \(String(describing: admission), privacy: .public)")
            switch admission {
            case .start: break admission
            case .refuse: return .workDispatchFailed
            case .wait:
                waits += 1
                guard waits <= 4, await waitForIdleBridge(provider) else {
                    Self.log.notice("\(provider.rawValue, privacy: .public) read gave up waiting")
                    return .workDispatchFailed
                }
            }
        }
        guard activeWorkRequestIDs.count < connection.concurrentReads else { return .workDispatchFailed }
        // The Bridge is this read's from here on, before anything can run in
        // between; it is given back if the Host cannot be woken.
        activeWorkRequestIDs.insert(normalizedRequestID)
        workProviders[normalizedRequestID] = provider
        let readiness = await connection.ready()
        // The browser may have been changed meanwhile, which let go of this read.
        guard workProviders[normalizedRequestID] != nil else { return .browserUnavailable }
        guard readiness == .ready else {
            activeWorkRequestIDs.remove(normalizedRequestID)
            workProviders.removeValue(forKey: normalizedRequestID)
            wakeWaitingReads()
            return readiness == .companionUnavailable ? .companionUnavailable : .browserUnavailable
        }
        let operation: ClaudeSafariHostIPCOperation = oneShot ? .accuracySync : .automaticRefresh
        let placement = placementPolicy.placementForNextRead(
            of: provider, hasWindowOnCurrentDesktop: connection.hasWindowOnCurrentDesktop()
        )
        if placement == .temporaryWindow,
           let front = NSWorkspace.shared.frontmostApplication,
           front.bundleIdentifier != connection.browser.bundleIdentifier {
            focusReturnTargets[normalizedRequestID] = front.processIdentifier
        }
        // Register before publishing the request file. The Host may consume and
        // answer immediately on a warm App Group listener; no valid terminal
        // response may arrive before the adapter recognizes its request ID.
        do {
            try client.submit(.init(
                requestID: normalizedRequestID,
                runtimeGenerationID: generation,
                operation: operation,
                allowSafariLaunch: oneShot,
                providerPlacement: placement,
                // Claude is the absent default, so its request is unchanged.
                provider: provider == .claude ? nil : provider
            ))
            return .dispatched
        } catch {
            activeWorkRequestIDs.remove(normalizedRequestID)
            focusReturnTargets.removeValue(forKey: normalizedRequestID)
            workProviders.removeValue(forKey: normalizedRequestID)
            wakeWaitingReads()
            return .workDispatchFailed
        }
    }

    /// Waits, bounded, until the other provider's read has finished.
    private func waitForIdleBridge(_ provider: BrowserUsageProvider) async -> Bool {
        let ticket = SafariBridgeReadQueue.Ticket(id: UUID(), provider: provider)
        guard readQueue.enqueue(ticket) else { return false }
        let limit = Self.waitDeadline(queuedAhead: readQueue.waiting.count - 1, provider: provider)
        let deadline = Task { [weak self] in
            try? await Task.sleep(for: limit)
            await self?.abandonWait(ticket.id)
        }
        let granted = await withCheckedContinuation { continuation in
            idleWaiters[ticket.id] = continuation
        }
        deadline.cancel()
        return granted
    }

    private func abandonWait(_ id: UUID) {
        guard readQueue.remove(id) else { return }
        idleWaiters.removeValue(forKey: id)?.resume(returning: false)
    }

    /// Wakes as many waiting reads as there is room for. Each asks for its place
    /// again itself.
    private func wakeWaitingReads() {
        guard connection.concurrentReads > 1 || (waiters.isEmpty && checksStarting == 0) else { return }
        for _ in 0..<max(0, connection.concurrentReads - activeWorkRequestIDs.count) {
            guard let ticket = readQueue.next() else { return }
            Self.log.notice("\(ticket.provider.rawValue, privacy: .public) read's turn")
            idleWaiters.removeValue(forKey: ticket.id)?.resume(returning: true)
        }
    }

    /// The Safari Bridge says in its answers how many sites it reads at a time.
    /// One that does not say reads one; Chrome's bridge comes inside AUV.
    private func learnConcurrentReads(from response: ClaudeSafariHostIPCResponse) {
        guard connection.browser == .safari, response.runtimeGenerationID == generation,
              let descriptor = response.runtimeDescriptor else { return }
        let reads = min(descriptor.concurrentReads ?? 1, ClaudeSafariHostReadPolicy.maximumConcurrentReads)
        guard reads != connection.concurrentReads else { return }
        Self.log.notice("Safari Bridge reads \(reads, privacy: .public) at a time")
        connection.concurrentReads = reads
        wakeWaitingReads()
    }

    func close(_ requestID: String) async {
        // Once AUV gives up on a read it is no longer in flight here, even if
        // its answer never arrives; otherwise every later read is refused.
        finishWork(requestID.lowercased())
        guard UUID(uuidString: requestID) != nil, listen(), await connection.ready() == .ready else { return }
        let commandID = UUID().uuidString.lowercased()
        rememberControlRequest(commandID)
        do {
            try client.submit(.init(
                requestID: commandID,
                runtimeGenerationID: generation,
                operation: .closeOwnedTab,
                targetRequestID: requestID
            ))
        } catch {
            forgetControlRequest(commandID)
        }
    }

    /// Records how a read ended before it is forgotten, so the next read's
    /// placement can follow it.
    private func finishWork(_ requestID: String, endedWith status: ClaudeBrowserAutomationStatus) {
        if let provider = workProviders[requestID] { placementPolicy.readEnded(status, of: provider) }
        finishWork(requestID)
    }

    @discardableResult
    private func finishWork(_ requestID: String) -> Bool {
        if let provider = workProviders.removeValue(forKey: requestID) {
            Self.log.notice("\(provider.rawValue, privacy: .public) read ended")
        }
        let wasActive = activeWorkRequestIDs.remove(requestID) != nil
        if let target = focusReturnTargets.removeValue(forKey: requestID) {
            Self.returnFocus(to: target, from: connection.browser)
        }
        wakeWaitingReads()
        return wasActive
    }

    /// Brings back the app that was in front before a read's browser window
    /// opened, but only if the browser is in front now: anything the person
    /// switched to in the meantime is left alone.
    private static func returnFocus(to processIdentifier: pid_t, from browser: UsageBrowser) {
        guard NSWorkspace.shared.frontmostApplication?.bundleIdentifier == browser.bundleIdentifier,
              let target = NSRunningApplication(processIdentifier: processIdentifier),
              !target.isTerminated
        else { return }
        target.activate()
    }

    private func listen() -> Bool {
        if listener != nil { return true }
        let next = client.makeResponseListener { [weak self] response in
            Task { await self?.receive(response) }
        }
        do { try next.start(); listener = next; return true }
        catch { return false }
    }

    private func receive(_ response: ClaudeSafariHostIPCResponse) {
        guard response.isStructurallyValid,
              response.browserFamilies.allSatisfy({ $0 == connection.browser.family }) else {
            waiters.removeValue(forKey: response.requestID)?.resume(returning:
                localFailure(
                    requestID: response.requestID,
                    stages: [
                        .testAppRunning, .testRuntimeIdentityVerified,
                        .listenerReady, .requestCreated, .wakeDispatchStarted,
                        .requestSubmitted,
                    ],
                    reason: .invalidHostTerminalResponse,
                    verification: .protocolMismatch
                )
            )
            return
        }
        guard acceptedResponseIDs.insert(response.responseID).inserted else { return }
        learnConcurrentReads(from: response)
        acceptedResponseIDOrder.append(response.responseID)
        if acceptedResponseIDOrder.count > 64 {
            acceptedResponseIDs.remove(acceptedResponseIDOrder.removeFirst())
        }
        if let waiter = extensionWaiters.removeValue(forKey: response.requestID) {
            waiter.resume(returning: response.extensionState.map {
                SafariExtensionAnswer(state: $0, settingsShown: response.settingsShown ?? false)
            })
            return
        }
        if controlRequestIDs.contains(response.requestID) {
            forgetControlRequest(response.requestID)
            return
        }
        if let waiter = waiters.removeValue(forKey: response.requestID) {
            let value: ClaudeBrowserCompanionVerification
            switch (response.outcome, response.failureReason) {
            case (.companionVerified, _): value = .verified
            case (_, .runtimeGenerationMismatch), (_, .protocolMismatch): value = .protocolMismatch
            case (_, .extensionUnavailable): value = .disabled
            case (_, .safariUnavailable): value = .browserUnavailable
            case (_, .timedOut), (_, .nativeResponseUnavailable),
                 (_, .extensionBackgroundNotAcknowledged), (_, .requestInFlight):
                value = .companionStarting
            default: value = .unavailable
            }
            var stages: [ClaudeBrowserCompanionDiagnosticResult.Stage] = [
                .testAppRunning,
                .testRuntimeIdentityVerified,
                .listenerReady,
                .requestCreated,
                .wakeDispatchStarted,
                .requestSubmitted,
            ]
            if let stage = response.verificationStage {
                stages.append(contentsOf: diagnosticStages(through: stage))
            }
            stages.append(.containingAppCallbackReceived)
            if response.runtimeGenerationID == generation {
                stages.append(.callbackValidated)
            }
            let generationMatches = response.runtimeGenerationID == generation
            waiter.resume(returning: .init(
                verification: generationMatches ? value : .protocolMismatch,
                requestID: response.requestID,
                runtimeGenerationID: generation,
                occurredAt: response.occurredAt,
                reachedStages: stages,
                firstFailureReason: generationMatches
                    ? response.failureReason.flatMap {
                        ClaudeBrowserCompanionDiagnosticResult.FirstFailureReason(
                            rawValue: $0.rawValue
                        )
                    }
                    : .runtimeGenerationMismatch,
                runtimeDescriptor: response.runtimeDescriptor
            ))
        } else if activeWorkRequestIDs.contains(response.requestID),
                  let provider = workProviders[response.requestID], provider != .claude {
            switch provider {
            case .claude: break
            case .gemini:
                receive(response, for: provider, observation: response.geminiObservation, consumer: geminiConsumer)
            case .workbuddy:
                receive(response, for: provider, observation: response.workbuddyObservation, consumer: workbuddyConsumer)
            case .libtv:
                receive(response, for: provider, observation: response.libtvObservation, consumer: libtvConsumer)
            case .grok, .jimeng:
                if let listener = pageListeners[provider] {
                    listener.receive(self, response)
                } else {
                    finishWork(response.requestID)
                }
            }
        } else if activeWorkRequestIDs.contains(response.requestID),
                  response.observedRequestIDs.keys.contains(where: { $0 != .claude }) {
            // Another provider's page result can never complete a Claude read.
            finishWork(response.requestID)
            consumer?.submit(.dispatchFailure(.protocolMismatch))
        } else if activeWorkRequestIDs.contains(response.requestID),
                  response.runtimeGenerationID != generation {
            finishWork(response.requestID)
            consumer?.submit(.dispatchFailure(.protocolMismatch))
        } else if activeWorkRequestIDs.contains(response.requestID),
                  response.outcome == .completed,
                  let observation = response.observation,
                  let event = response.automationEvent {
            // A single IPC file establishes causal ordering. The ordered
            // consumer still receives the observation before the terminal
            // cleanup receipt so publication cannot race ahead of the anchor.
            finishWork(response.requestID, endedWith: event.status)
            consumer?.submit(.observation(.success(observation)))
            consumer?.submit(.automation(event))
        } else if activeWorkRequestIDs.contains(response.requestID),
                  let observation = response.observation {
            consumer?.submit(.observation(.success(observation)))
        } else if activeWorkRequestIDs.contains(response.requestID),
                  let event = response.automationEvent {
            finishWork(response.requestID, endedWith: event.status)
            consumer?.submit(.automation(event))
        } else if activeWorkRequestIDs.contains(response.requestID),
                  response.outcome == .failed {
            finishWork(response.requestID)
            let status: ClaudeBrowserAutomationStatus
            switch response.failureReason {
            case .protocolMismatch, .runtimeGenerationMismatch:
                consumer?.submit(.dispatchFailure(.protocolMismatch))
                return
            case .safariUnavailable:
                consumer?.submit(.dispatchFailure(.browserUnavailable))
                return
            case .extensionUnavailable, .dispatchRejected,
                 .dispatchCompletionUnavailable, .nativeResponseUnavailable,
                 .extensionBackgroundNotAcknowledged:
                consumer?.submit(.dispatchFailure(.companionUnavailable))
                return
            default:
                status = .usageUnavailable
            }
            consumer?.submit(.automation(.init(
                requestID: response.requestID,
                status: status,
                occurredAt: response.occurredAt
            )))
        }
    }

    /// Every other provider's counterpart of the Claude routing above, with
    /// the same order: the observation reaches its consumer before the
    /// terminal event.
    private func receive<Envelope: Sendable>(
        _ response: ClaudeSafariHostIPCResponse,
        for provider: BrowserUsageProvider,
        observation: Envelope?,
        consumer: SafariBridgeOrderedConsumer<SafariBridgeInboundEvent<Envelope>>?
    ) {
        let requestID = response.requestID
        guard response.runtimeGenerationID == generation,
              response.observedRequestIDs.keys.allSatisfy({ $0 == provider }) else {
            finishWork(requestID)
            consumer?.submit(.dispatchFailure(.protocolMismatch))
            return
        }
        if response.outcome == .completed, let observation, let event = response.automationEvent {
            finishWork(requestID, endedWith: event.status)
            consumer?.submit(.observation(observation))
            consumer?.submit(.automation(event))
        } else if let event = response.automationEvent {
            finishWork(requestID, endedWith: event.status)
            consumer?.submit(.automation(event))
        } else if response.outcome == .failed {
            finishWork(requestID)
            consumer?.submit(Self.inboundFailure(response))
        }
    }

    private static func inboundFailure<Envelope: Sendable>(
        _ response: ClaudeSafariHostIPCResponse
    ) -> SafariBridgeInboundEvent<Envelope> {
        switch response.failureReason {
        case .protocolMismatch, .runtimeGenerationMismatch:
            return .dispatchFailure(.protocolMismatch)
        case .safariUnavailable:
            return .dispatchFailure(.browserUnavailable)
        case .extensionUnavailable, .dispatchRejected,
             .dispatchCompletionUnavailable, .nativeResponseUnavailable,
             .extensionBackgroundNotAcknowledged:
            return .dispatchFailure(.companionUnavailable)
        default:
            return .automation(.init(
                requestID: response.requestID,
                status: .usageUnavailable,
                occurredAt: response.occurredAt
            ))
        }
    }

    private func expire(_ id: String) {
        waiters.removeValue(forKey: id)?.resume(returning:
            localFailure(
                requestID: id,
                stages: [
                    .testAppRunning, .testRuntimeIdentityVerified,
                    .listenerReady, .requestCreated, .wakeDispatchStarted,
                    .requestSubmitted,
                ],
                reason: .clientTransactionDeadlineExceeded,
                verification: .companionStarting
            )
        )
    }

    private func diagnosticStages(
        through stage: ClaudeSafariHostIPCVerificationStage
    ) -> [ClaudeBrowserCompanionDiagnosticResult.Stage] {
        let hostStages = ClaudeSafariHostIPCVerificationStage.allCases
        guard let terminal = hostStages.firstIndex(of: stage) else { return [] }
        return hostStages[...terminal].flatMap {
            stage -> [ClaudeBrowserCompanionDiagnosticResult.Stage] in
            switch stage {
            case .hostRequestAccepted:
                [.hostRequestAccepted]
            case .wakeDispatchAccepted:
                [.wakeDispatchAccepted]
            case .extensionBackgroundAcknowledged:
                // The signed background publishes this acknowledgement only
                // after connectNative returned a retained Port with both
                // message and disconnect listeners installed. These are
                // causally proven transitions, not elapsed-time inference.
                [
                    .extensionBackgroundAlive,
                    .nativePortOpenRequested,
                    .nativePortOpened,
                    .extensionBackgroundAcknowledged,
                ]
            case .nativeQualificationDispatched:
                [.nativeQualificationDispatched]
            case .nativeHandlerEntered:
                [.nativeHandlerEntered]
            case .nativeRequestDecoded:
                [.nativeRequestDecoded]
            case .runtimeGenerationValidated:
                [.runtimeGenerationValidated]
            case .nativeResponseCreated:
                [.nativeResponseCreated]
            case .nativeResponseSent:
                [.nativeResponseSent]
            case .extensionResponseReceived:
                [.extensionResponseReceived]
            case .nativeQualificationReceived:
                [.nativeQualificationReceived]
            case .companionVerified:
                [.companionVerified]
            }
        }
    }

    private func localFailure(
        requestID: String? = nil,
        stages: [ClaudeBrowserCompanionDiagnosticResult.Stage] = [],
        reason: ClaudeBrowserCompanionDiagnosticResult.FirstFailureReason,
        verification: ClaudeBrowserCompanionVerification = .unavailable
    ) -> ClaudeSafariHostVerificationTrace {
        .init(
            verification: verification,
            requestID: requestID,
            runtimeGenerationID: generation,
            occurredAt: ISO8601DateFormatter().string(from: Date()),
            reachedStages: stages,
            firstFailureReason: reason,
            runtimeDescriptor: nil
        )
    }

    private func rememberControlRequest(_ id: String) {
        controlRequestIDs.insert(id)
        controlRequestIDOrder.append(id)
        if controlRequestIDOrder.count > 64 {
            controlRequestIDs.remove(controlRequestIDOrder.removeFirst())
        }
    }

    private func forgetControlRequest(_ id: String) {
        controlRequestIDs.remove(id)
        controlRequestIDOrder.removeAll { $0 == id }
    }

}

struct ClaudeSafariHostVerificationTrace: Equatable, Sendable {
    let verification: ClaudeBrowserCompanionVerification
    let requestID: String?
    let runtimeGenerationID: String
    let occurredAt: String
    let reachedStages: [ClaudeBrowserCompanionDiagnosticResult.Stage]
    let firstFailureReason: ClaudeBrowserCompanionDiagnosticResult.FirstFailureReason?
    let runtimeDescriptor: ClaudeSafariHostIPCRuntimeDescriptor?
}
