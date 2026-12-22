import Foundation

/// AI が LaTeX で書いた数式を、そのまま読める文字に直す。「\(\frac{x^2}{3}\)」は「x²/3」になる。
enum PlainMath {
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
        return text.allSatisfy { $0.isLetter || $0.isNumber || $0 == "√" } ? text : "(\(text))"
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
