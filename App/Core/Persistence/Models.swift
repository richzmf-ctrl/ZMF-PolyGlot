import Foundation
import SwiftData

/// Spaced-repetition card for one vocabulary concept in one language.
/// Mastery is tracked per language and is never awarded just for finishing a lesson:
/// it comes from FSRS stability built through spaced reviews.
@Model
final class CardRecord {
    @Attribute(.unique) var key: String
    var languageId: String
    var conceptId: String
    var stateRaw: Int
    var step: Int?
    var stability: Double?
    var difficulty: Double?
    var due: Date
    var lastReview: Date?
    var reps: Int
    var lapses: Int
    var correctCount: Int
    var incorrectCount: Int
    var createdAt: Date

    init(languageId: String, conceptId: String, now: Date = Date()) {
        self.key = "\(languageId):\(conceptId)"
        self.languageId = languageId
        self.conceptId = conceptId
        self.stateRaw = FSRS.State.learning.rawValue
        self.step = 0
        self.due = now
        self.reps = 0
        self.lapses = 0
        self.correctCount = 0
        self.incorrectCount = 0
        self.createdAt = now
    }

    var fsrsCard: FSRS.Card {
        get {
            var c = FSRS.Card(due: due)
            c.state = FSRS.State(rawValue: stateRaw) ?? .learning
            c.step = step
            c.stability = stability
            c.difficulty = difficulty
            c.lastReview = lastReview
            return c
        }
        set {
            stateRaw = newValue.state.rawValue
            step = newValue.step
            stability = newValue.stability
            difficulty = newValue.difficulty
            due = newValue.due
            lastReview = newValue.lastReview
        }
    }

    /// Mastery bands derived from memory stability (days).
    enum Mastery: Int, Comparable {
        case new = 0, learning, familiar, strong, mastered
        static func < (a: Mastery, b: Mastery) -> Bool { a.rawValue < b.rawValue }
        var label: String {
            switch self {
            case .new: return "New"
            case .learning: return "Learning"
            case .familiar: return "Familiar"
            case .strong: return "Strong"
            case .mastered: return "Mastered"
            }
        }
    }

    var mastery: Mastery {
        guard reps > 0, let s = stability else { return .new }
        if stateRaw != FSRS.State.review.rawValue { return .learning }
        switch s {
        case ..<3: return .learning
        case ..<21: return .familiar
        case ..<90: return .strong
        default: return .mastered
        }
    }
}

@Model
final class ReviewLogRecord {
    var languageId: String
    var conceptId: String
    var rating: Int
    var reviewedAt: Date
    var durationMs: Int
    var exerciseKind: String

    init(languageId: String, conceptId: String, rating: Int, reviewedAt: Date, durationMs: Int, exerciseKind: String) {
        self.languageId = languageId
        self.conceptId = conceptId
        self.rating = rating
        self.reviewedAt = reviewedAt
        self.durationMs = durationMs
        self.exerciseKind = exerciseKind
    }
}

@Model
final class LessonRecord {
    @Attribute(.unique) var key: String
    var languageId: String
    var unitId: String
    var attempts: Int
    var bestScore: Double
    var lastScore: Double
    var completedAt: Date?
    var lastAttemptAt: Date?

    init(languageId: String, unitId: String) {
        self.key = "\(languageId):\(unitId)"
        self.languageId = languageId
        self.unitId = unitId
        self.attempts = 0
        self.bestScore = 0
        self.lastScore = 0
    }

    /// Passing threshold for the lesson's completion assessment.
    static let passMark = 0.8
    var passed: Bool { bestScore >= LessonRecord.passMark }
}

/// A recorded mistake for weakness tracking (grammar / vocabulary / pronunciation).
@Model
final class MistakeRecord {
    var languageId: String
    var unitId: String
    var conceptId: String?
    var category: String
    var prompt: String
    var given: String
    var expected: String
    var createdAt: Date

    init(languageId: String, unitId: String, conceptId: String?, category: String, prompt: String, given: String, expected: String, createdAt: Date = Date()) {
        self.languageId = languageId
        self.unitId = unitId
        self.conceptId = conceptId
        self.category = category
        self.prompt = prompt
        self.given = given
        self.expected = expected
        self.createdAt = createdAt
    }
}

@Model
final class PronunciationAttemptRecord {
    var languageId: String
    var target: String
    var transcript: String
    var engine: String
    var wordMatchRatio: Double?
    var speakingRate: Double?
    var pauseCount: Int
    var intonationSimilarity: Double?
    var createdAt: Date

    init(languageId: String, target: String, transcript: String, engine: String, wordMatchRatio: Double?, speakingRate: Double?, pauseCount: Int, intonationSimilarity: Double?, createdAt: Date = Date()) {
        self.languageId = languageId
        self.target = target
        self.transcript = transcript
        self.engine = engine
        self.wordMatchRatio = wordMatchRatio
        self.speakingRate = speakingRate
        self.pauseCount = pauseCount
        self.intonationSimilarity = intonationSimilarity
        self.createdAt = createdAt
    }
}

@Model
final class ConversationRecord {
    var id: UUID
    var title: String
    var languageId: String
    var scenarioId: String?
    var createdAt: Date
    var updatedAt: Date
    var feedback: String?
    @Relationship(deleteRule: .cascade, inverse: \MessageRecord.conversation) var messages: [MessageRecord] = []

    init(title: String, languageId: String, scenarioId: String?) {
        self.id = UUID()
        self.title = title
        self.languageId = languageId
        self.scenarioId = scenarioId
        self.createdAt = Date()
        self.updatedAt = Date()
    }

    var orderedMessages: [MessageRecord] { messages.sorted { $0.createdAt < $1.createdAt } }
}

@Model
final class MessageRecord {
    var role: String  // "user" | "assistant" | "system"
    var text: String
    var createdAt: Date
    var conversation: ConversationRecord?

    init(role: String, text: String, createdAt: Date = Date()) {
        self.role = role
        self.text = text
        self.createdAt = createdAt
    }
}

/// User-created phrasebook entry (Secret Speaker / Babel). Private entries are hidden behind Face ID.
@Model
final class PhraseRecord {
    var id: UUID
    var languageId: String
    var english: String
    var target: String
    var category: String
    var isPrivate: Bool
    var source: String  // curated | apple-translation | tutor-generated | user
    var verified: Bool
    var createdAt: Date

    init(languageId: String, english: String, target: String, category: String, isPrivate: Bool, source: String, verified: Bool) {
        self.id = UUID()
        self.languageId = languageId
        self.english = english
        self.target = target
        self.category = category
        self.isPrivate = isPrivate
        self.source = source
        self.verified = verified
        self.createdAt = Date()
    }
}

/// Daily study log used for streaks.
@Model
final class StudyDayRecord {
    @Attribute(.unique) var day: String  // yyyy-MM-dd
    var minutes: Double
    var reviews: Int
    var lessons: Int

    init(day: String) {
        self.day = day
        self.minutes = 0
        self.reviews = 0
        self.lessons = 0
    }
}

/// Custom lesson produced by the lesson generator, with editable vocabulary.
@Model
final class CustomLessonRecord {
    var id: UUID
    var languageId: String
    var title: String
    var request: String
    var itemsJSON: Data
    var source: String
    var createdAt: Date
    var correctionNotes: String

    init(languageId: String, title: String, request: String, items: [CustomLessonItem], source: String) {
        self.id = UUID()
        self.languageId = languageId
        self.title = title
        self.request = request
        self.itemsJSON = (try? JSONEncoder().encode(items)) ?? Data()
        self.source = source
        self.createdAt = Date()
        self.correctionNotes = ""
    }

    var items: [CustomLessonItem] {
        get { (try? JSONDecoder().decode([CustomLessonItem].self, from: itemsJSON)) ?? [] }
        set { itemsJSON = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }
}

struct CustomLessonItem: Codable, Hashable, Identifiable {
    var id = UUID()
    var english: String
    var target: String
    var note: String
    /// "curated-match", "curated-mismatch", "unverified"
    var verification: String
}

enum PersistenceSchema {
    static let models: [any PersistentModel.Type] = [
        CardRecord.self, ReviewLogRecord.self, LessonRecord.self, MistakeRecord.self,
        PronunciationAttemptRecord.self, ConversationRecord.self, MessageRecord.self,
        PhraseRecord.self, StudyDayRecord.self, CustomLessonRecord.self,
    ]

    static func storeURL() -> URL {
        let dir = AppPaths.dataDirectory
        return dir.appendingPathComponent("Polyglot.store")
    }

    static func makeContainer(inMemory: Bool = false, url: URL? = nil) throws -> ModelContainer {
        let schema = Schema(models)
        let config: ModelConfiguration
        if inMemory {
            config = ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)
        } else {
            config = ModelConfiguration(schema: schema, url: url ?? storeURL())
        }
        return try ModelContainer(for: schema, configurations: [config])
    }
}
