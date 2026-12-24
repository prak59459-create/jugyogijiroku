import Foundation

/// ZIP ファイルを作る。縮めずにそのまま入れる（Word のファイルと、授業を渡すファイルに使う）。
struct ZipWriter {
    private var data = Data()
    private var directory = Data()
    private var count = 0

    mutating func add(_ name: String, _ content: Data) {
        let nameBytes = Data(name.utf8), crc = CRC32.checksum(content), offset = UInt32(data.count)
        // ファイルの前に置く見出し
        data.append(le32(0x0403_4B50))
        data.append(le16(20))
        data.append(le16(0x0800))  // 名前は UTF-8
        data.append(le16(0))  // 縮めない
        data.append(le16(0))
        data.append(le16(0x21))  // 1980-01-01
        data.append(le32(crc))
        data.append(le32(UInt32(content.count)))
        data.append(le32(UInt32(content.count)))
        data.append(le16(UInt16(nameBytes.count)))
        data.append(le16(0))
        data.append(nameBytes)
        data.append(content)
        // 最後の目次
        directory.append(le32(0x0201_4B50))
        directory.append(le16(20))
        directory.append(le16(20))
        directory.append(le16(0x0800))
        directory.append(le16(0))
        directory.append(le16(0))
        directory.append(le16(0x21))
        directory.append(le32(crc))
        directory.append(le32(UInt32(content.count)))
        directory.append(le32(UInt32(content.count)))
        directory.append(le16(UInt16(nameBytes.count)))
        directory.append(le16(0))
        directory.append(le16(0))
        directory.append(le16(0))
        directory.append(le16(0))
        directory.append(le32(0))
        directory.append(le32(offset))
        directory.append(nameBytes)
        count += 1
    }

    func finish() -> Data {
        var result = data
        result.append(directory)
        result.append(le32(0x0605_4B50))
        result.append(le16(0))
        result.append(le16(0))
        result.append(le16(UInt16(count)))
        result.append(le16(UInt16(count)))
        result.append(le32(UInt32(directory.count)))
        result.append(le32(UInt32(data.count)))
        result.append(le16(0))
        return result
    }

    private func le16(_ value: UInt16) -> Data { Data([UInt8(value & 0xFF), UInt8(value >> 8)]) }
    private func le32(_ value: UInt32) -> Data {
        var bytes = le16(UInt16(value & 0xFFFF))
        bytes.append(le16(UInt16(value >> 16)))
        return bytes
    }
}

/// ZipWriter で作った、縮めていない ZIP を読む
enum ZipReader {
    enum Failure: Error {
        case broken, compressed
    }

    static func entries(_ data: Data) throws -> [String: Data] {
        let bytes = [UInt8](data)
        func u16(_ at: Int) throws -> Int {
            guard at + 2 <= bytes.count else { throw Failure.broken }
            let low = Int(bytes[at]), high = Int(bytes[at + 1])
            return low | (high << 8)
        }
        func u32(_ at: Int) throws -> Int {
            guard at + 4 <= bytes.count else { throw Failure.broken }
            let low = try u16(at), high = try u16(at + 2)
            return low | (high << 16)
        }
        // 最後の目次の場所を、後ろから探す
        let mark: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        guard bytes.count >= 22 else { throw Failure.broken }
        let last = bytes.count - 22, first = max(0, bytes.count - 65_557)
        guard let end = stride(from: last, through: first, by: -1).first(where: { at in bytes[at] == mark[0] && bytes[at..<(at + 4)].elementsEqual(mark) })
        else { throw Failure.broken }
        let total = try u16(end + 10)
        var at = try u32(end + 16)
        var entries: [String: Data] = [:]
        for _ in 0..<total {
            guard try u32(at) == 0x0201_4B50 else { throw Failure.broken }
            let method = try u16(at + 10), size = try u32(at + 20), nameLength = try u16(at + 28)
            let extra = try u16(at + 30), comment = try u16(at + 32), offset = try u32(at + 42)
            guard at + 46 + nameLength <= bytes.count else { throw Failure.broken }
            let name = String(decoding: bytes[(at + 46)..<(at + 46 + nameLength)], as: UTF8.self)
            guard method == 0 else { throw Failure.compressed }
            guard try u32(offset) == 0x0403_4B50 else { throw Failure.broken }
            let nameSize = try u16(offset + 26), extraSize = try u16(offset + 28)
            let start = offset + 30 + nameSize + extraSize
            guard start + size <= bytes.count else { throw Failure.broken }
            entries[name] = Data(bytes[start..<(start + size)])
            at += 46 + nameLength + extra + comment
        }
        return entries
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { index in
        var value = UInt32(index)
        for _ in 0..<8 { value = value & 1 == 1 ? 0xEDB8_8320 ^ (value >> 1) : value >> 1 }
        return value
    }

    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        table.withUnsafeBufferPointer { table in
            data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
                for byte in bytes { crc = table[Int((crc ^ UInt32(byte)) & 0xFF)] ^ (crc >> 8) }
            }
        }
        return crc ^ 0xFFFF_FFFF
    }
}
