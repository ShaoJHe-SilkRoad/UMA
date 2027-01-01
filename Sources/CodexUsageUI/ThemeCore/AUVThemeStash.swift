import Compression
import CoreGraphics
import CryptoKit
import Foundation
import IOSurface
import QuartzCore

/// Pictures as they were worked out, on this device's disk. What is not on
/// the screen need not stay in memory then: read back, one is there in a
/// millisecond or two, where making it anew takes a tenth of a second.
///
/// A theme's pictures never change under their name, so what was made from
/// them stays right; another build of AUV may draw differently and starts
/// afresh. The system may empty the folder whenever it wants the room.
enum AUVThemeStash {
    /// Nil, and nothing is read or written: in widgets and in tests.
    nonisolated(unsafe) private(set) static var folder: URL?
    private static let queue = DispatchQueue(label: "auv.theme.stash", qos: .utility)
    private static let mark: UInt32 = 0x4155_5631
    /// On the disk, all together.
    static let room = 90_000_000

    static func open(in root: URL?) {
        guard let root else { folder = nil; return }
        // One build from another, also where they have the same number.
        let info = Bundle.main.infoDictionary, made = Bundle.main.executableURL.flatMap { try? $0.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate }
        let name = "\(info?["CFBundleVersion"] as? String ?? "0")-\(Int(made?.timeIntervalSince1970 ?? 0))"
        let all = root.appendingPathComponent("AUVPictures", isDirectory: true), own = all.appendingPathComponent(name, isDirectory: true)
        guard (try? FileManager.default.createDirectory(at: own, withIntermediateDirectories: true)) != nil else { folder = nil; return }
        folder = own
        queue.async {
            for old in (try? FileManager.default.contentsOfDirectory(at: all, includingPropertiesForKeys: nil)) ?? [] where old.lastPathComponent != name {
                try? FileManager.default.removeItem(at: old)
            }
            prune(own, to: room)
        }
    }

    static func close() { queue.sync {}; folder = nil }
    static func wait() { queue.sync {} }

    /// Those read least lately go first.
    private static func prune(_ folder: URL, to room: Int) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let files = ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: Array(keys))) ?? []).compactMap { url in
            (try? url.resourceValues(forKeys: keys)).map { (url, $0.contentModificationDate ?? .distantPast, $0.fileSize ?? 0) }
        }
        var all = files.reduce(0) { $0 + $1.2 }
        for (url, _, size) in files.sorted(by: { $0.1 < $1.1 }) {
            guard all > room else { return }
            try? FileManager.default.removeItem(at: url)
            all -= size
        }
    }

    private static func file(_ key: String, _ kind: String) -> URL? {
        folder?.appendingPathComponent(SHA256.hash(data: Data(key.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined() + "." + kind)
    }

    /// The same at every launch, as `hashValue` is not.
    static func stable(_ text: String) -> Int { Int(truncatingIfNeeded: text.utf8.reduce(0xcbf2_9ce4_8422_2325 as UInt64) { ($0 ^ UInt64($1)) &* 0x100_0000_01b3 }) }
    static func stable(_ theme: AUVTheme) -> Int {
        let maker = JSONEncoder()
        maker.outputFormatting = .sortedKeys
        return (try? maker.encode(theme)).map { stable(String(decoding: $0, as: UTF8.self)) } ?? theme.hashValue
    }

    // MARK: Pictures

    static func has(_ key: String) -> Bool { file(key, "pic").map { FileManager.default.fileExists(atPath: $0.path) } ?? false }

    /// The ones kept under `key`, or those `make` gives, which are then kept.
    static func images(_ key: String, _ make: () -> [CGImage]) -> [CGImage] {
        if let known = load(key) { return known.images }
        let made = make()
        save(key, made)
        return made
    }

    /// `extra` is a number that goes with them.
    static func load(_ key: String) -> (images: [CGImage], extra: Int)? {
        guard let url = file(key, "pic"), let data = try? Data(contentsOf: url, options: .alwaysMapped), data.count > 12 else { return nil }
        let found: (images: [CGImage], extra: Int)? = data.withUnsafeBytes { raw in
            func number(_ at: Int) -> Int? { at >= 0 && at + 4 <= raw.count ? Int(Int32(bitPattern: raw.loadUnaligned(fromByteOffset: at, as: UInt32.self))) : nil }
            guard number(0) == Int(mark), let count = number(4), (1...64).contains(count), let extra = number(8) else { return nil }
            var images: [CGImage] = [], head = 12, body = 12 + count * 16
            for _ in 0..<count {
                guard let w = number(head), let h = number(head + 4), let row = number(head + 8), let length = number(head + 12),
                      (1...8192).contains(w), (1...8192).contains(h), row >= w * 4, length > 0, body + length <= raw.count,
                      let surface = AUVThemeOneCopy.surface(w, h), surface.bytesPerRow == row else { return nil }
                surface.lock(options: [], seed: nil)
                let got = compression_decode_buffer(surface.baseAddress.assumingMemoryBound(to: UInt8.self), row * h,
                                                    raw.baseAddress!.advanced(by: body).assumingMemoryBound(to: UInt8.self), length, nil, COMPRESSION_LZ4)
                surface.unlock(options: [], seed: nil)
                guard got == row * h, let image = AUVThemeOneCopy.image(over: surface) else { return nil }
                images.append(image)
                head += 16
                body += length
            }
            return (images, extra)
        }
        guard let found else { try? FileManager.default.removeItem(at: url); return nil }
        // So that what is in use stays.
        queue.async { try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: url.path) }
        return found
    }

    static func save(_ key: String, _ images: [CGImage], extra: Int = 0) {
        guard let url = file(key, "pic") else { return }
        let surfaces = images.compactMap { AUVThemeOneCopy.surface($0) ?? AUVThemeOneCopy.surface(AUVThemeOneCopy.always($0)) }
        guard !surfaces.isEmpty, surfaces.count == images.count else { return }
        nonisolated(unsafe) let all = surfaces
        queue.async {
            autoreleasepool {
                var head = Data(), body = Data()
                func put(_ value: Int) { withUnsafeBytes(of: UInt32(bitPattern: Int32(truncatingIfNeeded: value))) { head.append(contentsOf: $0) } }
                put(Int(mark)); put(all.count); put(extra)
                for surface in all {
                    let size = surface.bytesPerRow * surface.height, most = size + size / 16 + 1024
                    var packed = Data(count: most)
                    surface.lock(options: .readOnly, seed: nil)
                    let length = packed.withUnsafeMutableBytes { compression_encode_buffer($0.baseAddress!.assumingMemoryBound(to: UInt8.self), most, surface.baseAddress.assumingMemoryBound(to: UInt8.self), size, nil, COMPRESSION_LZ4) }
                    surface.unlock(options: .readOnly, seed: nil)
                    guard length > 0 else { return }
                    put(surface.width); put(surface.height); put(surface.bytesPerRow); put(length)
                    body.append(packed.prefix(length))
                }
                try? (head + body).write(to: url, options: .atomic)
            }
        }
    }

    // MARK: Numbers

    /// What was measured on a picture.
    static func value<Value: Codable>(_ key: String, _ make: () -> Value?) -> Value? {
        let url = file(key, "json")
        if let url, let data = try? Data(contentsOf: url), let known = try? JSONDecoder().decode(Value.self, from: data) { return known }
        let made = make()
        if let url, let made, let data = try? JSONEncoder().encode(made) { queue.async { try? data.write(to: url, options: .atomic) } }
        return made
    }
}

/// Pictures that may be on the screen. Let go, they are still found as long
/// as something shows them, and never made a second time beside themselves.
final class AUVThemeLoan {
    private final class One {
        weak var surface: IOSurface?
        /// One without a surface of its own is small, and stays.
        let small: CGImage?
        init(_ image: CGImage) { surface = AUVThemeOneCopy.surface(image); small = surface == nil ? image : nil }
        var image: CGImage? { small ?? surface.flatMap(AUVThemeOneCopy.image(over:)) }
    }
    private let all: [One]
    private var held: [CGImage]?
    private var used = CACurrentMediaTime()
    let bytes: Int

    init(_ images: [CGImage]) {
        (all, held) = (images.map(One.init), images)
        bytes = images.reduce(0) { $0 + $1.bytesPerRow * $1.height }
    }
    /// Nil once one of them is gone.
    var images: [CGImage]? {
        used = CACurrentMediaTime()
        if let held { return held }
        let found = all.compactMap(\.image)
        return found.count == all.count ? found : nil
    }
    var isHeld: Bool { held != nil }
    /// Something still has it, here or on the screen.
    var isThere: Bool { held != nil || all.allSatisfy { $0.small != nil || $0.surface != nil } }
    /// Unless it was asked for within the last `seconds`.
    func letGo(unused seconds: Double = 0) { if CACurrentMediaTime() - used >= seconds { held = nil } }
}

/// Every few seconds, as long as pictures are made, those nobody asked for
/// meanwhile go. What is on the screen has its own hold on its pictures.
@MainActor
enum AUVThemeRest {
    static let after = 4.0
    private static var task: Task<Void, Never>?
    private static var last = 0.0
    /// What each platform keeps besides; told how long a picture may have lain.
    static var also: [@MainActor (Double) -> Void] = []

    /// Cheap enough for every frame of a moving card.
    static func touched() {
        last = CACurrentMediaTime()
        guard task == nil else { return }
        task = Task {
            var isOver = false
            while !isOver {
                try? await Task.sleep(for: .seconds(after + 0.1))
                if Task.isCancelled { return }
                isOver = CACurrentMediaTime() - last >= after
                tidy(after)
            }
            task = nil
            malloc_zone_pressure_relief(nil, 0)
        }
    }

    static func now() {
        tidy(0)
        malloc_zone_pressure_relief(nil, 0)
    }

    private static func tidy(_ seconds: Double) {
        AUVPosterStore.letGo(unused: seconds)
        AUVThemePainter.letGoSprites(unused: seconds)
        for more in also { more(seconds) }
    }
}
