import ClaudeBrowserBridgeProtocol
import Foundation

/// Strict decoder for the allowlisted Grok and Jimeng observations: a few
/// bounded figures, an optional reset time and nothing else.
public enum BrowserPageMessageDecoder {
    private static let envelopeKeys: Set<String> = [
        "kind", "schemaVersion", "sourceID", "browserFamily", "routeState", "requestID", "observationID", "observation",
    ]
    private static let requiredObservationKeys: Set<String> = [
        "buckets", "observedAt", "extractorSchemaVersion", "sourceLayoutVersion",
    ]

    public static func decode<Observation: BrowserPageObservation>(
        _ data: Data, as _: Observation.Type = Observation.self
    ) throws -> BrowserPageEnvelope<Observation> {
        guard !data.isEmpty else { throw ClaudeBrowserBridgeError.messageEmpty }
        guard data.count <= ClaudeBrowserBridgeContract.maximumMessageBytes else {
            throw ClaudeBrowserBridgeError.messageTooLarge
        }
        guard let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let observation = envelope["observation"] as? [String: Any],
              let buckets = observation["buckets"] as? [[String: Any]]
        else { throw ClaudeBrowserBridgeError.invalidTopLevel }
        try requireKeys(envelope, allowed: envelopeKeys, required: envelopeKeys)
        try requireKeys(observation, allowed: requiredObservationKeys.union(["planLabel"]), required: requiredObservationKeys)
        for bucket in buckets {
            try requireKeys(bucket, allowed: Observation.bucketKeys, required: Observation.requiredBucketKeys)
        }
        let decoded: BrowserPageEnvelope<Observation>
        do {
            decoded = try JSONDecoder().decode(BrowserPageEnvelope<Observation>.self, from: data)
        } catch {
            throw ClaudeBrowserBridgeError.malformedJSON
        }
        try validate(decoded)
        return decoded
    }

    public static func validate<Observation: BrowserPageObservation>(
        _ envelope: BrowserPageEnvelope<Observation>
    ) throws {
        let observation = envelope.observation
        guard envelope.kind == Observation.messageKind,
              envelope.schemaVersion == 1,
              envelope.sourceID == Observation.sourceID,
              envelope.browserFamily == .safari,
              envelope.routeState == .verifiedUsage,
              UUID(uuidString: envelope.requestID) != nil,
              UUID(uuidString: envelope.observationID) != nil,
              observation.extractorSchemaVersion == 1,
              observation.sourceLayoutVersion == 1,
              observation.isWithinBounds
        else { throw ClaudeBrowserBridgeError.invalidContract }
        guard observation.resetTimes.allSatisfy(isTimestamp) else { throw ClaudeBrowserBridgeError.invalidReset }
        guard isTimestamp(observation.observedAt) else { throw ClaudeBrowserBridgeError.invalidTimestamp }
    }

    private static func isTimestamp(_ value: String) -> Bool {
        guard value.utf8.count <= 64 else { return false }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value) != nil || ISO8601DateFormatter().date(from: value) != nil
    }

    private static func requireKeys(_ dictionary: [String: Any], allowed: Set<String>, required: Set<String>) throws {
        let keys = Set(dictionary.keys)
        if let unexpected = keys.subtracting(allowed).sorted().first {
            throw ClaudeBrowserBridgeError.unexpectedField(unexpected)
        }
        if let missing = required.subtracting(keys).sorted().first {
            throw ClaudeBrowserBridgeError.missingField(missing)
        }
    }
}
