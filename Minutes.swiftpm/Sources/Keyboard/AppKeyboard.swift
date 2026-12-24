import Foundation
import UIKit

/// アプリの中に用意したキーボード。
/// Swift Playground で動かすと iPad のキーボードが出ないことがあるので、入力欄を選んだ時に、代わりに画面の下へ出す。
/// 画面の側は、普通の入力欄を置くだけでよい。
@MainActor
final class AppKeyboard: NSObject {
    typealias Field = UIView & UITextInput

    static let shared = AppKeyboard()

    /// false なら、iPad のキーボードに任せる
    var isEnabled = true {
        didSet {
            guard !isEnabled, let field else { return }
            replaceInputView(of: field, with: nil)
            self.field = nil
            hide()
        }
    }

    /// 覚えた変換を書いた時に呼ぶ
    var onLearn: () -> Void = {}

    private let view = KeyboardView()
    /// iPad のキーボードの代わりに渡す、何もない画面
    private let blank = UIView()
    private weak var field: Field?
    private var composer = Composer()
    /// 入力欄に入れてある、まだ決まっていない文字
    private var shown = ""
    /// 手書きを読んだ候補
    private var written: [String] = []
    /// 今の科目の用語。変換の候補の先に出す。
    var terms: [TypingMemory.Word] = [] {
        didSet { composer.converter?.terms = terms }
    }
    /// 入力欄を選んだ時に呼ぶ
    var onBegin: () -> Void = {}
    private var memoryFile: URL?
    private var saved: [TypingMemory.Word] = []
    /// 下を空けてある画面
    private let raised = NSHashTable<UIViewController>.weakObjects()

    /// data は、選んだ変換を覚えておくフォルダ
    func start(data: URL) {
        guard memoryFile == nil else { return }
        let file = data.appending(path: "typing.json")
        memoryFile = file
        saved = JSONFile.readOrSetAside([TypingMemory.Word].self, at: file).value ?? []
        // 辞書を読めない時も、かなと英数字は打てる
        if let url = Bundle.resource("kana", "dictionary"), let dictionary = try? KanaDictionary(url: url) {
            composer.converter = KanaConverter(dictionary: dictionary, memory: TypingMemory(saved))
            composer.converter?.terms = terms
        }
        view.keys.onPress = { [weak self] in self?.press($0) }
        view.keys.pad.onRead = { [weak self] texts in
            self?.written = texts
            self?.refresh()
        }
        view.strip.onChoose = { [weak self] in self?.choose($0) }
        view.onResize = { [weak self] in self?.makeRoom() }

        let center = NotificationCenter.default
        for name in [UITextField.textDidBeginEditingNotification, UITextView.textDidBeginEditingNotification] {
            center.addObserver(self, selector: #selector(began), name: name, object: nil)
        }
        for name in [UITextField.textDidEndEditingNotification, UITextView.textDidEndEditingNotification] {
            center.addObserver(self, selector: #selector(ended), name: name, object: nil)
        }
    }

    // MARK: 入力欄

    @objc private func began(_ note: Notification) {
        guard let field = note.object as? Field else { return }
        guard isEnabled else { return replaceInputView(of: field, with: nil) }
        replaceInputView(of: field, with: blank)
        self.field = field
        onBegin()
        forget()
        view.keys.show(firstPage(for: field))
        refresh()
        appear(over: field)
    }

    @objc private func ended(_ note: Notification) {
        guard let field, note.object as? UIView === field else { return }
        // 打っていた文字は入力欄に入っているので、そのまま残る
        self.field = nil
        forget()
        saveMemory()
        // 続けて別の入力欄を選んだ時は、出したままにする
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                if let self, self.field == nil { self.hide() }
            }
        }
    }

    /// view が nil なら、iPad のキーボードに戻す
    private func replaceInputView(of field: Field, with view: UIView?) {
        let current = (field as? UITextField)?.inputView ?? (field as? UITextView)?.inputView
        guard current !== view, view != nil || current === blank else { return }
        (field as? UITextField)?.inputView = view
        (field as? UITextView)?.inputView = view
        if view != nil {
            field.inputAssistantItem.leadingBarButtonGroups = []
            field.inputAssistantItem.trailingBarButtonGroups = []
        }
        field.reloadInputViews()
    }

    private func firstPage(for field: Field) -> KeyboardPage {
        if field.isSecureTextEntry == true { return .letters }
        switch field.keyboardType ?? .default {
        case .URL, .asciiCapable, .emailAddress: return .letters
        case .numberPad, .decimalPad, .phonePad, .numbersAndPunctuation: return .numbers
        default: return japanesePage
        }
    }

    /// 前に使った日本語の面
    private var japanesePage: KeyboardPage {
        get { UserDefaults.standard.string(forKey: "keyboardPage").flatMap(KeyboardPage.init) ?? .romaji }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "keyboardPage") }
    }

    // MARK: キー

    private func press(_ action: Key.Action) {
        guard let field, field.isFirstResponder else { return hide() }
        keepInStep(with: field)
        switch action {
        case .text(let text): insert(text, into: field)
        case .modify:
            composer.modifyLast()
            apply()
        case .delete:
            if composer.isEmpty { field.deleteBackward() } else { composer.deleteLast() }
            apply()
        case .space:
            if composer.selectNext() { apply() } else { apply(composer.confirm() + " ") }
        case .enter:
            if !written.isEmpty { choose(0) } else if composer.isEmpty { enter(field) } else { apply(composer.confirmSelected()) }
        case .undoStroke: view.keys.pad.undoStroke()
        case .clearStrokes: view.keys.pad.clear()
        case .left, .right:
            apply(composer.confirm())
            move(action == .left ? .left : .right, in: field)
        case .hide:
            field.resignFirstResponder()
        case .page(let page):
            if page == .letters || page == .hand { apply(composer.confirm()) }
            if page.isJapanese { japanesePage = page }
            view.keys.show(page)
            refresh()
        case .flick, .shift:
            break
        }
    }

    private func insert(_ text: String, into field: Field) {
        let page = view.keys.page, character = Character(text)
        // 句読点や数字は、変換の途中なら続きとして、そうでなければそのまま打つ
        let isPlain = !(page == .flick && Kana.isHiragana(character)) && !(page == .romaji && character.isASCII && character.isLetter)
        if composer.isEmpty, isPlain || field.isSecureTextEntry == true {
            field.insertText(text)
            apply()
        } else if isPlain, KanaDictionary.code(character) == nil {
            apply(composer.confirm() + text)
        } else {
            apply(composer.add(character, asRomaji: page == .romaji && !isPlain))
        }
    }

    private func choose(_ index: Int) {
        if view.keys.page == .hand {
            guard let field, written.indices.contains(index) else { return }
            field.insertText(written[index])
            // 次の字を書けるようにする
            view.keys.pad.clear()
            return reveal()
        }
        guard let field, !composer.isEmpty else { return }
        keepInStep(with: field)
        apply(composer.choose(index))
    }

    private func enter(_ field: Field) {
        if let line = field as? UITextField {
            if line.delegate?.textFieldShouldReturn?(line) ?? true { line.sendActions(for: .editingDidEndOnExit) }
            if line.isFirstResponder { line.resignFirstResponder() }
        } else {
            field.insertText("\n")
            apply()
        }
    }

    private func move(_ direction: UITextLayoutDirection, in field: Field) {
        guard let range = field.selectedTextRange else { return }
        let edge = direction == .left ? range.start : range.end
        // 選んでいる所がある時は、その端に移る
        guard let place = range.isEmpty ? field.position(from: edge, in: direction, offset: 1) : edge else { return }
        field.selectedTextRange = field.textRange(from: place, to: place)
        reveal()
    }

    // MARK: 入力欄への反映

    /// 決まった文字と、まだ決まっていない文字を入力欄に入れる
    private func apply(_ done: String = "") {
        guard let field else { return }
        replace(shown, with: done + composer.text, in: field)
        shown = composer.text
        refresh()
        reveal()
    }

    /// カーソルの前にある文字を置き換える。同じ所は触らない。
    private func replace(_ old: String, with new: String, in field: Field) {
        let same = zip(old, new).prefix { $0 == $1 }.count
        let removed = old.dropFirst(same), added = String(new.dropFirst(same))
        if !removed.isEmpty, let caret = field.selectedTextRange?.end, let start = field.position(from: caret, offset: -removed.utf16.count) {
            field.selectedTextRange = field.textRange(from: start, to: caret)
            if added.isEmpty { field.deleteBackward() }
        }
        if !added.isEmpty { field.insertText(added) }
    }

    /// カーソルを動かした時や、入力欄の側で文字が変わった時は、打っていた分は決まったものとする
    private func keepInStep(with field: Field) {
        guard !shown.isEmpty else { return }
        if let range = field.selectedTextRange, range.isEmpty, let start = field.position(from: range.start, offset: -shown.utf16.count),
           let before = field.textRange(from: start, to: range.start), field.text(in: before) == shown { return }
        forget()
        refresh()
    }

    private func forget() {
        composer.clear()
        shown = ""
    }

    /// 候補と、空白と改行のキーの文字を今の状態に合わせる
    private func refresh() {
        if view.keys.page == .hand {
            view.strip.show(written)
        } else {
            view.strip.show(composer.candidates.map { $0.text }, selected: composer.selected)
        }
        view.keys.setTitles(space: composer.candidates.isEmpty ? "空白" : "次の候補", enter: composer.isEmpty && written.isEmpty ? enterTitle : "確定")
    }

    private var enterTitle: String {
        guard let field = field as? UITextField else { return "改行" }
        switch field.returnKeyType {
        case .search: return "検索"
        case .next: return "次へ"
        default: return "完了"
        }
    }

    private func saveMemory() {
        guard let memoryFile, let words = composer.converter?.memory.words, words != saved else { return }
        // 書けなくても、打つことはできる
        try? JSONFile.write(words, to: memoryFile)
        saved = words
        onLearn()
    }

    /// 前に覚えた変換を戻す
    func remember(_ old: [TypingMemory.Word]) {
        guard let words = composer.converter?.memory.words else { return }
        let known = Set(words)
        composer.converter?.memory = TypingMemory(Array((old.filter { !known.contains($0) } + words).suffix(2_000)))
        saveMemory()
    }

    // MARK: 出す・しまう

    private func appear(over field: Field) {
        guard let window = field.window else { return }
        let height = KeyboardView.height + window.safeAreaInsets.bottom
        let place = CGRect(x: 0, y: window.bounds.height - height, width: window.bounds.width, height: height)
        let host = self.host(of: field, in: window)
        if view.superview !== host {
            view.frame = place.offsetBy(dx: 0, dy: height)
            view.autoresizingMask = [.flexibleWidth, .flexibleTopMargin]
            host.addSubview(view)
        }
        host.bringSubviewToFront(view)
        UIView.animate(withDuration: 0.2) { self.view.frame = place }
        makeRoom()
        // 下を空けた後の位置に合わせる
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            MainActor.assumeIsolated { self?.reveal() }
        }
    }

    /// キーボードを入れる所。シートの中の入力欄なら、シートと同じ所に入れる。
    private func host(of field: Field, in window: UIWindow) -> UIView {
        var host: UIView = window, next = window.rootViewController?.presentedViewController
        while let controller = next {
            if let container = controller.presentationController?.containerView, field.isDescendant(of: container),
               container.convert(container.bounds, to: window) == window.bounds { host = container }
            next = controller.presentedViewController
        }
        return host
    }

    private func hide() {
        guard view.superview != nil else { return }
        for controller in raised.allObjects { controller.additionalSafeAreaInsets.bottom = 0 }
        raised.removeAllObjects()
        view.removeFromSuperview()
    }

    /// キーボードに隠れる分だけ、画面の下を空ける
    private func makeRoom() {
        guard let window = view.window else { return }
        let top = window.bounds.height - KeyboardView.height - window.safeAreaInsets.bottom
        var next = window.rootViewController
        while let controller = next {
            let bottom = controller.view.convert(controller.view.bounds, to: window).maxY
            // 画面の下の端には、もともと空いている分がある
            let own = max(0, bottom - window.bounds.height + window.safeAreaInsets.bottom)
            controller.additionalSafeAreaInsets.bottom = max(0, bottom - top - own)
            raised.add(controller)
            next = controller.presentedViewController
        }
    }

    /// カーソルがキーボードに隠れていたら、見える所まで送る
    private func reveal() {
        guard let field, view.superview != nil else { return }
        if let text = field as? UITextView, text.isScrollEnabled { text.scrollRangeToVisible(text.selectedRange) }
        var caret = field.selectedTextRange.map { field.caretRect(for: $0.end) } ?? field.bounds
        if caret.isNull || caret.isInfinite { caret = field.bounds }
        var parent = field.superview
        while let current = parent {
            if let scroll = current as? UIScrollView, scroll.isScrollEnabled {
                scroll.scrollRectToVisible(field.convert(caret, to: scroll).insetBy(dx: 0, dy: -16), animated: false)
            }
            parent = current.superview
        }
    }
}

extension Bundle {
    /// アプリに入れたファイル。Swift Playground と Xcode で置き場所が違うので、順に探す。
    static func resource(_ name: String, _ type: String) -> URL? {
        if let url = main.url(forResource: name, withExtension: type) ?? main.url(forResource: name, withExtension: type, subdirectory: "Resources") {
            return url
        }
        for inner in main.urls(forResourcesWithExtension: "bundle", subdirectory: nil) ?? [] {
            if let url = Bundle(url: inner)?.url(forResource: name, withExtension: type) { return url }
        }
        return nil
    }
}
