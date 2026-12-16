import Foundation

enum CardText {
    static func title(_ note: Note) -> String {
        let text = summary(note.fields.first { !$0.plain.isEmpty } ?? "")
        return text.isEmpty ? L("Bild") : text
    }

    static func summary(_ field: String) -> String {
        field.plain
            .replacingOccurrences(of: #"\{\{c\d+::(.*?)(::.*?)?\}\}"#, with: "$1", options: .regularExpression)
            .readableMath
    }
}

extension String {
    /// Macht einfache Formeln in einer Textzeile lesbar.
    var readableMath: String {
        guard contains("\\") || contains("^") else { return self }
        var text = replacingOccurrences(of: #"\\(?:text|mathrm|mathbf|textbf|textit|mathit|operatorname|mathbb)\{([^{}]*)\}"#, with: "$1", options: .regularExpression)
        text = Self.replaceFractions(text)
        text = text
            .replacingOccurrences(of: #"\\(displaystyle|textstyle|scriptstyle|left|right|big|Big|bigg|Bigg|[\(\)\[\]!])"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\\(qquad|quad|[,;: ])"#, with: " ", options: .regularExpression)
        for (name, sign) in Self.mathSymbols {
            text = text.replacingOccurrences(of: "\\\\\(name)(?![a-zA-Z])", with: sign, options: .regularExpression)
        }
        text = text.replacingOccurrences(of: #"\\([a-zA-Z]+)"#, with: "$1", options: .regularExpression)
        text = Self.scripted(text, marker: "^", table: Self.superscripts)
        text = Self.scripted(text, marker: "_", table: Self.subscripts)
        return text
            .replacingOccurrences(of: #"[{}]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #" {2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
    }

    /// Ersetzt \frac, \dfrac und \tfrac auch bei verschachtelten Klammern wie \frac{SS_{bg}}{SS_{bg}+SS_w}.
    private static func replaceFractions(_ input: String) -> String {
        var text = input
        while let match = text.firstMatch(of: /\\[dt]?frac\s*\{/) {
            let start = match.range.lowerBound
            guard let (num, afterNum) = braceGroup(in: text, from: text.index(before: match.range.upperBound)) else { break }
            var next = afterNum
            while next < text.endIndex, text[next].isWhitespace { next = text.index(after: next) }
            guard let (den, afterDen) = braceGroup(in: text, from: next) else { break }
            let cleanDen = den.contains("+") || den.contains("-") ? "(\(den))" : den
            text.replaceSubrange(start..<afterDen, with: "\(num)/\(cleanDen)")
        }
        return text
    }

    private static func braceGroup(in text: String, from open: String.Index) -> (String, String.Index)? {
        guard open < text.endIndex, text[open] == "{" else { return nil }
        var depth = 0, i = open
        while i < text.endIndex {
            let c = text[i]
            if c == "{" { depth += 1 }
            else if c == "}" {
                depth -= 1
                if depth == 0 {
                    let inner = String(text[text.index(after: open)..<i])
                    return (inner, text.index(after: i))
                }
            }
            i = text.index(after: i)
        }
        return nil
    }

    private static let mathSymbols: [(String, String)] = [
        ("int", "∫"), ("sum", "∑"), ("prod", "∏"), ("infty", "∞"), ("partial", "∂"), ("nabla", "∇"), ("sqrt", "√"),
        ("cdot", "·"), ("times", "×"), ("div", "÷"), ("pm", "±"), ("mp", "∓"),
        ("leq", "≤"), ("le", "≤"), ("geq", "≥"), ("ge", "≥"), ("neq", "≠"), ("ne", "≠"),
        ("approx", "≈"), ("equiv", "≡"), ("sim", "~"), ("propto", "∝"),
        ("Leftrightarrow", "⇔"), ("iff", "⇔"), ("Rightarrow", "⇒"), ("implies", "⇒"), ("Leftarrow", "⇐"),
        ("leftrightarrow", "↔"), ("rightarrow", "→"), ("to", "→"), ("leftarrow", "←"),
        ("notin", "∉"), ("in", "∈"), ("subseteq", "⊆"), ("subset", "⊂"), ("supseteq", "⊇"), ("supset", "⊃"),
        ("cup", "∪"), ("cap", "∩"), ("emptyset", "∅"), ("varnothing", "∅"), ("forall", "∀"), ("exists", "∃"),
        ("ldots", "…"), ("cdots", "…"), ("dots", "…"),
        ("alpha", "α"), ("beta", "β"), ("gamma", "γ"), ("delta", "δ"), ("varepsilon", "ε"), ("epsilon", "ε"),
        ("zeta", "ζ"), ("eta", "η"), ("vartheta", "θ"), ("theta", "θ"), ("iota", "ι"), ("kappa", "κ"),
        ("lambda", "λ"), ("mu", "μ"), ("nu", "ν"), ("xi", "ξ"), ("pi", "π"), ("rho", "ρ"),
        ("sigma", "σ"), ("tau", "τ"), ("upsilon", "υ"), ("varphi", "φ"), ("phi", "φ"), ("chi", "χ"),
        ("psi", "ψ"), ("omega", "ω"),
        ("Gamma", "Γ"), ("Delta", "Δ"), ("Theta", "Θ"), ("Lambda", "Λ"), ("Xi", "Ξ"), ("Pi", "Π"),
        ("Sigma", "Σ"), ("Phi", "Φ"), ("Psi", "Ψ"), ("Omega", "Ω"),
    ]

    private static let superscripts: [Character: Character] = [
        "0": "⁰", "1": "¹", "2": "²", "3": "³", "4": "⁴", "5": "⁵", "6": "⁶", "7": "⁷", "8": "⁸", "9": "⁹",
        "+": "⁺", "-": "⁻", "(": "⁽", ")": "⁾", "n": "ⁿ", "i": "ⁱ",
    ]
    private static let subscripts: [Character: Character] = [
        "0": "₀", "1": "₁", "2": "₂", "3": "₃", "4": "₄", "5": "₅", "6": "₆", "7": "₇", "8": "₈", "9": "₉",
        "+": "₊", "-": "₋", "(": "₍", ")": "₎",
    ]

    private static func scripted(_ input: String, marker: Character, table: [Character: Character]) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: String(marker))
        guard let regex = try? NSRegularExpression(pattern: "\(escaped)(?:\\{([^{}]+)\\}|([0-9a-zA-Z+\\-]))") else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }
        var out = input
        for match in matches.reversed() {
            let group = match.range(at: 1).location != NSNotFound ? match.range(at: 1) : match.range(at: 2)
            let token = ns.substring(with: group)
            guard !token.isEmpty, token.allSatisfy({ table[$0] != nil }),
                  let range = Range(match.range, in: out) else { continue }
            out.replaceSubrange(range, with: String(token.compactMap { table[$0] }))
        }
        return out
    }
}

extension Library {
    /// Wann eine Karte wieder dran ist, in einem Wort.
    func dueText(_ card: Card) -> String {
        if card.queue == -1 { return L("Ausgesetzt") }
        if card.queue < -1 { return L("Morgen") }
        if card.kind == 0 { return L("Neu") }
        if card.queue == 1 { return L("Heute") }
        guard let today = try? core.today() else { return "" }
        let days = (card.homeDeckID != 0 ? card.homeDue : card.due) - today.number
        if days <= 0 { return L("Heute") }
        if days == 1 { return L("Morgen") }
        let date = Calendar.current.date(byAdding: .day, value: days, to: .now)!
        return date.formatted(days < 300 ? .dateTime.day().month(.abbreviated) : .dateTime.month(.abbreviated).year())
    }
}
