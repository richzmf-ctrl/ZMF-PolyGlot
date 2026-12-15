import Foundation

/// Cross-language comparison built on the shared concept inventory.
struct CrossLanguageComparison {
    struct Row: Identifiable {
        let concept: Concept
        let a: VocabEntry
        let b: VocabEntry
        let similarity: Double
        var id: String { concept.id }
        var likelyCognate: Bool { similarity >= 0.6 && concept.pos != "pronoun" }
    }

    let languageA: String
    let languageB: String
    let rows: [Row]
    let falseFriends: [FalseFriend]

    init(_ a: String, _ b: String, store: ContentStore = .shared) {
        languageA = a
        languageB = b
        let vb = Dictionary(uniqueKeysWithValues: store.vocabulary(b).map { ($0.conceptId, $0) })
        rows = store.vocabulary(a).compactMap { ea in
            guard let eb = vb[ea.conceptId], let c = store.concept(ea.conceptId) else { return nil }
            return Row(concept: c, a: ea, b: eb, similarity: Self.bestSimilarity(ea.term, eb.term))
        }
        falseFriends = store.falseFriends.filter { ($0.langA == a && $0.langB == b) || ($0.langA == b && $0.langB == a) }
    }

    static func bestSimilarity(_ x: String, _ y: String) -> Double {
        let vx = TextNormalizer.termVariants(x), vy = TextNormalizer.termVariants(y)
        var best = 0.0
        for p in vx { for q in vy { best = max(best, Similarity.ratio(p, q)) } }
        return best
    }

    var cognateShare: Double {
        guard !rows.isEmpty else { return 0 }
        return Double(rows.filter(\.likelyCognate).count) / Double(rows.count)
    }

    /// Suggested language pairs from the assignment.
    static let featuredPairs: [(String, String, String)] = [
        ("fr", "it", "French vs Italian"),
        ("nl", "de", "Dutch vs German"),
        ("ga", "gd", "Irish vs Scottish Gaelic"),
        ("da", "de", "Danish vs German"),
        ("sco", "en", "Scots vs English"),
        ("hu", "sk", "Hungarian vs Slovak (unrelated neighbours)"),
    ]
}
