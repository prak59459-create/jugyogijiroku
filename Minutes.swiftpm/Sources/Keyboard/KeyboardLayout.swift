import CoreGraphics

/// キーボードの面
enum KeyboardPage: String {
    case romaji, flick, letters, numbers, symbols

    var isJapanese: Bool { self == .romaji || self == .flick }
}

struct Key: Equatable {
    enum Action: Equatable {
        case text(String)
        /// 押したまま動かす向きで変わる文字。中央、左、上、右、下の順。
        case flick([String])
        /// 直前のかなに濁点などを付ける
        case modify
        case shift, delete, space, enter, left, right, hide
        case page(KeyboardPage)
    }

    var action: Action
    /// キーに書く文字。絵のキーでは読み上げに使う。
    var title: String
    var symbol: String?
    /// 同じ行の中での幅の割合
    var width: CGFloat = 1

    /// 試験で探すための名前
    var name: String {
        switch action {
        case .text(let text): "key-\(text)"
        case .flick(let texts): "key-\(texts[0])"
        case .modify: "key-modify"
        case .shift: "key-shift"
        case .delete: "key-delete"
        case .space: "key-space"
        case .enter: "key-enter"
        case .left: "key-left"
        case .right: "key-right"
        case .hide: "key-hide"
        case .page(let page): "key-\(page.rawValue)"
        }
    }
}

enum KeyboardLayout {
    struct Row {
        /// 左の余白。幅の割合。
        var indent: CGFloat = 0
        var keys: [Key]
        var total: CGFloat { indent + keys.reduce(0) { $0 + $1.width } }
    }

    static func rows(_ page: KeyboardPage) -> [Row] {
        let delete = Key(action: .delete, title: "消す", symbol: "delete.left", width: 1.6)
        let enter = Key(action: .enter, title: "", width: 1.1)
        var rows: [Row]
        switch page {
        case .romaji:
            rows = [
                Row(keys: texts("1234567890") + [delete]),
                Row(indent: 0.3, keys: texts("qwertyuiop") + texts("〜", width: 1.3)),
                Row(indent: 0.5, keys: texts("asdfghjklー") + [enter]),
                Row(indent: 1, keys: texts("zxcvbnm") + texts("、。？！", width: 0.9)),
            ]
        case .letters:
            rows = [
                Row(keys: texts("1234567890") + [delete]),
                Row(indent: 0.3, keys: texts("qwertyuiop") + texts(":", width: 1.3)),
                Row(indent: 0.5, keys: texts("asdfghjkl-") + [enter]),
                Row(keys: [Key(action: .shift, title: "大文字", symbol: "shift", width: 1.1)] + texts("zxcvbnm") + texts(",./@", width: 0.875)),
            ]
        case .numbers:
            rows = [
                Row(keys: texts("1234567890") + [delete]),
                Row(indent: 0.5, keys: texts("-/:;()@&\"'") + [enter]),
                Row(keys: [link(.symbols, "#+=", width: 1.6)] + texts("、。,.?!+×÷=")),
            ]
        case .symbols:
            rows = [
                Row(keys: texts("[]{}#%^*_|") + [delete]),
                Row(indent: 0.5, keys: texts("「」『』<>~$¥\\") + [enter]),
                Row(keys: [link(.numbers, "123", width: 1.6)] + texts("°²³√π±≠≦≧→")),
            ]
        case .flick:
            let space = Key(action: .space, title: "", width: 1.2)
            rows = [
                Row(keys: flicks("あいうえお", "かきくけこ", "さしすせそ") + [Key(action: .delete, title: "消す", symbol: "delete.left", width: 1.2)]),
                Row(keys: flicks("たちつてと", "なにぬねの", "はひふへほ") + [space]),
                Row(keys: flicks("まみむめも", "や「ゆ」よ", "らりるれろ") + [Key(action: .text("ー"), title: "ー", width: 1.2)]),
                Row(keys: [Key(action: .modify, title: "゛゜小")] + flicks("わをんー〜", "、。？！…") + [Key(action: .enter, title: "", width: 1.2)]),
            ]
        }
        rows.append(Row(keys: [
            link(.romaji, "ローマ字", width: 1.4), link(.flick, "あいう", width: 1.2), link(.letters, "ABC", width: 1.2), link(.numbers, "123", width: 1.2),
            Key(action: .space, title: "", width: 3.6), Key(action: .left, title: "左へ", symbol: "arrow.left"),
            Key(action: .right, title: "右へ", symbol: "arrow.right"),
            Key(action: .hide, title: "キーボードをしまう", symbol: "keyboard.chevron.compact.down"),
        ]))
        return rows
    }

    private static func texts(_ characters: String, width: CGFloat = 1) -> [Key] {
        characters.map { Key(action: .text(String($0)), title: String($0), width: width) }
    }

    private static func flicks(_ groups: String...) -> [Key] {
        groups.map { group in Key(action: .flick(group.map { String($0) }), title: group == "、。？！…" ? "、。?!" : String(group.prefix(1))) }
    }

    /// 別の面に移るキー
    private static func link(_ page: KeyboardPage, _ title: String, width: CGFloat) -> Key { Key(action: .page(page), title: title, width: width) }

    /// 指を動かした向き。0 は中央、1 から左、上、右、下。
    static func direction(_ move: CGPoint) -> Int {
        guard max(abs(move.x), abs(move.y)) > 20 else { return 0 }
        if abs(move.x) > abs(move.y) { return move.x < 0 ? 1 : 3 }
        return move.y < 0 ? 2 : 4
    }
}
