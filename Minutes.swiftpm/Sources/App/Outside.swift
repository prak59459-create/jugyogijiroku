import CoreTransferable
import EventKit
import EventKitUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers
import UserNotifications
import Vision

/// 宿題の締切を、iPad の通知で知らせる
enum DeadlineNotifier {
    private static let prefix = "hw-"

    static func update(_ homework: [Homework], isOn: Bool) async {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)
        let alarms = DeadlineAlarms.plan(homework)
        guard isOn, !alarms.isEmpty, (try? await center.requestAuthorization(options: [.alert, .sound])) == true else { return }
        for alarm in alarms {
            let content = UNMutableNotificationContent()
            content.title = alarm.title
            content.body = alarm.body
            content.sound = .default
            let parts = Day.calendar.dateComponents([.year, .month, .day, .hour, .minute], from: alarm.date)
            let request = UNNotificationRequest(identifier: alarm.id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: parts, repeats: false))
            try? await center.add(request)
        }
    }
}

/// 宿題を「リマインダー」に入れる
enum ReminderMaker {
    enum Failure: Guided {
        case denied, noList

        var errorDescription: String? {
            switch self {
            case .denied: "リマインダーを使うことが許可されていません。設定アプリの Playgrounds で許可してください。"
            case .noList: "リマインダーのリストがありません。「リマインダー」でリストを作ってください。"
            }
        }

        var step: NextStep? { self == .denied ? .permission : nil }
    }

    /// 入れた数を返す
    static func add(_ homework: [Homework]) async throws -> Int {
        let store = EKEventStore()
        guard try await store.requestFullAccessToReminders() else { throw Failure.denied }
        guard let list = store.defaultCalendarForNewReminders() else { throw Failure.noList }
        for item in homework {
            let reminder = EKReminder(eventStore: store)
            reminder.title = "\(item.subject): \(item.text)"
            reminder.calendar = list
            if let due = item.due { reminder.dueDateComponents = Day.calendar.dateComponents([.year, .month, .day], from: due.date) }
            try store.save(reminder, commit: false)
        }
        try store.commit()
        return homework.count
    }
}

/// 「カレンダー」の予定を作る画面。許可を聞かずに、本人が確かめてから入れる。
struct CalendarEditor: UIViewControllerRepresentable {
    var title: String
    var day: Day
    var note: String
    var onFinish: () -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore(), event = EKEvent(eventStore: store)
        event.title = title
        event.isAllDay = true
        event.startDate = day.date
        event.endDate = day.date
        event.notes = note
        let controller = EKEventEditViewController()
        controller.eventStore = store
        controller.event = event
        controller.editViewDelegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: EKEventEditViewController, context: Context) {}

    /// EKEventEditViewDelegate は、メインスレッドに決まっていない
    final class Coordinator: NSObject, EKEventEditViewDelegate {
        let onFinish: () -> Void

        init(onFinish: @escaping () -> Void) { self.onFinish = onFinish }

        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { onFinish() }
    }
}

/// 宿題とテストを、まとめてカレンダーに読み込むファイル
struct CalendarExport: Transferable {
    var events: [CalendarFile.Event]

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: UTType(filenameExtension: "ics") ?? .calendarEvent) { export in
            let file = FileManager.default.temporaryDirectory.appending(path: "宿題とテスト.ics")
            try Data(CalendarFile.text(export.events).utf8).write(to: file, options: .atomic)
            return SentTransferredFile(file)
        }
    }
}

/// カメラで写真を撮る
struct CameraPicker: UIViewControllerRepresentable {
    var onPick: (UIImage?) -> Void

    static var isAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    func makeCoordinator() -> Coordinator { Coordinator(onPick: onPick) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onPick: (UIImage?) -> Void

        init(onPick: @escaping (UIImage?) -> Void) { self.onPick = onPick }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onPick(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onPick(nil) }
    }
}

/// 写真の中の文字を読む（iPadOS の文字認識）
enum PhotoText {
    private static let queue = DispatchQueue(label: "photo-text", qos: .userInitiated)

    static func pieces(in image: UIImage) async throws -> [TimetableReader.Piece] {
        guard let cgImage = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return try await queue.run { () -> [TimetableReader.Piece] in
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.recognitionLanguages = ["ja-JP", "en-US"]
            request.usesLanguageCorrection = true
            try VNImageRequestHandler(cgImage: cgImage, orientation: orientation, options: [:]).perform([request])
            return (request.results ?? []).compactMap { observation -> TimetableReader.Piece? in
                guard let text = observation.topCandidates(1).first?.string else { return nil }
                let box = observation.boundingBox
                return TimetableReader.Piece(text: text, x: Double(box.midX), y: Double(1 - box.midY))
            }
        }
    }

    /// 上から下、左から右の順に並べた文
    static func text(in image: UIImage) async throws -> String {
        let pieces = try await pieces(in: image).sorted { abs($0.y - $1.y) < 0.01 ? $0.x < $1.x : $0.y < $1.y }
        return pieces.map(\.text).joined(separator: "\n")
    }
}

extension CGImagePropertyOrientation {
    init(_ orientation: UIImage.Orientation) {
        switch orientation {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}
