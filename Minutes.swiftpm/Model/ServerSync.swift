import Foundation
import MinutesCore

extension AppModel {
    /// 同期の後に、時間割と辞書と文字起こしを送り、AI からの届け物を受け取る
    func syncExtras(_ client: SyncClient) async {
        do {
            let version = try await client.version()
            serverVersion = version
            guard version >= ServerFeatures.version else { return }
            try await sendProfile(client)
            try await sendTranscripts(client)
            try await receiveInbox(client)
        } catch {
            // 議事録の同期は済んでいる。残りは次の同期でやり直す。
            syncProblem = error.localizedDescription
        }
    }

    public var isServerOutdated: Bool { (serverVersion ?? ServerFeatures.version) < ServerFeatures.version }

    private func sendProfile(_ client: SyncClient) async throws {
        let table = ProfileSnapshot.table(settings.timetable)
        let glossary = ProfileSnapshot.glossary(settings.glossary)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let key = try encoder.encode(ProfileSnapshot.Body(timetable: table, glossary: glossary)).base64EncodedString()
        guard UserDefaults.standard.string(forKey: "sentProfile") != key else { return }
        try await client.saveProfile(timetable: table, glossary: glossary)
        UserDefaults.standard.set(key, forKey: "sentProfile")
    }

    /// 文字起こしが変わった授業だけを送る。消した授業の文字起こしは、サーバーからも消す。
    private func sendTranscripts(_ client: SyncClient) async throws {
        var sent = UserDefaults.standard.dictionary(forKey: "sentTranscripts") as? [String: Double] ?? [:]
        func remember() { UserDefaults.standard.set(sent, forKey: "sentTranscripts") }
        for id in sent.keys where lessons.lessons[id] == nil || !settings.sendsTranscripts {
            try await client.removeTranscript(id)
            sent[id] = nil
            remember()
        }
        guard settings.sendsTranscripts else { return }
        for (id, lesson) in lessons.lessons where lesson.stage == .transcribed || lesson.stage == .summarized {
            guard let url = lessons.transcriptURL(id),
                  let stamp = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate?.timeIntervalSince1970,
                  sent[id] != stamp, let transcript = lessons.transcript(id), !transcript.isEmpty
            else { continue }
            // 文字起こしにだけ出てくる名前も、伏せる前に覚える
            try library.updateNames { names in transcript.utterances.forEach { names.detect(in: $0.text) } }
            let text = TranscriptText.plain(transcript, names: library.names)
            try await client.saveTranscript(id, date: lesson.date, subject: lesson.subject, text: String(text.prefix(590_000)))
            sent[id] = stamp
            remember()
        }
    }

    /// AI が作ったカード、時間割の直し、辞書の言葉を入れる
    private func receiveInbox(_ client: SyncClient) async throws {
        var notes: [String] = []
        for item in try await client.inbox() {
            switch item.content {
            case .cards(let payload):
                let minutes = payload.minutesId.flatMap { library.minutes[$0] }
                let count = try study.add(InboxApplier.cards(payload, minutes: minutes))
                if count > 0 { notes.append("カードを\(count)枚") }
            case .timetable(let change):
                var timetable = settings.timetable
                if InboxApplier.apply(change, to: &timetable) {
                    settings.timetable = timetable
                    let week = change.week == "B" ? "B週の" : ""
                    notes.append("時間割（\(week)\(change.weekday) \(change.period)限: \(change.subject.isEmpty ? "なし" : change.subject)）")
                }
            case .glossary(let payload):
                var glossary = settings.glossary
                let count = InboxApplier.apply(payload, to: &glossary)
                settings.glossary = glossary
                if count > 0 { notes.append("辞書の言葉を\(count)個") }
            case .unknown:
                break
            }
            try await client.removeFromInbox(item.id)
        }
        if !notes.isEmpty { trouble = Trouble("AI が\(notes.joined(separator: "、"))を入れました。") }
    }

    /// クラスに見せるページを作る。名前は伏せる。
    public func shareToClass(_ id: String, password: String, days: Int) async throws -> URL {
        guard let client else { throw SyncError.unauthorized }
        guard let minutes = library.minutes[id] else { throw ExportFailure.noMinutes }
        if try await client.version() < ServerFeatures.version { throw ServerFailure.outdated }
        try library.updateNames { $0.detect(in: minutes.body) }
        let title = "\(minutes.date.label) \(minutes.subject)「\(minutes.title)」"
        return try await client.share(title: title, body: library.names.mask(minutes.body), password: password, days: days)
    }
}

enum ServerFailure: LocalizedError {
    case outdated

    var errorDescription: String? {
        "サーバーが古いため使えません。設定の「MCP」の案内のとおりに、サーバーを新しくしてください。"
    }
}
