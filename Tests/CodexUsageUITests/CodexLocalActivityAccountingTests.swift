import Foundation
import Testing
@testable import CodexUsageUI

@Suite(.timeLimit(.minutes(1)))
struct CodexLocalActivityAccountingTests {

    @Test
    func deduplicatesALogicalSessionPresentInLiveAndArchiveRoots() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let live = directory.appendingPathComponent("sessions", isDirectory: true)
        let archive = directory.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: live, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        let data = sessionData(thread: "duplicate-thread", turns: [("duplicate-turn", 10, 30)])
        try data.write(to: live.appendingPathComponent("same.jsonl"))
        try data.write(to: archive.appendingPathComponent("same.jsonl"))

        let snapshot = CodexLocalActivityReader(
            sessionRoots: [live, archive],
            ledgerURL: directory.appendingPathComponent("ledger.json")
        ).read(now: now)
        #expect(snapshot.discoveredFileCount == 2)
        #expect(snapshot.readableFileCount == 1)
        #expect(snapshot.tasks.count == 1)
        #expect(snapshot.apiEquivalentCost?.observedTokens == 30)
    }

    @Test
    func movesAndRenamesNativeSessionAcrossRootsWithoutRebillingThenAcceptsNewerHighWater() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let live = directory.appendingPathComponent("sessions", isDirectory: true)
        let archive = directory.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: live, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)
        let ledger = directory.appendingPathComponent("ledger.json")
        let liveFile = live.appendingPathComponent("live-name.jsonl")
        try sessionData(thread: "persistent-native-session", turns: [("turn-one", 10, 30)]).write(to: liveFile)

        let initial = CodexLocalActivityReader(sessionRoots: [live, archive], ledgerURL: ledger)
            .read(now: now)
        #expect(initial.apiEquivalentCost?.observedTokens == 30)

        let archivedFile = archive.appendingPathComponent("renamed-after-archive.jsonl")
        try FileManager.default.moveItem(at: liveFile, to: archivedFile)
        let moved = CodexLocalActivityReader(sessionRoots: [live, archive], ledgerURL: ledger)
            .read(now: now.addingTimeInterval(60))
        #expect(moved.apiEquivalentCost?.observedTokens == 30)

        try sessionData(thread: "persistent-native-session", turns: [("turn-one", 10, 50)]).write(to: archivedFile)
        let restarted = CodexLocalActivityReader(sessionRoots: [live, archive], ledgerURL: ledger)
            .read(now: now.addingTimeInterval(120))
        #expect(restarted.apiEquivalentCost?.observedTokens == 50)
    }

    @Test
    func adoptsExactTU2PathCheckpointBeforeArchiveWithoutRebillingHistoricalUsage() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let live = directory.appendingPathComponent("sessions", isDirectory: true)
        let archive = directory.appendingPathComponent("archived_sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: live, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: archive, withIntermediateDirectories: true)

        let ledgerURL = directory.appendingPathComponent("ledger.json")
        let liveFile = live.appendingPathComponent("tu2-name.jsonl")
        try sessionData(thread: "tu2-native-session", turns: [("turn-one", 10, 30)]).write(to: liveFile)
        let legacyPathID = SessionMetadataScanner.stableID(
            for: liveFile,
            beneath: live,
            rootCategory: .init(root: live, ordinal: 0)
        )
        let historicalPrice = try #require(APIModelPrice.price(for: "gpt-5.6-terra", observedAt: now))
        let oldFormatLedger = """
        {"schemaVersion":1,"checkpoints":{"\(legacyPathID)":{"model":"gpt-5.6-terra","counts":{"inputTokens":30,"cachedInputTokens":0,"outputTokens":0,"totalTokens":30},"inheritedBaseline":null}},"records":[{"sessionID":"\(legacyPathID)","usageDay":"2026-09-06","model":"gpt-5.6-terra","counts":{"inputTokens":30,"cachedInputTokens":0,"outputTokens":0,"totalTokens":30},"price":{"version":"\(historicalPrice.version)","displayName":"\(historicalPrice.displayName)","inputPerMillion":\(historicalPrice.inputPerMillion),"cachedInputPerMillion":\(historicalPrice.cachedInputPerMillion),"outputPerMillion":\(historicalPrice.outputPerMillion)},"attributionIntervalID":null,"usd":0.000075}]}
        """
        try Data(oldFormatLedger.utf8).write(to: ledgerURL)

        let unchanged = CodexLocalActivityReader(sessionRoots: [live, archive], ledgerURL: ledgerURL)
            .read(now: now)
        #expect(unchanged.apiEquivalentCost?.observedTokens == 30)
        let afterAdoption = try APICostLedgerStore(url: ledgerURL).load()
        #expect(afterAdoption.records.count == 1)
        #expect(afterAdoption.records[0].sessionID == legacyPathID)
        #expect(afterAdoption.records[0].model == "gpt-5.6-terra")
        #expect(afterAdoption.records[0].price == historicalPrice)

        try sessionData(thread: "tu2-native-session", turns: [("turn-one", 10, 50)]).write(to: liveFile)
        let higher = CodexLocalActivityReader(sessionRoots: [live, archive], ledgerURL: ledgerURL)
            .read(now: now.addingTimeInterval(60))
        #expect(higher.apiEquivalentCost?.observedTokens == 50)
        let afterHigher = try APICostLedgerStore(url: ledgerURL).load()
        #expect(afterHigher.records.count == 2)
        #expect(afterHigher.records.first?.counts.totalTokens == 30)
        #expect(afterHigher.records.first?.price == historicalPrice)
        #expect(afterHigher.records.map { $0.counts.totalTokens }.sorted() == [20, 30])

        let archivedFile = archive.appendingPathComponent("renamed-after-tu2-upgrade.jsonl")
        try FileManager.default.moveItem(at: liveFile, to: archivedFile)
        let restarted = CodexLocalActivityReader(sessionRoots: [live, archive], ledgerURL: ledgerURL)
            .read(now: now.addingTimeInterval(120))
        #expect(restarted.apiEquivalentCost?.observedTokens == 50)
        let afterRestart = try APICostLedgerStore(url: ledgerURL).load()
        #expect(afterRestart.records.count == 2)
        #expect(afterRestart.records.map { $0.counts.totalTokens }.sorted() == [20, 30])
    }

    @Test
    func preservesPerIntervalModelSnapshotsAcrossStagedReadsAndRestart() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let session = sessions.appendingPathComponent("two-models.jsonl")
        let ledgerURL = directory.appendingPathComponent("ledger.json")
        let reader = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: ledgerURL)

        // The first complete turn is priced with its own validated Terra
        // snapshot; it must never be repriced when the next turn changes the
        // trailing summary model.
        let initialData = sessionData(
            thread: "two-model-thread",
            modeledTurns: [("turn-terra", "gpt-5.6-terra", 10, 30)]
        )
        try initialData.write(to: session)
        let first = reader.read(now: now)
        #expect(first.apiEquivalentCost?.observedTokens == 30)

        // The second valid interval intentionally uses a model without a
        // catalog price. What is read after the change of model becomes an
        // explicit UNKNOWN lane rather than a last-model estimate.
        let stagedData = sessionData(
            thread: "two-model-thread",
            modeledTurns: [
                ("turn-terra", "gpt-5.6-terra", 10, 30),
                ("turn-unpriced", "model-without-catalog-price", 35, 65)
            ]
        )
        try stagedData.write(to: session)
        #expect(reader.read(now: now.addingTimeInterval(60)).apiEquivalentCost?.observedTokens == 65)
        let ledger = try APICostLedgerStore(url: ledgerURL).load()
        #expect(ledger.records.filter { $0.model == "gpt-5.6-terra" }.reduce(Int64(0)) { $0 + $1.counts.totalTokens } == 30)
        #expect(ledger.records.filter { $0.model == "model-without-catalog-price" }.isEmpty)
        #expect(ledger.records.filter { $0.model == "UNKNOWN" }.reduce(Int64(0)) { $0 + $1.counts.totalTokens } == 35)
        #expect(ledger.records.first { $0.model == "UNKNOWN" }?.price == nil)
        let frozenRecords = ledger.records.map {
            "\($0.model):\($0.counts.totalTokens):\($0.price?.version ?? "UNKNOWN"):\($0.usd)"
        }.sorted()

        let restarted = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: ledgerURL)
            .read(now: now.addingTimeInterval(120))
        #expect(restarted.apiEquivalentCost?.observedTokens == 65)
        let afterRestart = try APICostLedgerStore(url: ledgerURL).load()
        #expect(afterRestart.records.map {
            "\($0.model):\($0.counts.totalTokens):\($0.price?.version ?? "UNKNOWN"):\($0.usd)"
        }.sorted() == frozenRecords)
    }

    @Test
    func retainsKnownSourceGapModelsAcrossAnAtoBtoAAppend() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let session = sessions.appendingPathComponent("transition.jsonl")
        let initial = sessionData(
            thread: "transition-thread",
            modeledTurns: [("turn-a-initial", "gpt-5.6-terra", 10, 30)]
        )
        let append = Data(("\n" + [
            #"{"type":"task_started","timestamp":1784332901,"payload":{"turn_id":"turn-b-first-only"}}"#,
            #"{"type":"turn_context","timestamp":1784332902,"payload":{"turn_id":"turn-b-first-only","model":"gpt-5.6-sol"}}"#,
            tokenLine(1_784_332_903, total: 35),
            #"{"type":"task_complete","timestamp":1784332904,"payload":{"turn_id":"turn-b-first-only"}}"#,
            #"{"type":"task_started","timestamp":1784332905,"payload":{"turn_id":"turn-a-return"}}"#,
            #"{"type":"turn_context","timestamp":1784332906,"payload":{"turn_id":"turn-a-return","model":"gpt-5.6-terra"}}"#,
            tokenLine(1_784_332_907, total: 40),
            tokenLine(1_784_332_908, total: 70),
            #"{"type":"task_complete","timestamp":1784332909,"payload":{"turn_id":"turn-a-return"}}"#
        ].joined(separator: "\n") + "\n").utf8)

        let unavailableLedgerURL = directory.appendingPathComponent("unavailable-ledger.json")
        let unavailableReader = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: unavailableLedgerURL)
        try initial.write(to: session)
        let initialUnavailable = unavailableReader.read(now: now.addingTimeInterval(120))
        #expect(initialUnavailable.apiEquivalentCost?.observedTokens == 30)
        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: append)
        }
        let unavailable = unavailableReader.read(now: now.addingTimeInterval(180))
        #expect(unavailable.apiEquivalentCost?.observedTokens == 70)
        let unavailableLedger = try APICostLedgerStore(url: unavailableLedgerURL).load()
        #expect(unavailableLedger.records.first { $0.attributionIntervalID == nil && $0.model == "gpt-5.6-terra" }?.counts.totalTokens == 30)
        #expect(unavailableLedger.records.first { $0.model == "UNKNOWN" }?.counts.totalTokens == 40)
        #expect(unavailableLedger.records.reduce(Int64(0)) { $0 + $1.counts.totalTokens } == 70)
    }

    @Test
    func defersAnUnterminatedAppendFromAggregateAccountingUntilItsNewline() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let session = sessions.appendingPathComponent("unterminated.jsonl")
        let ledgerURL = directory.appendingPathComponent("ledger.json")
        let reader = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: ledgerURL)
        let initialData = Data([
            #"{"type":"session_meta","payload":{"id":"unterminated-thread"}}"#,
            #"{"type":"task_started","timestamp":1784332801,"payload":{"turn_id":"unterminated-turn"}}"#,
            #"{"type":"turn_context","timestamp":1784332802,"payload":{"turn_id":"unterminated-turn","model":"gpt-5.6-terra"}}"#,
            tokenLine(1_784_332_803, total: 10),
            tokenLine(1_784_332_804, total: 30)
        ].joined(separator: "\n").utf8)
        try initialData.write(to: session)

        let initial = reader.read(now: now)
        #expect(initial.apiEquivalentCost?.observedTokens == 30)
        let mixedAppend = Data(("\n" + tokenLine(1_784_332_900, total: 40) + "\n" + tokenLine(1_784_332_901, total: 50)).utf8)
        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: mixedAppend)
        }
        let atBoundary = reader.read(now: now.addingTimeInterval(60))
        #expect(atBoundary.apiEquivalentCost?.observedTokens == 40)
        #expect(try APICostLedgerStore(url: ledgerURL).load().records.allSatisfy { $0.model == "gpt-5.6-terra" && $0.price != nil })

        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\n".utf8))
        }
        #expect(reader.read(now: now.addingTimeInterval(120)).apiEquivalentCost?.observedTokens == 50)
        let completed = try canonicalLedgerRecords(APICostLedgerStore(url: ledgerURL).load().records)
        #expect(reader.read(now: now.addingTimeInterval(180)).apiEquivalentCost?.observedTokens == 50)
        let restarted = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: ledgerURL)
            .read(now: now.addingTimeInterval(240))
        #expect(restarted.apiEquivalentCost?.observedTokens == 50)
        let ledger = try APICostLedgerStore(url: ledgerURL).load()
        #expect(ledger.records.reduce(Int64(0)) { $0 + $1.counts.totalTokens } == 50)
        #expect(ledger.records.allSatisfy { $0.model == "gpt-5.6-terra" && $0.price != nil })
        #expect(try canonicalLedgerRecords(ledger.records) == completed)
    }

    @Test
    func syntheticChangedPathCacheReuseProbePrintsReproducibleMeasurements() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        var session = sessions.appendingPathComponent("cache-probe.jsonl")
        let input = sessionData(thread: "cache-probe", turns: [("cache-turn", 10, 30)])
        try input.write(to: session)
        let reader = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: directory.appendingPathComponent("ledger.json"))
        let started = Date()
        let first = reader.read(now: now)
        let initialMetadata = try session.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let initialSignature = "\(try #require(initialMetadata.fileSize)):\(try #require(initialMetadata.contentModificationDate))"
        // `now` is deliberately unchanged: cache reuse is filesystem-signature
        // driven, never a clock/TTL behavior.
        let second = reader.read(now: now)
        try sessionData(thread: "cache-probe", turns: [("cache-turn", 10, 50)]).write(to: session)
        let initialMTime = try #require(initialMetadata.contentModificationDate)
        let distinctMTime = initialMTime.addingTimeInterval(60)
        try FileManager.default.setAttributes([.modificationDate: distinctMTime], ofItemAtPath: session.path)
        try? session.removeCachedResourceValue(forKey: .fileSizeKey)
        try? session.removeCachedResourceValue(forKey: .contentModificationDateKey)
        let changedMetadata = try session.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let changedSignature = "\(try #require(changedMetadata.fileSize)):\(try #require(changedMetadata.contentModificationDate))"
        let changed = reader.read(now: now)

        // The existing observer route supplies the same narrow changed-path
        // invalidation without a root scan or a time advance.
        try sessionData(thread: "cache-probe", turns: [("cache-turn", 10, 70)]).write(to: session)
        try FileManager.default.setAttributes([.modificationDate: distinctMTime.addingTimeInterval(60)], ofItemAtPath: session.path)
        let observer = reader.makeLocalActivityObserver(onChange: {})
        observer.notifyForTesting(.file(session))
        let observerChanged = reader.read(now: now)
        let elapsedMilliseconds = Int(Date().timeIntervalSince(started) * 1_000)
        print("TOSUMA_CACHE_REUSE_PROBE input_bytes=\(input.count) read_count=4 initial_signature=\(initialSignature) changed_signature=\(changedSignature) elapsed_ms=\(elapsedMilliseconds)")
        #expect(first.apiEquivalentCost?.observedTokens == 30)
        #expect(second.apiEquivalentCost?.observedTokens == 30)
        #expect(changed.apiEquivalentCost?.observedTokens == 50)
        #expect(initialSignature != changedSignature)
        #expect(observerChanged.apiEquivalentCost?.observedTokens == 70)
    }

    @Test
    func boundedContinuationAdmitsOnlyCompleteContiguousAppendsPastPrefixAndTailBoundaries() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        let session = sessions.appendingPathComponent("continued.jsonl")
        let ledgerURL = directory.appendingPathComponent("ledger.json")
        // This first observation crosses the former 1,024-record prefix but
        // remains just below the one-megabyte continuation admission limit.
        let initial = paddedSessionData(thread: "continued-thread", turn: "continued-turn", through: 1_024, padding: 820)
        #expect(initial.count < 1_048_576)
        try initial.write(to: session)
        let reader = CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: ledgerURL)
        #expect(reader.read(now: now).apiEquivalentCost?.observedTokens == 1_024)

        // An interrupted frame must not advance either the continuation offset
        // or the count. Completing exactly that frame is a contiguous append
        // and moves the file through the old one-megabyte tail boundary.
        let appended = paddedTokenLine(now: 1_784_335_000, total: 1_025, padding: 120_000)
        let partial = Data(("\n" + appended).utf8)
        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: partial)
        }
        #expect(reader.read(now: now.addingTimeInterval(1)).apiEquivalentCost?.observedTokens == 1_024)
        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data("\n".utf8))
        }
        #expect((try session.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0) > 1_048_576)
        let completed = reader.read(now: now.addingTimeInterval(2))
        #expect(completed.apiEquivalentCost?.observedTokens == 1_025)

        // A replacement with a new prefix cannot prove continuity. It is read
        // cold and therefore cannot reuse the previously admitted reading.
        let beforeReplacement = try APICostLedgerStore(url: ledgerURL).load().records
        try Data(repeating: 0x20, count: 1_048_600).write(to: session)
        _ = reader.read(now: now.addingTimeInterval(3))
        let afterReplacement = try APICostLedgerStore(url: ledgerURL).load().records
        #expect(try canonicalLedgerRecords(afterReplacement) == canonicalLedgerRecords(beforeReplacement))
    }

    @Test
    func boundedContinuationProbeReportsConstantReadAndDecodeWorkAfterLargePrefix() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = directory.appendingPathComponent("growing.jsonl")
        let initial = paddedSessionData(thread: "growing-thread", turn: "growing-turn", through: 1_024, padding: 820)
        #expect(initial.count < 1_048_576)
        try initial.write(to: session)
        let initialRead = try #require(SessionMetadataScanner.readSummary(from: session, fileSize: initial.count))

        let fixedAppend = Data(("\n" + paddedTokenLine(now: 1_784_336_000, total: 1_025, padding: 120_000) + "\n").utf8)
        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: fixedAppend)
        }
        let finalSize = try #require(session.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let continued = try #require(SessionMetadataScanner.readAppendedSummary(
            from: session,
            fileSize: finalSize,
            previous: initialRead
        ))
        let maximumRead = 1_048_576 + fixedAppend.count + 2 * 64 * 1024
        let maximumDecoded = 1_048_576 + fixedAppend.count
        print("TOSUMA_CONTINUATION_IO_PROBE prefix_bytes=\(initial.count) append_bytes=\(fixedAppend.count) read_bytes=\(continued.bytesRead) decoded_bytes=\(continued.bytesDecoded)")
        #expect(continued.bytesRead <= maximumRead)
        #expect(continued.bytesDecoded <= maximumDecoded)
        #expect(continued.summary.totalTokens == 1_025)
    }

    @Test
    func continuationRejectsSameInodeHeaderRewriteOutsideBoundaryCheckpoint() throws {
        let directory = try makeDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let session = directory.appendingPathComponent("rewritten-header.jsonl")
        let initial = paddedSessionData(thread: "trusted-thread", turn: "trusted-turn", through: 1_024, padding: 820)
        try initial.write(to: session)
        let initialRead = try #require(SessionMetadataScanner.readSummary(from: session, fileSize: initial.count))
        let identity = try #require(initialRead.fileIdentity)
        #expect(!initialRead.continuation!.contextWitnesses.isEmpty)

        let rewritten = String(decoding: initial, as: UTF8.self)
            .replacingOccurrences(of: "trusted-thread", with: "altered-thread")
        #expect(rewritten.utf8.count == initial.count)
        try Data(rewritten.utf8).write(to: session)
        if let handle = try? FileHandle(forWritingTo: session) {
            defer { try? handle.close() }
            try handle.seekToEnd()
            try handle.write(contentsOf: Data(("\n" + paddedTokenLine(now: 1_784_337_000, total: 1_025, padding: 120_000) + "\n").utf8))
        }
        let finalSize = try #require(session.resourceValues(forKeys: [.fileSizeKey]).fileSize)
        let currentIdentity = (try FileManager.default.attributesOfItem(atPath: session.path)[.systemFileNumber] as? NSNumber)?.uint64Value
        #expect(currentIdentity == identity)
        #expect(SessionMetadataScanner.readAppendedSummary(from: session, fileSize: finalSize, previous: initialRead) == nil)
    }

    private let now = Date(timeIntervalSince1970: 1_784_332_800)

    @Test
    func hostileWireFieldsAreAbsentFromLocalLedgerAndSerializedSnapshot() throws {
        let plainLocal = String(decoding: sessionData(thread: "hostile-thread", turns: [("hostile-turn", 10, 20)]), as: UTF8.self)
        let data = Data(plainLocal
            .replacingOccurrences(of: #""id":"hostile-thread""#, with: #""id":"hostile-thread","prompt":"LOCAL_PRIVATE_PROMPT","account":"LOCAL_PRIVATE_ACCOUNT""#)
            .replacingOccurrences(of: #""model":"gpt-5.6-terra""#, with: #""model":"gpt-5.6-terra","tool_input":"LOCAL_PRIVATE_TOOL""#)
            .replacingOccurrences(of: #""type":"token_count""#, with: #""type":"token_count","body":"LOCAL_PRIVATE_BODY""#)
            .utf8)
        let directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent(UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let local = try read(data: data, in: directory)

        let ledgerText = String(decoding: try Data(contentsOf: directory.appendingPathComponent("ledger.json")), as: UTF8.self)
        let snapshotText = String(describing: local)
        for secret in ["LOCAL_PRIVATE_PROMPT", "LOCAL_PRIVATE_TOOL", "LOCAL_PRIVATE_ACCOUNT", "LOCAL_PRIVATE_BODY"] {
            #expect(!ledgerText.contains(secret))
            #expect(!snapshotText.contains(secret))
        }
        #expect((local.apiEquivalentCost?.observedTokens ?? 0) > 0)
    }

    private func read(data: Data, in directory: URL) throws -> CodexLocalActivitySnapshot {
        let sessions = directory.appendingPathComponent("sessions", isDirectory: true)
        try FileManager.default.createDirectory(at: sessions, withIntermediateDirectories: true)
        try data.write(to: sessions.appendingPathComponent("session.jsonl"))
        return CodexLocalActivityReader(sessionRoots: [sessions], ledgerURL: directory.appendingPathComponent("ledger.json")).read(now: now)
    }

    private func canonicalLedgerRecords(_ records: [APICostLedger.Record]) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return String(decoding: try encoder.encode(records), as: UTF8.self)
    }

    private func sessionData(thread: String, turns: [(String, Int64, Int64)], timestamp: Int = 1_784_332_800) -> Data {
        var lines = [#"{"type":"session_meta","payload":{"id":"\#(thread)"}}"#]
        var time = timestamp
        for (turn, first, second) in turns {
            time += 1; lines.append(#"{"type":"task_started","timestamp":\#(time),"payload":{"turn_id":"\#(turn)"}}"#)
            time += 1; lines.append(#"{"type":"turn_context","timestamp":\#(time),"payload":{"turn_id":"\#(turn)","model":"gpt-5.6-terra"}}"#)
            time += 1; lines.append(tokenLine(time, total: first))
            time += 1; lines.append(tokenLine(time, total: second))
            time += 1; lines.append(#"{"type":"task_complete","timestamp":\#(time),"payload":{"turn_id":"\#(turn)"}}"#)
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func sessionData(
        thread: String,
        modeledTurns: [(String, String, Int64, Int64)],
        timestamp: Int = 1_784_332_800
    ) -> Data {
        var lines = [#"{"type":"session_meta","payload":{"id":"\#(thread)"}}"#]
        var time = timestamp
        for (turn, model, first, second) in modeledTurns {
            time += 1; lines.append(#"{"type":"task_started","timestamp":\#(time),"payload":{"turn_id":"\#(turn)"}}"#)
            time += 1; lines.append(#"{"type":"turn_context","timestamp":\#(time),"payload":{"turn_id":"\#(turn)","model":"\#(model)"}}"#)
            time += 1; lines.append(tokenLine(time, total: first))
            time += 1; lines.append(tokenLine(time, total: second))
            time += 1; lines.append(#"{"type":"task_complete","timestamp":\#(time),"payload":{"turn_id":"\#(turn)"}}"#)
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func sessionData(thread: String, turn: String, checkpointTotals: [Int64], timestamp: Int = 1_784_332_800) -> Data {
        var lines = [#"{"type":"session_meta","payload":{"id":"\#(thread)"}}"#]
        var time = timestamp
        time += 1; lines.append(#"{"type":"task_started","timestamp":\#(time),"payload":{"turn_id":"\#(turn)"}}"#)
        time += 1; lines.append(#"{"type":"turn_context","timestamp":\#(time),"payload":{"turn_id":"\#(turn)","model":"gpt-5.6-terra"}}"#)
        for total in checkpointTotals {
            time += 1; lines.append(tokenLine(time, total: total))
        }
        time += 1; lines.append(#"{"type":"task_complete","timestamp":\#(time),"payload":{"turn_id":"\#(turn)"}}"#)
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func tokenLine(_ timestamp: Int, total: Int64) -> String {
        #"{"type":"event_msg","timestamp":\#(timestamp),"payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":0,"total_tokens":\#(total)}}}}"#
    }

    private func paddedSessionData(thread: String, turn: String, through total: Int64, padding: Int) -> Data {
        var lines = [#"{"type":"session_meta","payload":{"id":"\#(thread)"}}"#]
        lines.append(#"{"type":"task_started","timestamp":1784332801,"payload":{"turn_id":"\#(turn)"}}"#)
        lines.append(#"{"type":"turn_context","timestamp":1784332802,"payload":{"turn_id":"\#(turn)","model":"gpt-5.6-terra"}}"#)
        for value in 1...total {
            lines.append(paddedTokenLine(now: 1_784_332_802 + Int(value), total: value, padding: padding))
        }
        return Data(lines.joined(separator: "\n").utf8)
    }

    private func paddedTokenLine(now: Int, total: Int64, padding: Int) -> String {
        #"{"type":"event_msg","timestamp":\#(now),"private":"\#(String(repeating: "x", count: padding))","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":\#(total),"cached_input_tokens":0,"output_tokens":0,"total_tokens":\#(total)}}}}"#
    }

    private func makeDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("auv-accounting-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }
}
