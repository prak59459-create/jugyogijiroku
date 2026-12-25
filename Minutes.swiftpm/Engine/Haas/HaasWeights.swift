import Foundation

/// GGUF の中の重み。ファイルをメモリに対応づけておき、計算する所だけを Float に戻して使う。
public class HaasWeights: @unchecked Sendable {
    /// 計算する時に Float に戻す行列
    struct Matrix {
        var source: UnsafeRawPointer
        var type: GGUFTensorType
        var rows: Int
        var columns: Int

        var count: Int { rows * columns }

        func unpack(rows range: Range<Int>, into out: UnsafeMutablePointer<Float>) {
            let block = type.block
            HaasWeights.unpack(type, source + range.lowerBound * columns / block.elements * block.bytes, count: range.count * columns, into: out)
        }
    }

    public let file: GGUFFile
    private let mapped: MappedFile

    init(url: URL, file: GGUFFile) throws {
        self.file = file
        mapped = try MappedFile(url: url)
    }

    // MARK: 重み

    /// 小さな重み。ファイルの中の値をそのまま指す。
    public func vector(_ name: String, count: Int) throws -> UnsafePointer<Float> {
        let (source, type) = try find(name, count: count)
        guard type == .f32, Int(bitPattern: source) % MemoryLayout<Float>.alignment == 0 else { throw GGUFError.unsupportedTensorType(type.name) }
        return source.assumingMemoryBound(to: Float.self)
    }

    func matrix(_ name: String, rows: Int, columns: Int) throws -> Matrix {
        let (source, type) = try find(name, count: rows * columns)
        guard [.f32, .f16, .q8_0].contains(type), columns % type.block.elements == 0 else { throw GGUFError.unsupportedTensorType(type.name) }
        return Matrix(source: source, type: type, rows: rows, columns: columns)
    }

    /// 重みを Float に戻して書く
    public func read(_ name: String, count: Int, into out: UnsafeMutablePointer<Float>) throws {
        try matrix(name, rows: 1, columns: count).unpack(rows: 0..<1, into: out)
    }

    /// Float に戻した重み
    public func values(_ name: String, count: Int) throws -> HaasBuffer {
        let buffer = HaasBuffer(count)
        try read(name, count: count, into: buffer.pointer)
        return buffer
    }

    /// Float に戻して、行と列を入れ替えた重み（columns × rows）
    func transposed(_ name: String, rows: Int, columns: Int) throws -> HaasBuffer {
        let buffer = try values(name, count: rows * columns), turned = HaasBuffer(rows * columns)
        withExtendedLifetime(buffer) {
            HaasMath.transpose(buffer.pointer, rows: rows, columns: columns, into: turned.pointer)
        }
        return turned
    }

    private func find(_ name: String, count: Int) throws -> (UnsafeRawPointer, GGUFTensorType) {
        guard let tensor = file.tensor(name) else { throw GGUFError.missingTensor(name) }
        guard let type = tensor.type, let bytes = tensor.byteCount, tensor.elementCount == count else { throw GGUFError.invalid(name) }
        let offset = file.fileOffset(of: tensor)
        guard offset + bytes <= mapped.count else { throw GGUFError.truncated(needed: offset + bytes) }
        return (mapped.pointer + offset, type)
    }

    private static func unpack(_ type: GGUFTensorType, _ source: UnsafeRawPointer, count: Int, into out: UnsafeMutablePointer<Float>) {
        switch type {
        case .q8_0: HaasMath.unpackQ8(source, count: count, into: out)
        case .f16: HaasMath.unpackHalf(source, count: count, into: out)
        default: memcpy(out, source, count * MemoryLayout<Float>.size)
        }
    }
}
