import ClaudeBrowserBridgeProtocol
import ClaudeBrowserNativeHostCore
import ClaudeSafariHostIPC
import Foundation

/// The bridge between AUV's requests and one Chrome extension, without the
/// pipes, the clock or the mailbox: those are handed in, so every path can be
/// tested. It speaks to AUV exactly as the Safari Bridge does. Everything here
/// runs on one serial queue, chosen by the caller.
///
/// It passes on only what the shared decoders accept: usage figures, or a
/// content-free status.
public final class ChromeBridgeSession {
    public typealias Cancel = () -> Void

    public struct Output {
        /// One message for the extension.
        public var toExtension: (Data) -> Void
        /// One answer for AUV.
        public var toAUV: (ClaudeSafariHostIPCResponse) -> Void
        /// The extension is the release this AUV carries: take AUV's requests.
        public var extensionAccepted: () -> Void
        public var extensionSeen: (_ version: String) -> Void
        /// A content-free line about a read, for diagnostics.
        public var trace: (String) -> Void
        public var after: (_ seconds: TimeInterval, _ run: @escaping () -> Void) -> Cancel
        public var installedExtensionVersion: () -> String?

        public init(
            toExtension: @escaping (Data) -> Void,
            toAUV: @escaping (ClaudeSafariHostIPCResponse) -> Void,
            extensionAccepted: @escaping () -> Void,
            extensionSeen: @escaping (String) -> Void,
            trace: @escaping (String) -> Void,
            after: @escaping (TimeInterval, @escaping () -> Void) -> Cancel,
            installedExtensionVersion: @escaping () -> String?
        ) {
            self.toExtension = toExtension
            self.toAUV = toAUV
            self.extensionAccepted = extensionAccepted
            self.extensionSeen = extensionSeen
            self.trace = trace
            self.after = after
            self.installedExtensionVersion = installedExtensionVersion
        }
    }

    static let checkLimit: TimeInterval = 8
    /// Longer than the extension's own 30 seconds, so its answer comes first.
    static let readLimit: TimeInterval = 35
    static let closeLimit: TimeInterval = 5

    private struct Operation {
        let request: ClaudeSafariHostIPCRequest
        let cancelTimer: Cancel
    }

    private let source: ChromeBridgeContract.Source
    private let output: Output
    private var companionVersion: String?
    private var accepted = false
    /// What the extension was last told, for its icon.
    private var toldInUse: Bool?
    /// Reads and checks on their way, by request ID. Reads are of different
    /// sites, and no more of them than the extension takes at a time.
    private var active: [String: Operation] = [:]
    /// Close commands on their way, by their own request ID, and the site of
    /// the read each one ends, if it was still under way.
    private var closing: [String: Operation] = [:]
    private var closingProviders: [String: BrowserUsageProvider] = [:]
    /// Reads that arrive while the tab whose place they take is still being
    /// closed wait for that.
    private var waiting: [ClaudeSafariHostIPCRequest] = []

    public init(source: ChromeBridgeContract.Source = .folder, output: Output) {
        self.source = source
        self.output = output
    }

    public var isIdle: Bool { active.isEmpty && closing.isEmpty && waiting.isEmpty }

    /// Whether AUV reads through this extension now. The extension shows it by
    /// the colour of its icon, and is told only when it changes.
    public func note(inUse: Bool) {
        guard accepted, inUse != toldInUse else { return }
        toldInUse = inUse
        send(["kind": "auvCompanionUse", "schemaVersion": 1, "inUse": inUse])
    }

    // MARK: From AUV

    public func receive(_ request: ClaudeSafariHostIPCRequest) {
        guard request.runtimeGenerationID == ChromeBridgeContract.runtimeGenerationID else {
            fail(request, .runtimeGenerationMismatch)
            return
        }
        switch request.operation {
        case .closeOwnedTab:
            close(request)
        case .verifyCompanion:
            if active.values.contains(where: { $0.request.operation == .verifyCompanion }) {
                fail(request, .requestInFlight)
            } else {
                begin(request)
            }
        case .accuracySync, .automaticRefresh:
            let provider = request.readProvider
            let reading = activeReads + waiting.map(\.readProvider)
            if reading.contains(provider) || reading.count >= ChromeBridgeContract.maximumConcurrentReads {
                fail(request, .requestInFlight)
            } else if hasRoom(for: provider) {
                begin(request)
            } else {
                waiting.append(request)
            }
        // Questions about Safari's extension; Chrome's reports by itself.
        case .extensionState, .showExtensionSettings:
            fail(request, .invalidRequest)
        }
    }

    private var activeReads: [BrowserUsageProvider] {
        active.values.filter { $0.request.operation != .verifyCompanion }.map(\.request.readProvider)
    }
    /// The extension keeps a read's place until that read's tab is closed.
    private func hasRoom(for provider: BrowserUsageProvider) -> Bool {
        !closingProviders.values.contains(provider)
            && activeReads.count + closingProviders.count < ChromeBridgeContract.maximumConcurrentReads
    }

    private func begin(_ request: ClaudeSafariHostIPCRequest) {
        switch request.operation {
        case .verifyCompanion:
            start(request, limit: Self.checkLimit) { [weak self] in
                self?.finish(request.requestID, failure: .extensionBackgroundNotAcknowledged)
            }
            command(ClaudeBrowserBridgeContract.runtimeQualificationMessageName, request.requestID)
        case .accuracySync, .automaticRefresh:
            start(request, limit: Self.readLimit) { [weak self] in
                guard let self else { return }
                self.command(
                    ClaudeBrowserBridgeContract.closeOwnedTabMessageName, UUID().uuidString.lowercased(),
                    ["targetRequestID": request.requestID]
                )
                self.finish(request.requestID, failure: .providerOperationTimedOut)
            }
            command(ClaudeBrowserBridgeContract.automaticRefreshMessageName, request.requestID, [
                "provider": request.readProvider.rawValue,
                "placement": request.providerPlacement == .temporaryWindow ? "temporaryWindow" : "backgroundTab",
            ])
        case .closeOwnedTab, .extensionState, .showExtensionSettings:
            break
        }
    }

    private func close(_ request: ClaudeSafariHostIPCRequest) {
        guard let target = request.targetRequestID else { return }
        waiting.removeAll { $0.requestID == target }
        // AUV has already let go of the read it closes; it needs no answer.
        if let read = active.removeValue(forKey: target) {
            read.cancelTimer()
            closingProviders[request.requestID] = read.request.readProvider
        }
        closing[request.requestID] = Operation(request: request, cancelTimer: output.after(Self.closeLimit) { [weak self] in
            self?.finishClosing(request.requestID) { self?.fail($0, .timedOut) }
        })
        command(ClaudeBrowserBridgeContract.closeOwnedTabMessageName, request.requestID, ["targetRequestID": target])
    }

    // MARK: From the extension

    public func receive(fromExtension data: Data) {
        guard let message = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let kind = message["kind"] as? String else { return }
        switch kind {
        case "auvCompanionHello":
            hello(message)
        case "auvCompanionReady":
            ready(message)
        case "auvCompanionPing":
            guard let ping = message["pingID"] as? String, UUID(uuidString: ping) != nil else { return }
            send(["kind": "auvCompanionPong", "schemaVersion": 1, "pingID": ping])
            reloadIfOutdated()
        case "umaCompanionPageTraceV1":
            if let trace = message["trace"] as? String, let clean = Self.cleanTrace(trace) { output.trace(clean) }
        case AUVSignedInSignal.messageKind:
            if let provider = AUVSignedInSignal.provider(from: message) { AUVSignedInSignal.post(provider) }
        case ClaudeBrowserBridgeContract.terminalMessageKind:
            if let packet = try? ClaudeBrowserTerminalPacketDecoder.decode(data) { finish(packet) }
        case ClaudeBrowserBridgeContract.automationMessageKind:
            // `refreshStarted` only says a read began; any other ends it.
            if let event = try? ClaudeBrowserAutomationEventDecoder.decode(data),
               event.browserFamily == .chromium, event.status != .refreshStarted,
               let request = active[event.requestID.lowercased()]?.request, request.operation != .verifyCompanion {
                finish(request, status: event.status, reason: nil)
            }
        default:
            break
        }
    }

    /// The pipe to Chrome is gone: Chrome quit, or the extension was turned
    /// off or reloaded.
    public func extensionLeft() {
        for id in active.keys.sorted() { finish(id, failure: .extensionUnavailable) }
        for request in waiting { fail(request, .extensionUnavailable) }
        waiting.removeAll()
    }

    private func hello(_ message: [String: Any]) {
        guard let version = message["companionVersion"] as? String, version.utf8.count <= 32,
              version.allSatisfy({ $0.isNumber || $0 == "." }) else { return }
        companionVersion = version
        output.extensionSeen(version)
        guard ChromeBridgeContract.accepts(version: version, from: source),
              message["runtimeGenerationID"] as? String == ChromeBridgeContract.runtimeGenerationID
        else {
            reloadIfOutdated()
            return
        }
        guard !accepted else { return }
        accepted = true
        output.extensionAccepted()
    }

    /// AUV has put its release into the extension's folder and Chrome still
    /// runs another one: have it load the folder again. A copy from the store is
    /// asked to have Chrome look for its update there.
    private func reloadIfOutdated() {
        guard let companionVersion, !ChromeBridgeContract.accepts(version: companionVersion, from: source),
              source == .store || output.installedExtensionVersion() == ChromeBridgeContract.companionVersion
        else { return }
        command("umaClaudeReloadCompanion", UUID().uuidString.lowercased())
    }

    private func ready(_ message: [String: Any]) {
        guard let requestID = message["requestID"] as? String,
              let request = active[requestID]?.request, request.operation == .verifyCompanion,
              let version = message["companionVersion"] as? String,
              ChromeBridgeContract.accepts(version: version, from: source),
              message["runtimeGenerationID"] as? String == ChromeBridgeContract.runtimeGenerationID
        else { return }
        finish(.init(
            requestID: request.requestID,
            runtimeGenerationID: request.runtimeGenerationID,
            outcome: .companionVerified,
            verificationStage: .companionVerified,
            runtimeDescriptor: Self.descriptor
        ))
    }

    private func finish(_ packet: ClaudeBrowserTerminalPacket) {
        guard packet.browserFamily == .chromium,
              packet.runtimeGenerationID == ChromeBridgeContract.runtimeGenerationID else { return }
        let requestID = packet.requestID.lowercased()
        if packet.targetRequestID != nil {
            finishClosing(requestID) { request in
                self.output.toAUV(.init(
                    requestID: request.requestID, runtimeGenerationID: request.runtimeGenerationID,
                    outcome: .automation, automationEvent: Self.event(requestID, packet.status, packet.occurredAt),
                    runtimeDescriptor: Self.descriptor
                ))
            }
            return
        }
        guard let request = active[requestID]?.request, request.operation != .verifyCompanion else { return }
        guard packet.status == .refreshCompleted else {
            finish(request, status: packet.status, reason: packet.providerFailureReason)
            return
        }
        let response = ClaudeSafariHostIPCResponse(
            requestID: requestID, runtimeGenerationID: request.runtimeGenerationID, outcome: .completed,
            observation: packet.observation, geminiObservation: packet.geminiObservation,
            workbuddyObservation: packet.workbuddyObservation, libtvObservation: packet.libtvObservation,
            grokObservation: packet.grokObservation, jimengObservation: packet.jimengObservation,
            automationEvent: Self.event(requestID, .refreshCompleted, packet.occurredAt),
            runtimeDescriptor: Self.descriptor
        )
        // The figures must be those of the page AUV asked for.
        guard Set(response.observedRequestIDs.keys) == [request.readProvider] else {
            finish(requestID, failure: .protocolMismatch)
            return
        }
        finish(response)
    }

    // MARK: Ending an operation

    private func start(_ request: ClaudeSafariHostIPCRequest, limit: TimeInterval, expired: @escaping () -> Void) {
        active[request.requestID] = Operation(request: request, cancelTimer: output.after(limit, expired))
    }

    private func finish(_ response: ClaudeSafariHostIPCResponse) {
        active.removeValue(forKey: response.requestID)?.cancelTimer()
        output.toAUV(response)
    }
    private func finish(
        _ request: ClaudeSafariHostIPCRequest, status: ClaudeBrowserAutomationStatus,
        reason: ClaudeBrowserProviderFailureReason?
    ) {
        finish(.init(
            requestID: request.requestID, runtimeGenerationID: request.runtimeGenerationID, outcome: .automation,
            automationEvent: Self.event(request.requestID, status, Self.now()), providerFailureReason: reason,
            runtimeDescriptor: Self.descriptor
        ))
    }
    private func finish(_ requestID: String, failure: ClaudeSafariHostIPCFailureReason) {
        guard let operation = active.removeValue(forKey: requestID) else { return }
        operation.cancelTimer()
        fail(operation.request, failure)
    }
    private func finishClosing(_ id: String, answer: (ClaudeSafariHostIPCRequest) -> Void) {
        guard let operation = closing.removeValue(forKey: id) else { return }
        closingProviders.removeValue(forKey: id)
        operation.cancelTimer()
        answer(operation.request)
        while let index = waiting.firstIndex(where: { hasRoom(for: $0.readProvider) }) { begin(waiting.remove(at: index)) }
    }
    private func fail(_ request: ClaudeSafariHostIPCRequest, _ reason: ClaudeSafariHostIPCFailureReason) {
        output.toAUV(.init(
            requestID: request.requestID, runtimeGenerationID: request.runtimeGenerationID,
            outcome: .failed, failureReason: reason
        ))
    }

    // MARK: Messages

    private func command(_ name: String, _ requestID: String, _ more: [String: String] = [:]) {
        var message: [String: Any] = [
            "kind": "auvCompanionCommand", "schemaVersion": 1, "command": name, "requestID": requestID,
        ]
        more.forEach { message[$0.key] = $0.value }
        send(message)
    }
    private func send(_ message: [String: Any]) {
        guard let data = try? JSONSerialization.data(withJSONObject: message, options: .sortedKeys) else { return }
        output.toExtension(data)
    }

    private static func event(
        _ requestID: String, _ status: ClaudeBrowserAutomationStatus, _ occurredAt: String
    ) -> ClaudeBrowserAutomationEvent {
        .init(requestID: requestID, status: status, occurredAt: occurredAt, browserFamily: .chromium)
    }
    private static func now() -> String { ISO8601DateFormatter().string(from: Date()) }

    static let descriptor = ClaudeSafariHostIPCRuntimeDescriptor(
        hostApplicationIdentifier: ChromeBridgeContract.hostApplicationIdentifier,
        extensionIdentifier: ChromeBridgeContract.extensionIdentifier,
        teamIdentifier: ClaudeBrowserBridgeContract.expectedTeamIdentifier,
        hostVersion: ChromeBridgeContract.companionVersion,
        hostBuild: ChromeBridgeContract.hostBuild,
        runtimeGenerationID: ChromeBridgeContract.runtimeGenerationID,
        bridgeProtocolVersion: ClaudeBrowserBridgeContract.schemaVersion
    )

    /// Step names, times and one status; anything else is not written down.
    static func cleanTrace(_ raw: String) -> String? {
        guard raw.utf8.count <= 800,
              raw.unicodeScalars.allSatisfy({ $0.isASCII && (CharacterSet.alphanumerics.contains($0) || " =,+-".unicodeScalars.contains($0)) })
        else { return nil }
        return raw
    }
}

/// Splits Chrome's stream into messages: four bytes of length, then the JSON.
public struct ChromeMessageStream {
    private var buffer = Data()

    public init() {}

    /// The complete messages now available, or nil if the stream is not one
    /// this bridge can follow and must be given up.
    public mutating func append(_ data: Data) -> [Data]? {
        buffer.append(data)
        var messages: [Data] = []
        while buffer.count >= ClaudeBrowserNativeMessagingFrame.headerByteCount {
            let length = buffer.prefix(4).reversed().reduce(0) { $0 << 8 | Int($1) }
            guard length > 0, length <= ClaudeBrowserBridgeContract.maximumMessageBytes else { return nil }
            guard buffer.count >= 4 + length else { break }
            messages.append(Data(buffer.dropFirst(4).prefix(length)))
            buffer = Data(buffer.dropFirst(4 + length))
        }
        return messages
    }
}
