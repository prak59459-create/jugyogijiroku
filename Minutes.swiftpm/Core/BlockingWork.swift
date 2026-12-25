import Foundation
import MinutesEngine

extension DispatchQueue {
    /// 終わるまで待たされる仕事を、この列で行う。
    /// async の仕事が使うスレッドは、コアの数しかない。そこで待つと、待っている相手も動けなくなり、全部が止まることがある。
    public func run<Value: Sendable>(_ work: @escaping @Sendable () throws -> Value) async throws -> Value {
        try await withCheckedThrowingContinuation { continuation in
            self.async { continuation.resume(with: Result { try autoreleasepool { try work() } }) }
        }
    }
}
