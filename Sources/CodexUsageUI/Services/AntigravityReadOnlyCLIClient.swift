import Darwin
import Foundation
import Security

struct AntigravityCLIInvocation: Equatable, Sendable {
    let executableURL: URL
    let arguments: [String]
    let workingDirectoryURL: URL
    let environment: [String: String]
    let timeout: TimeInterval
    let hardTimeout: TimeInterval
    let stdoutLimit: Int
    let stderrLimit: Int
}

struct AntigravityCLIProcessResult: Equatable, Sendable {
    let stdout: Data
    let stderr: Data
    let terminationStatus: Int32
}

struct AntigravityExecutableIdentity: Equatable, Sendable {
    let canonicalURL: URL
    /// The Team ID of a valid code signature on the file, or nil when the
    /// file is unsigned or its signature does not verify.
    let signingTeamIdentifier: String?
    let architecture: String
    let ownerUID: uid_t
    let mode: mode_t
}

enum AntigravityCLIClientError: Error, Equatable, Sendable {
    case notInstalled
    case untrustedExecutable
    case unsupportedVersion
    case loginRequired
    case timedOut
    case cancelled
    case outputTooLarge
    case processExited
    case malformedOutput
    case unsupportedSchema
    case invalidOperationalEnvelope
    case invalidBucket
    case duplicateBucketIdentity
    case noValidQuota
    case providerUnavailable
}

struct AntigravityCLIClientDependencies: Sendable {
    let inspectExecutable:
        @Sendable (URL) throws -> AntigravityExecutableIdentity
    let makeWorkingDirectory: @Sendable () throws -> URL
    let removeWorkingDirectory: @Sendable (URL) -> Void
    let run:
        @Sendable (AntigravityCLIInvocation) async throws
            -> AntigravityCLIProcessResult
    let now: @Sendable () -> Date
}

struct AntigravityReadOnlyCLIClient: Sendable {
    static let executablePath = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent(".local/bin/agy", isDirectory: false).path
    /// Google LLC's Developer ID team, which signs every `agy` release. A
    /// valid signature from it admits the CLI across its own updates; the
    /// earlier pin to one 1.1.11 hash stopped working at the first update.
    static let admittedTeamIdentifier = "EQHXZ8M8AV"
    static let sourceVersion = "agy-signed"
    static let usageArguments = ["--output-format", "json", "-p", "/usage"]
    static let timeout: TimeInterval = 15
    static let hardResourceTimeout: TimeInterval = 20
    static let stdoutLimit = 64 * 1_024
    static let stderrLimit = 16 * 1_024

    private let executableURL: URL
    private let dependencies: AntigravityCLIClientDependencies

    init(
        executableURL: URL = URL(fileURLWithPath: executablePath),
        dependencies: AntigravityCLIClientDependencies = .production()
    ) {
        self.executableURL = executableURL
        self.dependencies = dependencies
    }

    func verifyCapability() throws -> AntigravityExecutableIdentity {
        let identity: AntigravityExecutableIdentity
        do {
            identity = try dependencies.inspectExecutable(executableURL)
        } catch let error as AntigravityCLIClientError {
            throw error
        } catch {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        guard identity.canonicalURL.path == Self.executablePath,
              identity.signingTeamIdentifier == Self.admittedTeamIdentifier,
              identity.architecture == "arm64",
              identity.ownerUID == getuid(),
              (identity.mode & 0o100) != 0
        else {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        return identity
    }

    func readCurrentQuota() async throws -> AntigravityQuotaSnapshot {
        _ = try verifyCapability()
        let workingDirectory: URL
        do {
            workingDirectory = try dependencies.makeWorkingDirectory()
        } catch {
            throw AntigravityCLIClientError.providerUnavailable
        }
        defer { dependencies.removeWorkingDirectory(workingDirectory) }

        let home = executableURL.deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().path
        let invocation = AntigravityCLIInvocation(
            executableURL: executableURL,
            arguments: Self.usageArguments,
            workingDirectoryURL: workingDirectory,
            environment: [
                "HOME": home,
                "TMPDIR": workingDirectory.path,
                "LANG": "en_US.UTF-8",
                "LC_ALL": "en_US.UTF-8",
            ],
            timeout: Self.timeout,
            hardTimeout: Self.hardResourceTimeout,
            stdoutLimit: Self.stdoutLimit,
            stderrLimit: Self.stderrLimit
        )

        let result: AntigravityCLIProcessResult
        do {
            result = try await dependencies.run(invocation)
        } catch let error as AntigravityCLIClientError {
            throw error
        } catch is CancellationError {
            throw AntigravityCLIClientError.cancelled
        } catch {
            throw AntigravityCLIClientError.providerUnavailable
        }

        guard result.terminationStatus == 0 else {
            if Self.looksLikeAuthenticationFailure(result.stderr) {
                throw AntigravityCLIClientError.loginRequired
            }
            throw AntigravityCLIClientError.processExited
        }

        do {
            return try AntigravityQuotaDecoder.decode(
                result.stdout,
                sourceVersion: Self.sourceVersion,
                observedAt: dependencies.now()
            )
        } catch let error as AntigravityQuotaDecodingError {
            throw Self.map(error)
        } catch {
            throw AntigravityCLIClientError.malformedOutput
        }
    }

    private static func looksLikeAuthenticationFailure(_ data: Data) -> Bool {
        guard let text = String(data: data.prefix(4_096), encoding: .utf8) else {
            return false
        }
        let lowercased = text.lowercased()
        return lowercased.contains("login")
            || lowercased.contains("sign in")
            || lowercased.contains("authentication")
    }

    private static func map(
        _ error: AntigravityQuotaDecodingError
    ) -> AntigravityCLIClientError {
        switch error {
        case .malformedJSON:
            .malformedOutput
        case .unsupportedVersion:
            .unsupportedVersion
        case .unsupportedSchema:
            .unsupportedSchema
        case .invalidOperationalEnvelope:
            .invalidOperationalEnvelope
        case .invalidBucket:
            .invalidBucket
        case .duplicateBucketIdentity:
            .duplicateBucketIdentity
        case .noValidQuota:
            .noValidQuota
        }
    }
}

extension AntigravityCLIClientDependencies {
    static func production() -> Self {
        let runner = FoundationAntigravityProcessRunner()
        return Self(
            inspectExecutable: AntigravityExecutableInspector.inspect,
            makeWorkingDirectory: AntigravityWorkingDirectory.make,
            // Not while the command still puts its things away in it.
            removeWorkingDirectory: { url in Task { await runner.ended(); AntigravityWorkingDirectory.remove(url) } },
            run: { invocation in
                try await runner.run(invocation) { printed in
                    (try? AntigravityQuotaDecoder.decode(printed, sourceVersion: AntigravityReadOnlyCLIClient.sourceVersion, observedAt: Date())) != nil
                }
            },
            now: Date.init
        )
    }
}

/// One state of a file on disk. Any write, replacement or change of its
/// attributes gives another: the system itself sets the change time.
struct AntigravityFileStamp: Equatable, Sendable {
    let device: Int64, inode: UInt64, size: Int64, mode: UInt32, owner: UInt32
    let modified: [Int], changed: [Int]

    init(_ info: stat) {
        device = Int64(info.st_dev)
        inode = UInt64(info.st_ino)
        size = Int64(info.st_size)
        mode = UInt32(info.st_mode)
        owner = info.st_uid
        modified = [info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec]
        changed = [info.st_ctimespec.tv_sec, info.st_ctimespec.tv_nsec]
    }
}

/// Checking the signature hashes the whole program, well over 100 MB, and
/// each reading asked for it twice. A signature that checked out stands
/// until the file changes; one that did not is checked again every time.
final class AntigravitySignatureMemory: @unchecked Sendable {
    static let shared = AntigravitySignatureMemory()
    private let lock = NSLock()
    private var known: (stamp: AntigravityFileStamp, team: String)?

    func team(of stamp: AntigravityFileStamp, check: () -> String?) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let known, known.stamp == stamp { return known.team }
        known = nil
        guard let team = check() else { return nil }
        known = (stamp, team)
        return team
    }
}

private enum AntigravityExecutableInspector {
    static func inspect(_ url: URL) throws -> AntigravityExecutableIdentity {
        guard url.path == AntigravityReadOnlyCLIClient.executablePath else {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        var info = stat()
        guard lstat(url.path, &info) == 0 else {
            throw AntigravityCLIClientError.notInstalled
        }
        guard (info.st_mode & S_IFMT) == S_IFREG,
              info.st_uid == getuid(),
              (info.st_mode & S_IXUSR) != 0
        else {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        let canonicalURL = url.resolvingSymlinksInPath().standardizedFileURL
        guard canonicalURL.path == url.standardizedFileURL.path else {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        return AntigravityExecutableIdentity(
            canonicalURL: canonicalURL,
            signingTeamIdentifier: AntigravitySignatureMemory.shared.team(of: AntigravityFileStamp(info)) { signingTeamIdentifier(url) },
            architecture: try architecture(url),
            ownerUID: info.st_uid,
            mode: info.st_mode & 0o7777
        )
    }

    /// The Team ID of the file's code signature, only after the whole
    /// signature checks out against the file and an Apple-anchored Developer
    /// ID chain. Nothing is executed to find it.
    private static func signingTeamIdentifier(_ url: URL) -> String? {
        var staticCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(url as CFURL, [], &staticCode) == errSecSuccess,
              let staticCode
        else { return nil }
        let team = AntigravityReadOnlyCLIClient.admittedTeamIdentifier
        let text = "anchor apple generic and certificate leaf[subject.OU] = \"\(team)\""
        var requirement: SecRequirement?
        guard SecRequirementCreateWithString(text as CFString, [], &requirement) == errSecSuccess,
              let requirement
        else { return nil }
        let flags = SecCSFlags(rawValue: kSecCSCheckAllArchitectures | kSecCSStrictValidate)
        guard SecStaticCodeCheckValidity(staticCode, flags, requirement) == errSecSuccess else {
            return nil
        }
        var information: CFDictionary?
        guard SecCodeCopySigningInformation(
            staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &information
        ) == errSecSuccess,
            let values = information as? [String: Any]
        else { return nil }
        return values[kSecCodeInfoTeamIdentifier as String] as? String
    }

    private static func architecture(_ url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let header = try handle.read(upToCount: 8) ?? Data()
        guard header.count == 8 else {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        let values = [UInt8](header)
        let magic = UInt32(values[0])
            | UInt32(values[1]) << 8
            | UInt32(values[2]) << 16
            | UInt32(values[3]) << 24
        let cpuType = UInt32(values[4])
            | UInt32(values[5]) << 8
            | UInt32(values[6]) << 16
            | UInt32(values[7]) << 24
        guard magic == 0xfeedfacf, cpuType == 0x0100000c else {
            throw AntigravityCLIClientError.untrustedExecutable
        }
        return "arm64"
    }
}

private enum AntigravityWorkingDirectory {
    static func make() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("uma-antigravity-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: url,
            withIntermediateDirectories: false,
            attributes: [.posixPermissions: 0o700]
        )
        return url
    }

    static func remove(_ url: URL) {
        guard url.lastPathComponent.hasPrefix("uma-antigravity-"),
              url.deletingLastPathComponent().standardizedFileURL
                == FileManager.default.temporaryDirectory.standardizedFileURL
        else {
            return
        }
        try? FileManager.default.removeItem(at: url)
    }
}

actor FoundationAntigravityProcessRunner {
    private var active: AntigravityProcessBox?
    private weak var last: AntigravityProcessBox?

    /// Once the command that ran last is gone.
    func ended() async { await last?.ended.wait() }

    /// `isAnswered` says that what the command printed is all of its answer.
    /// It then counts at once: the command takes most of a second more to
    /// put its things away, which nobody need wait for.
    func run(
        _ invocation: AntigravityCLIInvocation,
        isAnswered: (@Sendable (Data) -> Bool)? = nil
    ) async throws -> AntigravityCLIProcessResult {
        guard active == nil else {
            throw AntigravityCLIClientError.providerUnavailable
        }

        let process = Process()
        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        let stdinPipe = Pipe()
        process.executableURL = invocation.executableURL
        process.arguments = invocation.arguments
        process.currentDirectoryURL = invocation.workingDirectoryURL
        process.environment = invocation.environment
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe
        process.standardInput = stdinPipe
        try? stdinPipe.fileHandleForWriting.close()

        let box = AntigravityProcessBox(
            process: process,
            stdout: stdoutPipe.fileHandleForReading,
            stderr: stderrPipe.fileHandleForReading,
            stdoutLimit: invocation.stdoutLimit,
            stderrLimit: invocation.stderrLimit,
            isAnswered: isAnswered
        )
        active = box
        defer { active = nil }

        last = box
        return try await withTaskCancellationHandler {
            try await box.execute(
                timeout: invocation.timeout,
                hardTimeout: invocation.hardTimeout
            )
        } onCancel: {
            box.cancel()
        }
    }
}

private final class AntigravityProcessBox: @unchecked Sendable {
    private let process: Process
    private let stdout: FileHandle
    private let stderr: FileHandle
    private let stdoutBuffer: AntigravityBoundedBuffer
    private let stderrBuffer: AntigravityBoundedBuffer
    private let lock = NSLock()
    private var timedOut = false
    private var cancelled = false
    private let isAnswered: (@Sendable (Data) -> Bool)?
    let ended = AntigravityProcessTermination()

    init(
        process: Process,
        stdout: FileHandle,
        stderr: FileHandle,
        stdoutLimit: Int,
        stderrLimit: Int,
        isAnswered: (@Sendable (Data) -> Bool)?
    ) {
        self.isAnswered = isAnswered
        self.process = process
        self.stdout = stdout
        self.stderr = stderr
        stdoutBuffer = AntigravityBoundedBuffer(limit: stdoutLimit)
        stderrBuffer = AntigravityBoundedBuffer(limit: stderrLimit)
    }

    func execute(
        timeout: TimeInterval,
        hardTimeout: TimeInterval
    ) async throws -> AntigravityCLIProcessResult {
        guard !terminalState().cancelled, !Task.isCancelled else {
            ended.signal()
            throw AntigravityCLIClientError.cancelled
        }
        let termination = ended, answer = AntigravityProcessTermination()
        stdout.readabilityHandler = { [weak self] handle in
            guard let self else { return }
            if stdoutBuffer.append(handle.availableData) { return terminate() }
            if let isAnswered, isAnswered(stdoutBuffer.data) { answer.signal() }
        }
        stderr.readabilityHandler = { [weak self] handle in
            guard let self else { return }
            if stderrBuffer.append(handle.availableData) { terminate() }
        }
        process.terminationHandler = { _ in termination.signal(); answer.signal() }

        do {
            try process.run()
        } catch {
            process.terminationHandler = nil
            cleanupHandles()
            ended.signal()
            throw AntigravityCLIClientError.providerUnavailable
        }
        if terminalState().cancelled { terminate() }

        let timeoutTask = Task { [weak self] in
            try await Task.sleep(for: .seconds(timeout))
            self?.timeout()
        }
        let hardTimeoutTask = Task { [weak self] in
            try await Task.sleep(for: .seconds(hardTimeout))
            self?.forceTimeout()
        }
        await answer.wait()
        timeoutTask.cancel()
        if !termination.isOver, let isAnswered, isAnswered(stdoutBuffer.data), !terminalState().cancelled {
            let result = AntigravityCLIProcessResult(stdout: stdoutBuffer.data, stderr: stderrBuffer.data, terminationStatus: 0)
            // It ends by itself, its pipes open until then; the hard limit
            // still holds for it.
            Task {
                await termination.wait()
                hardTimeoutTask.cancel()
                process.terminationHandler = nil
                cleanupHandles()
            }
            return result
        }
        await termination.wait()
        hardTimeoutTask.cancel()
        process.terminationHandler = nil
        cleanupHandles()

        let state = terminalState()
        if state.cancelled { throw AntigravityCLIClientError.cancelled }
        if state.timedOut { throw AntigravityCLIClientError.timedOut }
        if stdoutBuffer.exceeded || stderrBuffer.exceeded {
            throw AntigravityCLIClientError.outputTooLarge
        }
        return AntigravityCLIProcessResult(
            stdout: stdoutBuffer.data,
            stderr: stderrBuffer.data,
            terminationStatus: process.terminationStatus
        )
    }

    func cancel() {
        lock.lock()
        cancelled = true
        lock.unlock()
        terminate()
    }

    private func timeout() {
        lock.lock()
        timedOut = true
        lock.unlock()
        terminate()
    }

    private func forceTimeout() {
        lock.lock()
        timedOut = true
        lock.unlock()
        if process.isRunning { _ = Darwin.kill(process.processIdentifier, SIGKILL) }
    }

    private func terminate() {
        if process.isRunning { process.terminate() }
    }

    private func terminalState() -> (timedOut: Bool, cancelled: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (timedOut, cancelled)
    }

    private func cleanupHandles() {
        stdout.readabilityHandler = nil
        stderr.readabilityHandler = nil
        stdoutBuffer.appendFinal(try? stdout.readToEnd())
        stderrBuffer.appendFinal(try? stderr.readToEnd())
        try? stdout.close()
        try? stderr.close()
    }
}

private final class AntigravityProcessTermination: @unchecked Sendable {
    private let lock = NSLock()
    private var terminated = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    var isOver: Bool { lock.withLock { terminated } }

    func wait() async {
        await withCheckedContinuation { continuation in
            lock.lock()
            if terminated {
                lock.unlock()
                continuation.resume()
            } else {
                waiting.append(continuation)
                lock.unlock()
            }
        }
    }

    func signal() {
        lock.lock()
        terminated = true
        let all = waiting
        waiting = []
        lock.unlock()
        all.forEach { $0.resume() }
    }
}

private final class AntigravityBoundedBuffer: @unchecked Sendable {
    private let limit: Int
    private let lock = NSLock()
    private var storage = Data()
    private(set) var exceeded = false

    init(limit: Int) { self.limit = limit }

    var data: Data {
        lock.lock()
        defer { lock.unlock() }
        return storage
    }

    @discardableResult
    func append(_ data: Data) -> Bool {
        guard !data.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        let available = max(0, limit - storage.count)
        if data.count > available {
            storage.append(data.prefix(available))
            exceeded = true
        } else {
            storage.append(data)
        }
        return exceeded
    }

    func appendFinal(_ data: Data?) {
        guard let data else { return }
        _ = append(data)
    }
}
