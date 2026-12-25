import MinutesCore
import MinutesEngine
import MinutesModel
import SwiftUI

/// 外付けのキーボードで使う、メニューとショートカット。⌘ を長く押すと、一覧が出る。
public struct LessonCommands: Commands {
    /// データを開けなかった時は nil
    public var model: AppModel?

    public init(model: AppModel? = nil) {
        self.model = model
    }

    public var body: some Commands {
        CommandMenu("授業") {
            if let model { LessonMenu(model: model) }
        }
        CommandMenu("移動") {
            if let model { PageMenu(model: model) }
        }
    }
}

private struct LessonMenu: View {
    var model: AppModel

    var body: some View {
        let recorder = model.recorder
        if recorder.isActive {
            Button("録音の画面を出す") { model.showsRecorder = true }.keyboardShortcut(KeyEquivalent(Character("r")))
            Button(recorder.state == .recording ? "録音を一時停止する" : "録音を再開する") {
                if recorder.state == .recording { recorder.pause() } else { recorder.resume() }
            }
            .keyboardShortcut(KeyEquivalent(Character("p")), modifiers: [.command, .shift])
            Divider()
            ForEach(Array(Mark.Kind.allCases.enumerated()), id: \.element) { index, kind in
                Button("「\(kind.label)」の印を付ける") { recorder.mark(kind) }.keyboardShortcut(KeyCommand.number(index + 1), modifiers: [.command, .shift])
            }
        } else {
            Button("今の授業を録音する") { model.recordCurrent() }.keyboardShortcut(KeyEquivalent(Character("r")))
        }
        Divider()
        Button("議事録を探す") {
            model.screen = .minutes
            model.wantsSearch = true
        }
        .keyboardShortcut(KeyEquivalent(Character("f")))
        Button(model.player.isPlaying ? "再生を止める" : "開いている授業を再生する") {
            if model.player.isPlaying { model.player.pause() } else if let id = model.opened { model.play(id) }
        }
        .keyboardShortcut(KeyEquivalent.space, modifiers: [.command, .shift])
        .disabled(recorder.isActive || (model.opened == nil && !model.player.isPlaying))
    }
}

private struct PageMenu: View {
    var model: AppModel

    var body: some View {
        page("今日", .today, 1)
        page("議事録", .minutes, 2)
        page("勉強", .study, 3)
        page("宿題", .homework, 4)
        page("設定", .settings, 5)
    }

    private func page(_ title: String, _ screen: AppModel.Screen, _ number: Int) -> some View {
        Button(title) { model.screen = screen }.keyboardShortcut(KeyCommand.number(number))
    }
}

extension View {
    /// ⌘S で保存する
    public func saves() -> some View { keyboardShortcut(KeyEquivalent(Character("s"))) }
}

/// ショートカットに使うキー
enum KeyCommand {
    private static let digits: [Character] = Array("0123456789")

    /// 1 から 9
    static func number(_ value: Int) -> KeyEquivalent { KeyEquivalent(digits[min(max(value, 0), 9)]) }
}
