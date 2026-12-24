import Foundation

/// 数式を、そのまま読める文字で扱う
enum PlainMath {
    /// 小さいモデルは「3分の2」を 3/2 と逆に書くことがあるので、読ませる前に 2/3 に直す。「5分の休憩」はそのまま残る。
    static func fractions(in text: String) -> String {
        text.replacing(#/([万億])?([0-9]+|[A-Za-z])分の([0-9]+|[A-Za-z])(?=([A-Za-z])?)/#) { match -> String in
            // 「2万5000分の1の地図」
            guard match.1 == nil else { return String(match.0) }
            let fraction = "\(match.3)/\(match.2)"
            return match.4 == nil ? fraction : "(\(fraction))"
        }
    }

    /// AI が LaTeX で書いた数式を直す。「\(\frac{x^2}{3}\)」は「x²/3」になる。
    static func convert(_ text: String) -> String {
        guard text.contains("\\") || text.contains("$") else { return text }
        var text = text
        // 「$20 と $30」のような金額は数式にしない
        let formulas = [#/(?s)\\\((.+?)\\\)/#, #/(?s)\\\[(.+?)\\\]/#, #/(?s)\$\$(.+?)\$\$/#, #/\$(?=\S)([^$\n]*[^$\s])\$(?![0-9])/#]
        for pattern in formulas {
            text = text.replacing(pattern) { formula(String($0.1)) }
        }
        return expand(text, isFormula: false)
    }

    private static func formula(_ text: String) -> String {
        expand(text.replacing(#/\\[,;:! ]|&|\\(?:begin|end)\s*\{[^{}]*\}/#, with: " "), isFormula: true)
            .replacing(#/[{}\\]/#, with: "")
            .replacing(#/\s+/#, with: " ")
            .trimmingCharacters(in: .whitespaces)
    }

    /// 入れ子は内側から順に開く
    private static func expand(_ source: String, isFormula: Bool) -> String {
        var text = source.replacing(#/\\([a-zA-Z]+)/#) { symbols[String($0.1)] ?? String($0.0) }
        text = text.replacing(#/Δ\s+/#, with: "Δ")
        while true {
            var next = text.replacing(#/\\(?:text|textbf|mathrm|mathbf|mathit|mathbb|boldsymbol|overline|vec)\s*\{([^{}]*)\}/#) { String($0.1) }
            next = next.replacing(#/\\sqrt\s*\{([^{}]*)\}/#) { "√" + grouped(String($0.1)) }
            next = next.replacing(#/\\[dt]?frac\s*\{([^{}]*)\}\s*\{([^{}]*)\}/#) { grouped(String($0.1)) + "/" + grouped(String($0.2)) }
            if isFormula {
                next = next.replacing(#/\^(?:\{([^{}]*)\}|([0-9A-Za-z°]))/#) { script(String($0.1 ?? $0.2 ?? ""), superscripts, "^") }
                next = next.replacing(#/_(?:\{([^{}]*)\}|([0-9A-Za-z]))/#) { script(String($0.1 ?? $0.2 ?? ""), subscripts, "_") }
            }
            if next == text { return text }
            text = next
        }
    }

    private static func grouped(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespaces)
        return text.allSatisfy { $0.isLetter || $0.isNumber || $0 == Character("√") } ? text : "(\(text))"
    }

    private static func script(_ text: String, _ table: [Character: Character], _ mark: String) -> String {
        let small = text.compactMap { table[$0] }
        return small.count == text.count ? String(small) : mark + grouped(text)
    }

    private static let superscripts = Dictionary(uniqueKeysWithValues: zip("0123456789+-n°", "⁰¹²³⁴⁵⁶⁷⁸⁹⁺⁻ⁿ°"))
    private static let subscripts = Dictionary(uniqueKeysWithValues: zip("0123456789+-n", "₀₁₂₃₄₅₆₇₈₉₊₋ₙ"))

    private static let symbols = [
        "times": "×", "div": "÷", "cdot": "・", "pm": "±", "ne": "≠", "neq": "≠", "le": "≤", "leq": "≤", "ge": "≥", "geq": "≥",
        "approx": "≈", "fallingdotseq": "≒", "equiv": "≡", "sim": "∽", "propto": "∝", "in": "∈", "infty": "∞",
        "to": "→", "rightarrow": "→", "leftarrow": "←", "Rightarrow": "⇒", "Leftrightarrow": "⇔", "therefore": "∴", "because": "∵",
        "angle": "∠", "triangle": "△", "perp": "⊥", "parallel": "//", "circ": "°", "cdots": "…", "ldots": "…", "dots": "…",
        "Delta": "Δ", "pi": "π", "theta": "θ", "alpha": "α", "beta": "β", "gamma": "γ", "lambda": "λ", "mu": "μ", "rho": "ρ", "omega": "ω", "Omega": "Ω",
        "displaystyle": "", "left": "", "right": "", "quad": " ",
    ]
}
