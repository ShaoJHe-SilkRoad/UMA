import Compression
import Foundation
import zlib

/// Just enough of the zip format for a theme: a handful of pictures that are
/// small already, and one page of settings. Names are only ever compared,
/// never used as a place on the disk.
enum AUVThemeZip {
    struct Entry { var name: String; var data: Data }

    /// So much at most, however small the file itself is.
    static let most = 200_000_000, mostInOne = 40_000_000, mostEntries = 600

    static func isZip(_ data: Data) -> Bool { data.starts(with: [0x50, 0x4B, 0x03, 0x04]) }

    /// Nothing is packed any smaller: the pictures would not get any.
    static func pack(_ entries: [Entry]) -> Data {
        var out = Data(), list = Data()
        for entry in entries {
            let name = Data(entry.name.utf8), size = UInt32(entry.data.count), sum = crc(entry.data), start = UInt32(out.count)
            // 1 January 2026, so that the same theme is always the same file.
            let both = little(UInt16(20)) + little(UInt16(0x0800)) + little(UInt16(0)) + little(UInt16(0)) + little(UInt16(0x5C21))
                + little(sum) + little(size) + little(size) + little(UInt16(name.count)) + little(UInt16(0))
            out += little(UInt32(0x0403_4B50)) + both + name + entry.data
            list += little(UInt32(0x0201_4B50)) + little(UInt16(20)) + both + little(UInt16(0)) + little(UInt16(0)) + little(UInt16(0))
                + little(UInt32(0)) + little(start) + name
        }
        let start = UInt32(out.count), count = UInt16(entries.count)
        return out + list + little(UInt32(0x0605_4B50)) + little(UInt16(0)) + little(UInt16(0)) + little(count) + little(count)
            + little(UInt32(list.count)) + little(start) + little(UInt16(0))
    }

    /// Every file in it, or nil where it is broken or far too large.
    static func open(_ data: Data) -> [Entry]? {
        let data = data.startIndex == 0 ? data : Data(data)
        guard data.count >= 22, isZip(data) else { return nil }
        func number(_ at: Int, _ count: Int) -> Int? {
            guard at >= 0, at + count <= data.count else { return nil }
            return (0..<count).reduce(0) { $0 | Int(data[at + $1]) << (8 * $1) }
        }
        // The list is at the end, before a remark of any length.
        var end = data.count - 22
        while end >= max(0, data.count - 65_600), number(end, 4) != 0x0605_4B50 { end -= 1 }
        guard number(end, 4) == 0x0605_4B50, let count = number(end + 10, 2), count <= mostEntries, var at = number(end + 16, 4) else { return nil }
        var out: [Entry] = [], total = 0
        for _ in 0..<count {
            guard number(at, 4) == 0x0201_4B50, let flags = number(at + 8, 2), let method = number(at + 10, 2), let sum = number(at + 16, 4),
                  let packed = number(at + 20, 4), let size = number(at + 24, 4), let nameLength = number(at + 28, 2), let extra = number(at + 30, 2),
                  let remark = number(at + 32, 2), let start = number(at + 42, 4), at + 46 + nameLength <= data.count else { return nil }
            let bytes = data.subdata(in: at + 46..<at + 46 + nameLength)
            at += 46 + nameLength + extra + remark
            // Older archives write Chinese names in GB 18030.
            guard let name = String(data: bytes, encoding: .utf8) ?? String(data: bytes, encoding: .init(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))) else { continue }
            if name.hasSuffix("/") || size == 0 { continue }
            total += size
            guard flags & 1 == 0, size <= mostInOne, total <= most, number(start, 4) == 0x0403_4B50,
                  let n = number(start + 26, 2), let e = number(start + 28, 2) else { return nil }
            let from = start + 30 + n + e
            guard from + packed <= data.count else { return nil }
            let body = data.subdata(in: from..<from + packed)
            guard let whole = method == 0 && packed == size ? body : method == 8 ? inflated(body, size) : nil, crc(whole) == UInt32(sum) else { return nil }
            out.append(Entry(name: name, data: whole))
        }
        return out
    }

    private static func inflated(_ data: Data, _ size: Int) -> Data? {
        var out = Data(count: size)
        let made = out.withUnsafeMutableBytes { target in
            data.withUnsafeBytes { source in
                guard let to = target.bindMemory(to: UInt8.self).baseAddress, let from = source.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_decode_buffer(to, size, from, data.count, nil, COMPRESSION_ZLIB)
            }
        }
        return made == size ? out : nil
    }

    private static func crc(_ data: Data) -> UInt32 {
        data.withUnsafeBytes { UInt32(truncatingIfNeeded: crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt(data.count))) }
    }

    private static func little<Value: FixedWidthInteger>(_ value: Value) -> Data { withUnsafeBytes(of: value.littleEndian) { Data($0) } }
}
