import Foundation
import MinutesEngine
#if os(iOS)
import os
#endif

public enum DeviceMemory {
    /// iPadOS に終了させられるまでの残り。測れない時は nil。
    public static var budget: MemoryBudget? {
        #if os(iOS)
        let available = Int64(os_proc_available_memory())
        // 上限は端末の半分ほど
        return available > 0 ? MemoryBudget(available: available, appLimit: Int64(ProcessInfo.processInfo.physicalMemory / 2)) : nil
        #else
        return nil
        #endif
    }

    /// アプリが使っているメモリ（バイト）。ファイルのまま読んでいるモデルの重みは入らない。
    public static var used: Int64 {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) { pointer in
            pointer.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int64(info.phys_footprint) : 0
    }
}
