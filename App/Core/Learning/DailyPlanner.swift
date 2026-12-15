import Foundation

/// Polyglot Brain: builds a daily training plan across several active languages.
struct DailyPlanner {
    enum Role: String, Codable, CaseIterable, Identifiable {
        case primary, secondary, heritage, maintenance
        var id: String { rawValue }
        var label: String {
            switch self {
            case .primary: return "Primary"
            case .secondary: return "Secondary"
            case .heritage: return "Heritage"
            case .maintenance: return "Maintenance"
            }
        }
        var weight: Double {
            switch self {
            case .primary: return 0.5
            case .secondary: return 0.25
            case .heritage: return 0.2
            case .maintenance: return 0.05
            }
        }
    }

    struct LanguageInput {
        let languageId: String
        let role: Role
        let dueReviews: Int
        let nextUnit: String?
        let recentErrorUnits: [String]
        let accuracy: Double?
        let speakingAvailable: Bool
    }

    enum BlockKind: String, Codable {
        case review, newLesson, weakness, speaking, switchDrill, heritage, tutor
    }

    struct Block: Identifiable, Hashable {
        let id = UUID()
        let kind: BlockKind
        let languageId: String
        let secondLanguageId: String?
        let unitId: String?
        let minutes: Int
        let title: String
        let reason: String
    }

    /// Average seconds per review card, used to size review blocks.
    static let secondsPerReview = 9.0

    static func plan(minutes available: Int, languages: [LanguageInput], interests: [String] = [],
                     heritageRegionName: String? = nil) -> [Block] {
        guard available > 0, !languages.isEmpty else { return [] }
        var remaining = available
        var blocks: [Block] = []

        // 1. Reviews first: spaced repetition keeps memories alive (cap at 40% of the time).
        let reviewBudget = max(1, Int(Double(available) * 0.4))
        var reviewUsed = 0
        for l in languages.sorted(by: { $0.dueReviews > $1.dueReviews }) where l.dueReviews > 0 {
            let need = Int(ceil(Double(l.dueReviews) * secondsPerReview / 60.0))
            let m = min(need, reviewBudget - reviewUsed, remaining)
            guard m > 0 else { break }
            blocks.append(Block(kind: .review, languageId: l.languageId, secondLanguageId: nil, unitId: nil, minutes: m,
                                title: "Review \(l.dueReviews) due cards",
                                reason: "These items are at the point where you're about to forget them."))
            reviewUsed += m
            remaining -= m
        }

        // 2. Split the rest by role weight.
        let totalWeight = languages.map { $0.role.weight }.reduce(0, +)
        let pool = remaining
        for l in languages.sorted(by: { $0.role.weight > $1.role.weight }) {
            guard remaining > 0 else { break }
            var share = max(3, Int((Double(pool) * l.role.weight / totalWeight).rounded()))
            share = min(share, remaining)
            if let weak = l.recentErrorUnits.first, share >= 6, (l.accuracy ?? 1) < 0.85 {
                blocks.append(Block(kind: .weakness, languageId: l.languageId, secondLanguageId: nil, unitId: weak,
                                    minutes: 3, title: "Fix a weak spot",
                                    reason: "You've made repeated mistakes in this unit recently."))
                share -= 3
                remaining -= 3
            }
            if let next = l.nextUnit, share >= 4 {
                let lessonMinutes = l.speakingAvailable && share >= 10 ? share - 4 : share
                blocks.append(Block(kind: l.role == .heritage ? .heritage : .newLesson, languageId: l.languageId,
                                    secondLanguageId: nil, unitId: next, minutes: lessonMinutes,
                                    title: l.role == .heritage ? "Heritage lesson" : "New lesson",
                                    reason: l.role == .heritage && heritageRegionName != nil
                                        ? "Connects with your \(heritageRegionName!) heritage."
                                        : "Next foundational unit."))
                remaining -= lessonMinutes
                share -= lessonMinutes
            }
            if l.speakingAvailable && share >= 4 {
                blocks.append(Block(kind: .speaking, languageId: l.languageId, secondLanguageId: nil, unitId: l.nextUnit,
                                    minutes: share, title: "Speaking practice",
                                    reason: "Say today's words aloud and compare with reference audio."))
                remaining -= share
            }
        }

        // 3. Language-switching drill when two or more languages are active and time remains.
        if languages.count >= 2 && remaining >= 3 {
            let a = languages[0].languageId, b = languages[1].languageId
            blocks.append(Block(kind: .switchDrill, languageId: a, secondLanguageId: b, unitId: nil, minutes: min(5, remaining),
                                title: "Rapid language switching",
                                reason: "Alternating languages strengthens separate retrieval paths."))
            remaining -= min(5, remaining)
        }
        if remaining >= 5 {
            blocks.append(Block(kind: .tutor, languageId: languages[0].languageId, secondLanguageId: nil, unitId: nil,
                                minutes: remaining, title: "Conversation with J.A.R.V.I.S.",
                                reason: interests.isEmpty ? "Free conversation practice." : "Topic: \(interests.joined(separator: ", "))"))
        }
        return blocks
    }
}
