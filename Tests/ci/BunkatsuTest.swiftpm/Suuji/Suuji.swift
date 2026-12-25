import Foundation

public struct Suuji {
    public let value: Int

    public init(_ value: Int) {
        self.value = value
    }

    public func times(_ other: Int) -> Int {
        value * other
    }
}
