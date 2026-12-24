import CoreGraphics

/// キーボードの面
enum KeyboardPage: String {
    case romaji, flick, letters, numbers, symbols
    /// 指かペンで書く
    case hand
    // 絵文字
    case faces, gestures, study, nature, food, signs

    static let emoji: [KeyboardPage] = [.faces, .gestures, .study, .nature, .food, .signs]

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
        /// 手書きの、最後の 1 画と、書いたもの全部を消す
        case undoStroke, clearStrokes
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
        case .undoStroke: "key-undo-stroke"
        case .clearStrokes: "key-clear-strokes"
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

    /// 手書きの面で、字を書く所の幅の割合
    static let handShare: CGFloat = 10.4 / 12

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
        case .hand:
            // 左の空いた所で書く
            let keys: [Key] = [
                Key(action: .delete, title: "消す", symbol: "delete.left", width: 1.6),
                Key(action: .undoStroke, title: "1画戻す", width: 1.6),
                Key(action: .clearStrokes, title: "書き直す", width: 1.6),
                Key(action: .enter, title: "", width: 1.6),
            ]
            return keys.map { Row(indent: 10.4, keys: [$0]) } + [bottom]
        case .faces, .gestures, .study, .nature, .food, .signs:
            let lines = emoji[page] ?? []
            rows = lines.enumerated().map { number, line -> Row in
                let keys = texts(line)
                switch number {
                case 0: return Row(keys: keys + [delete])
                case 2: return Row(indent: 0.5, keys: keys + [enter])
                default: return Row(indent: 0.3, keys: texts(line, width: 11.3 / 11))
                }
            }
            return rows + [emojiBottom]
        case .flick:
            let space = Key(action: .space, title: "", width: 1.2)
            rows = [
                Row(keys: flicks("あいうえお", "かきくけこ", "さしすせそ") + [Key(action: .delete, title: "消す", symbol: "delete.left", width: 1.2)]),
                Row(keys: flicks("たちつてと", "なにぬねの", "はひふへほ") + [space]),
                Row(keys: flicks("まみむめも", "や「ゆ」よ", "らりるれろ") + [Key(action: .text("ー"), title: "ー", width: 1.2)]),
                Row(keys: [Key(action: .modify, title: "゛゜小")] + flicks("わをんー〜", "、。？！…") + [Key(action: .enter, title: "", width: 1.2)]),
            ]
        }
        return rows + [bottom]
    }

    private static let hide = Key(action: .hide, title: "キーボードをしまう", symbol: "keyboard.chevron.compact.down")

    /// どの面にもある、いちばん下の行
    private static var bottom: Row {
        Row(keys: [
            link(.romaji, "ローマ字", width: 1.4), link(.flick, "あいう", width: 1.1), link(.letters, "ABC", width: 1.1), link(.numbers, "123", width: 1),
            link(.hand, "手書き", symbol: "pencil.line"), link(.faces, "絵文字", symbol: "face.smiling"),
            Key(action: .space, title: "", width: 2.6), Key(action: .left, title: "左へ", symbol: "arrow.left"),
            Key(action: .right, title: "右へ", symbol: "arrow.right"), hide,
        ])
    }

    /// 絵文字の面の、種類を選ぶ行
    private static var emojiBottom: Row {
        Row(keys: [
            link(.romaji, "ローマ字", width: 1.4), link(.flick, "あいう", width: 1.1), link(.letters, "ABC", width: 1.1),
            link(.faces, "顔", symbol: "face.smiling", width: 1.2), link(.gestures, "手と人", symbol: "hand.thumbsup", width: 1.2),
            link(.study, "勉強", symbol: "book", width: 1.2), link(.nature, "生き物と天気", symbol: "leaf", width: 1.2),
            link(.food, "食べ物", symbol: "fork.knife", width: 1.2), link(.signs, "記号", symbol: "heart", width: 1.2), hide,
        ])
    }

    /// 上から順に、10、11、10、11 個
    private static let emoji: [KeyboardPage: [String]] = [
        .faces: ["😀😄😁😆😅😂🤣😊😇🙂", "😉😍🥰😘😋😛😜🤪😎🤓🧐", "🥳😏😒😔😟😕🙁😣😭😤", "😡🤯😳🥵🥶😱😨🤔🤭😴🤢"],
        .gestures: ["👍👎👏🙌🙏👌✌️🤞🤟🤙", "👈👉👆👇☝️✋🖐️👋💪✍️🤝", "👀👂👃👄🧠👤👥🙋🙋‍♂️🙆", "🙅🤷🤦🙇💁🧑‍🏫🧑‍🎓🧑‍💻🏃💃🏆"],
        .study: ["📝📖📚📓📒📔📕📗📘📙", "✏️🖊️🖍️📏📐📎📌📍✂️🗂️📅", "💻⌨️📱💡🔍🔬🔭🧪🧮🧲", "🌍🗺️🎨🎵🎹⚽️🏀🏫🎒⏰🗓️"],
        .nature: ["🌸🌷🌻🌹🌿🍀🌳🌲🍁🍂", "☀️🌤️☁️☔️⛈️❄️🌈🌙⭐️🌊🔥", "🐶🐱🐭🐰🦊🐻🐼🐸🐵🐔", "🐧🐦🦆🦉🐝🦋🐟🐬🐳🐢🐍"],
        .food: ["🍎🍊🍋🍌🍉🍇🍓🍑🍍🥝", "🍅🥕🌽🥦🍆🥔🍞🥐🧀🍳🥓", "🍔🍟🍕🌭🍜🍝🍣🍙🍚🍛", "🍤🍰🎂🍩🍪🍫🍬🍦☕️🍵🥤"],
        .signs: ["❤️🧡💛💚💙💜🖤💯✨💥", "✅❌⭕️❗️❓‼️⚠️💤💬💭🔔", "➡️⬅️⬆️⬇️↩️🔄➕➖✖️➗", "🔴🟠🟡🟢🔵🟣⚫️⚪️🔺🔻🆗"],
    ]

    private static func texts(_ characters: String, width: CGFloat = 1) -> [Key] {
        characters.map { Key(action: .text(String($0)), title: String($0), width: width) }
    }

    private static func flicks(_ groups: String...) -> [Key] {
        groups.map { group in Key(action: .flick(group.map { String($0) }), title: group == "、。？！…" ? "、。?!" : String(group.prefix(1))) }
    }

    /// 別の面に移るキー
    private static func link(_ page: KeyboardPage, _ title: String, symbol: String? = nil, width: CGFloat = 1) -> Key {
        Key(action: .page(page), title: title, symbol: symbol, width: width)
    }

    /// 指を動かした向き。0 は中央、1 から左、上、右、下。
    static func direction(_ move: CGPoint) -> Int {
        guard max(abs(move.x), abs(move.y)) > 20 else { return 0 }
        if abs(move.x) > abs(move.y) { return move.x < 0 ? 1 : 3 }
        return move.y < 0 ? 2 : 4
    }
}
