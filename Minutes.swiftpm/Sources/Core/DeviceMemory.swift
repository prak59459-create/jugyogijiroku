import Foundation
#if os(iOS)
import os
#endif

enum DeviceMemory {
    /// iPadOS に終了させられるまでの残り。測れない時は nil。
    static var budget: MemoryBudget? {
        #if os(iOS)
        let available = Int64(os_proc_available_memory())
        // 上限は端末の半分ほど
        return available > 0 ? MemoryBudget(available: available, appLimit: Int64(ProcessInfo.processInfo.physicalMemory / 2)) : nil
        #else
        return nil
        #endif
    }
}
