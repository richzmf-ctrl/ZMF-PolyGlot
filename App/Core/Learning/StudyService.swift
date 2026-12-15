import Foundation
import SwiftData

/// Connects the FSRS scheduler with persistent per-language card records.
@MainActor
struct StudyService {
    let context: ModelContext
    var fsrs = FSRS()
    var now: () -> Date = Date.init

    func card(_ languageId: String, _ conceptId: String) -> CardRecord? {
        let key = "\(languageId):\(conceptId)"
        var d = FetchDescriptor<CardRecord>(predicate: #Predicate { $0.key == key })
        d.fetchLimit = 1
        return try? context.fetch(d).first
    }

    @discardableResult
    func ensureCard(_ languageId: String, _ conceptId: String) -> CardRecord {
        if let c = card(languageId, conceptId) { return c }
        let c = CardRecord(languageId: languageId, conceptId: conceptId, now: now())
        context.insert(c)
        return c
    }

    /// Records a review and reschedules the card with FSRS.
    @discardableResult
    func record(_ languageId: String, _ conceptId: String, rating: FSRS.Rating, exercise: String, durationMs: Int = 0) -> CardRecord {
        let c = ensureCard(languageId, conceptId)
        let t = now()
        if c.stateRaw == FSRS.State.review.rawValue && rating == .again { c.lapses += 1 }
        c.fsrsCard = fsrs.review(c.fsrsCard, rating: rating, at: t)
        c.reps += 1
        if rating == .again { c.incorrectCount += 1 } else { c.correctCount += 1 }
        context.insert(ReviewLogRecord(languageId: languageId, conceptId: conceptId, rating: rating.rawValue,
                                       reviewedAt: t, durationMs: durationMs, exerciseKind: exercise))
        logStudy(reviews: 1)
        try? context.save()
        return c
    }

    func dueCards(_ languageId: String? = nil, limit: Int = 200) -> [CardRecord] {
        let t = now()
        var d: FetchDescriptor<CardRecord>
        if let languageId {
            d = FetchDescriptor(predicate: #Predicate { $0.due <= t && $0.languageId == languageId && $0.reps > 0 },
                                sortBy: [SortDescriptor(\.due)])
        } else {
            d = FetchDescriptor(predicate: #Predicate { $0.due <= t && $0.reps > 0 }, sortBy: [SortDescriptor(\.due)])
        }
        d.fetchLimit = limit
        return (try? context.fetch(d)) ?? []
    }

    func dueCount(_ languageId: String? = nil) -> Int {
        let t = now()
        let d: FetchDescriptor<CardRecord>
        if let languageId {
            d = FetchDescriptor(predicate: #Predicate { $0.due <= t && $0.languageId == languageId && $0.reps > 0 })
        } else {
            d = FetchDescriptor(predicate: #Predicate { $0.due <= t && $0.reps > 0 })
        }
        return (try? context.fetchCount(d)) ?? 0
    }

    func cards(_ languageId: String) -> [CardRecord] {
        let d = FetchDescriptor<CardRecord>(predicate: #Predicate { $0.languageId == languageId })
        return (try? context.fetch(d)) ?? []
    }

    /// "Forgotten words": cards whose predicted recall has dropped below the threshold or that lapsed recently.
    func forgotten(_ languageId: String, threshold: Double = 0.7) -> [CardRecord] {
        let t = now()
        return cards(languageId).filter { c in
            guard c.reps > 0 else { return false }
            return fsrs.retrievability(of: c.fsrsCard, at: t) < threshold || c.lapses >= 2
        }.sorted { fsrs.retrievability(of: $0.fsrsCard, at: t) < fsrs.retrievability(of: $1.fsrsCard, at: t) }
    }

    struct LanguageProgress {
        var studied = 0
        var mastered = 0
        var strong = 0
        var familiar = 0
        var learning = 0
        var due = 0
        var accuracy: Double?
        var lessonsPassed = 0
        /// Independent estimate of level, from measured vocabulary retention and passed lessons only.
        var estimatedLevel: String {
            let retained = mastered + strong + familiar
            if retained >= 250 && lessonsPassed >= 18 { return "A1 (foundation complete)" }
            if retained >= 120 && lessonsPassed >= 8 { return "A1 (in progress)" }
            if retained >= 20 { return "A0+ (beginner)" }
            return "A0 (starting)"
        }
    }

    func progress(_ languageId: String) -> LanguageProgress {
        var p = LanguageProgress()
        var correct = 0, total = 0
        for c in cards(languageId) where c.reps > 0 {
            p.studied += 1
            switch c.mastery {
            case .mastered: p.mastered += 1
            case .strong: p.strong += 1
            case .familiar: p.familiar += 1
            case .learning, .new: p.learning += 1
            }
            correct += c.correctCount
            total += c.correctCount + c.incorrectCount
        }
        p.accuracy = total > 0 ? Double(correct) / Double(total) : nil
        p.due = dueCount(languageId)
        let ld = FetchDescriptor<LessonRecord>(predicate: #Predicate { $0.languageId == languageId })
        p.lessonsPassed = ((try? context.fetch(ld)) ?? []).filter(\.passed).count
        return p
    }

    func lessonRecord(_ languageId: String, _ unitId: String) -> LessonRecord {
        let key = "\(languageId):\(unitId)"
        var d = FetchDescriptor<LessonRecord>(predicate: #Predicate { $0.key == key })
        d.fetchLimit = 1
        if let r = try? context.fetch(d).first { return r }
        let r = LessonRecord(languageId: languageId, unitId: unitId)
        context.insert(r)
        return r
    }

    func recordLesson(_ languageId: String, _ unitId: String, score: Double) {
        let r = lessonRecord(languageId, unitId)
        r.attempts += 1
        r.lastScore = score
        r.bestScore = max(r.bestScore, score)
        r.lastAttemptAt = now()
        if score >= LessonRecord.passMark && r.completedAt == nil { r.completedAt = now() }
        logStudy(lessons: 1)
        try? context.save()
    }

    func recordMistake(_ languageId: String, unit: String, concept: String?, category: String, prompt: String, given: String, expected: String) {
        context.insert(MistakeRecord(languageId: languageId, unitId: unit, conceptId: concept, category: category,
                                     prompt: prompt, given: given, expected: expected, createdAt: now()))
    }

    func recentMistakes(_ languageId: String, limit: Int = 50) -> [MistakeRecord] {
        var d = FetchDescriptor<MistakeRecord>(predicate: #Predicate { $0.languageId == languageId },
                                                sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        d.fetchLimit = limit
        return (try? context.fetch(d)) ?? []
    }

    /// Units ranked by recent error count (grammar weakness signal).
    func weakUnits(_ languageId: String) -> [(unit: String, errors: Int)] {
        var counts: [String: Int] = [:]
        for m in recentMistakes(languageId, limit: 200) { counts[m.unitId, default: 0] += 1 }
        return counts.sorted { $0.value > $1.value }.map { ($0.key, $0.value) }
    }

    // MARK: - Streaks

    func logStudy(minutes: Double = 0, reviews: Int = 0, lessons: Int = 0) {
        let key = Streak.dayKey(now())
        var d = FetchDescriptor<StudyDayRecord>(predicate: #Predicate { $0.day == key })
        d.fetchLimit = 1
        let rec: StudyDayRecord
        if let r = try? context.fetch(d).first { rec = r } else { rec = StudyDayRecord(day: key); context.insert(rec) }
        rec.minutes += minutes
        rec.reviews += reviews
        rec.lessons += lessons
    }

    func streak() -> Int {
        let days = Set(((try? context.fetch(FetchDescriptor<StudyDayRecord>())) ?? [])
            .filter { $0.reviews > 0 || $0.lessons > 0 || $0.minutes > 0 }.map(\.day))
        return Streak.count(days: days, today: now())
    }
}

enum Streak {
    static func dayKey(_ d: Date, calendar: Calendar = .current) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    /// Consecutive study days ending today (or yesterday, if today has no activity yet).
    static func count(days: Set<String>, today: Date, calendar: Calendar = .current) -> Int {
        var cursor = today
        if !days.contains(Streak.dayKey(cursor, calendar: calendar)) {
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor)!
        }
        var n = 0
        while days.contains(Streak.dayKey(cursor, calendar: calendar)) {
            n += 1
            cursor = calendar.date(byAdding: .day, value: -1, to: cursor)!
        }
        return n
    }
}
