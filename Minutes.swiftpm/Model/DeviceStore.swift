import Foundation
import Metal
import MinutesCore
import Observation
import UIKit
import MinutesEngine

/// 処理にかかった時間とメモリを測り、この iPad での記録としてファイルに置いておく
@MainActor @Observable
public final class DeviceStore {
    public private(set) var record: DeviceRecord

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var stage = DeviceRecord.Stage.loading
    @ObservationIgnored private var since = Date()

    init(data: URL) {
        file = data.appending(path: "device.json")
        record = JSONFile.readOrSetAside(DeviceRecord.self, at: file).value ?? DeviceRecord()
    }

    /// iPad の記録を変えて、すぐにファイルに書く。次の瞬間に落ちても残る。
    @discardableResult
    public func change<T>(_ edit: (inout DeviceRecord) -> T) -> T {
        let result = edit(&record)
        try? JSONFile.write(record, to: file)
        return result
    }

    // MARK: いましている処理

    public func begin(_ run: DeviceRecord.Run) {
        (stage, since) = (.loading, Date())
        change { $0.current = run }
        Journal.write("\(run.kind.label)を始める: \(run.engine)、長さ \(Int(run.length))\(run.isContinued ? "、続きから" : "")")
    }

    /// 次の段階へ進んだ時に呼ぶ。同じ段階なら、使っているメモリだけを確かめる。
    public func move(to next: DeviceRecord.Stage) {
        measure()
        guard next != stage, record.current != nil else { return }
        let now = Date()
        change { $0.current?.stages[stage, default: 0] += now.timeIntervalSince(since) }
        (stage, since) = (next, now)
    }

    private func measure() {
        guard let run = record.current else { return }
        let used = DeviceMemory.used, rest = DeviceMemory.budget?.available
        // 細かい変わり方では書き直さない
        guard used > run.peak + 20_000_000 || (rest ?? .max) < (run.least ?? .max) - 20_000_000 || (PowerState.isHot && !run.isHot) else { return }
        change { record in
            record.current?.peak = max(used, run.peak)
            record.current?.least = [rest, run.least].compactMap { $0 }.min()
            if PowerState.isHot { record.current?.isHot = true }
        }
    }

    public func finish(_ end: DeviceRecord.Run.End, written: Int = 0) {
        guard record.current != nil else { return }
        let time = Date().timeIntervalSince(since)
        change { record in
            record.current?.stages[stage, default: 0] += time
            record.current?.written = written
            record.finish(end)
        }
        if let run = record.runs.first { Journal.write("\(run.kind.label)の終わり: \(DeviceStore.summary(run))") }
    }

    func setAway(_ isAway: Bool) {
        guard let run = record.current, run.isAway != isAway else { return }
        change { $0.current?.isAway = isAway }
    }

    /// 残り時間の言葉。まだ分からない時は nil。
    public func left(ratio: Double?) -> String? {
        guard let run = record.current else { return nil }
        return record.left(for: run, at: stage, ratio: ratio, spent: Date().timeIntervalSince(since)).map(DeviceRecord.label(left:))
    }

    // MARK: 見せる

    public static func summary(_ run: DeviceRecord.Run) -> String {
        let names: [DeviceRecord.Stage: String] = [
            .loading: "準備", .hearing: "聞く", .telling: "見分ける", .again: "聞き直す", .reading: "読む", .thinking: "考える", .writing: "書く",
        ]
        let times = run.kind.stages.compactMap { stage in run.stages[stage].map { "\(names[stage] ?? "")\(Int($0))秒" } }
        var parts = [run.end.label, times.joined(separator: "・")]
        if run.kind == .hearing, run.seconds > 0 { parts.append("録音の\((run.length / run.seconds).formatted(.number.precision(.fractionLength(1))))倍の速さ") }
        if run.peak > 0 { parts.append("メモリ \(size(run.peak))") }
        if let least = run.least { parts.append("残り \(size(least))") }
        if run.isHot { parts.append("熱くなった") }
        return parts.joined(separator: "、")
    }

    public static func size(_ bytes: Int64) -> String { ByteCountFormatStyle(style: .file).format(bytes) }

    /// iPad の種類（「iPad15,7」など）
    public static var model: String {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { bytes in String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self) }
    }

    /// 端末内のモデルを速く動かすのに要る GPU があるか（A14 から後）
    public static let hasGPU = MTLCreateSystemDefaultDevice()?.supportsFamily(.apple7) == true
}
