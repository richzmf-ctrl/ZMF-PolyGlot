import Foundation

enum TextNormalizer {
    /// Lower-cases, strips diacritics and punctuation, collapses whitespace.
    static func fold(_ s: String) -> String {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: nil)
        let mapped = folded.replacingOccurrences(of: "ß", with: "ss")
            .replacingOccurrences(of: "æ", with: "ae")
            .replacingOccurrences(of: "ø", with: "o")
            .replacingOccurrences(of: "œ", with: "oe")
            .replacingOccurrences(of: "’", with: "'")
        let allowed = CharacterSet.alphanumerics.union(.whitespaces).union(CharacterSet(charactersIn: "'"))
        let cleaned = String(mapped.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
        return cleaned.split(separator: " ").joined(separator: " ")
    }

    /// Lower-cases but keeps diacritics (used to detect "accent-only" mistakes).
    static func lowerKeepingMarks(_ s: String) -> String {
        let allowed = CharacterSet.alphanumerics.union(.whitespaces).union(CharacterSet(charactersIn: "'"))
        let lowered = s.lowercased().replacingOccurrences(of: "’", with: "'")
        let cleaned = String(lowered.unicodeScalars.map { allowed.contains($0) ? Character($0) : " " })
        return cleaned.split(separator: " ").joined(separator: " ")
    }

    /// Alternative acceptable answers for a term such as "welk / welke?", "l'homme (m)", "de man".
    static func termVariants(_ term: String) -> Set<String> {
        var base = term
        // Drop grammatical annotations in parentheses: "(m)", "(f)", "(m/f)".
        while let r = base.range(of: #"\([^)]*\)"#, options: .regularExpression) { base.removeSubrange(r) }
        var out = Set<String>()
        let parts = base.components(separatedBy: CharacterSet(charactersIn: "/,;"))
        for p in parts + [base] {
            let f = fold(p)
            if f.isEmpty { continue }
            out.insert(f)
            out.insert(stripArticle(f))
            if f.hasPrefix("to ") { out.insert(String(f.dropFirst(3))) }
            if f.hasPrefix("tae ") { out.insert(String(f.dropFirst(4))) }
            if f.hasPrefix("at ") { out.insert(String(f.dropFirst(3))) }
        }
        out.remove("")
        return out
    }

    static let articles: [String] = [
        "de ", "het ", "een ", "le ", "la ", "les ", "l'", "un ", "une ", "der ", "die ", "das ", "ein ", "eine ",
        "il ", "lo ", "gli ", "i ", "un'", "en ", "et ", "the ", "a ", "an ", "ils ", "las ", "y ", "yr ", "'r ", "na ", "an t-",
    ]

    static func stripArticle(_ s: String) -> String {
        for a in articles where s.hasPrefix(a) && s.count > a.count + 1 {
            return String(s.dropFirst(a.count))
        }
        return s
    }
}

/// Grades typed answers. Distinguishes exact, accent-only and close (typo) answers.
enum AnswerChecker {
    enum Verdict: Equatable {
        case correct
        case accentMistake(expected: String)
        case typo(expected: String)
        case wrong(expected: String)

        var isAcceptable: Bool {
            switch self {
            case .correct, .accentMistake, .typo: return true
            case .wrong: return false
            }
        }
    }

    static func check(_ answer: String, expected: String) -> Verdict {
        let variants = TextNormalizer.termVariants(expected)
        let a = TextNormalizer.fold(answer)
        guard !a.isEmpty else { return .wrong(expected: expected) }
        let candidates = variants.union([TextNormalizer.stripArticle(a)])
        if variants.contains(a) || variants.contains(TextNormalizer.stripArticle(a)) {
            // Folded match. Was it exact including diacritics?
            let withMarks = TextNormalizer.lowerKeepingMarks(answer)
            let expectedForms = expected.components(separatedBy: CharacterSet(charactersIn: "/,;")).map {
                TextNormalizer.lowerKeepingMarks($0.replacingOccurrences(of: #"\([^)]*\)"#, with: "", options: .regularExpression))
            }
            let exact = expectedForms.contains { $0 == withMarks || TextNormalizer.stripArticle($0) == TextNormalizer.stripArticle(withMarks) }
            return exact ? .correct : .accentMistake(expected: expected)
        }
        _ = candidates
        let best = variants.map { Similarity.levenshtein($0, a) }.min() ?? Int.max
        let longest = variants.map { $0.count }.max() ?? 0
        if longest >= 5 && best == 1 { return .typo(expected: expected) }
        return .wrong(expected: expected)
    }
}

enum Similarity {
    static func levenshtein(_ a: String, _ b: String) -> Int {
        let x = Array(a), y = Array(b)
        if x.isEmpty { return y.count }
        if y.isEmpty { return x.count }
        var prev = Array(0...y.count)
        var cur = [Int](repeating: 0, count: y.count + 1)
        for i in 1...x.count {
            cur[0] = i
            for j in 1...y.count {
                cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (x[i - 1] == y[j - 1] ? 0 : 1))
            }
            swap(&prev, &cur)
        }
        return prev[y.count]
    }

    /// 1.0 = identical after folding; 0.0 = nothing in common.
    static func ratio(_ a: String, _ b: String) -> Double {
        let fa = TextNormalizer.stripArticle(TextNormalizer.fold(a))
        let fb = TextNormalizer.stripArticle(TextNormalizer.fold(b))
        let m = max(fa.count, fb.count)
        guard m > 0 else { return 1 }
        return 1 - Double(levenshtein(fa, fb)) / Double(m)
    }
}
