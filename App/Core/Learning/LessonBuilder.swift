import Foundation

struct SplitMix64: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}

enum ExerciseKind: String, Codable {
    case introduce, chooseMeaning, chooseTerm, typeTerm, listen, orderWords, speak
}

struct Exercise: Identifiable, Hashable {
    let id = UUID()
    let kind: ExerciseKind
    let languageId: String
    let unitId: String
    let conceptId: String?
    let prompt: String
    let answer: String
    let options: [String]
    let explanation: String
    /// Text to speak for listening / pronunciation exercises.
    let audioText: String?
    /// Graded exercises count toward the completion assessment.
    let isAssessment: Bool
}

/// Builds a lesson: reference material + practice + completion assessment, all from curated content.
struct LessonBuilder {
    let store: ContentStore
    var includeListening: Bool
    var includeSpeaking: Bool

    init(store: ContentStore = .shared, includeListening: Bool = true, includeSpeaking: Bool = false) {
        self.store = store
        self.includeListening = includeListening
        self.includeSpeaking = includeSpeaking
    }

    struct Lesson {
        let language: LanguageInfo
        let unit: CourseUnit
        let grammar: GrammarNote?
        let vocabulary: [VocabEntry]
        let examples: [Sentence]
        let practice: [Exercise]
        let assessment: [Exercise]
    }

    func build(languageId: String, unitId: String, seed: UInt64 = UInt64.random(in: 0...UInt64.max)) -> Lesson? {
        guard let lang = store.language(languageId), let unit = store.unit(unitId) else { return nil }
        var rng = SplitMix64(seed: seed)
        let vocab = store.vocabulary(languageId, unit: unitId)
        let all = store.vocabulary(languageId)
        let examples = store.sentences(languageId, set: "lesson", category: unitId)
        let grammar = store.grammar(languageId, unit: unitId)

        var practice: [Exercise] = []
        // Introduce in small groups, practising each group straight away.
        let groups = stride(from: 0, to: vocab.count, by: 5).map { Array(vocab[$0..<min($0 + 5, vocab.count)]) }
        for group in groups {
            for e in group {
                practice.append(Exercise(kind: .introduce, languageId: languageId, unitId: unitId, conceptId: e.conceptId,
                                         prompt: e.term, answer: e.english, options: [], explanation: e.note,
                                         audioText: e.term, isAssessment: false))
            }
            for e in group.shuffled(using: &rng) {
                practice.append(chooseMeaning(e, pool: vocab, all: all, rng: &rng, assessment: false))
            }
            if includeListening, let e = group.randomElement(using: &rng) {
                practice.append(listen(e, pool: vocab, all: all, rng: &rng))
            }
            for e in group.shuffled(using: &rng).prefix(2) {
                practice.append(chooseTerm(e, pool: vocab, all: all, rng: &rng, assessment: false))
            }
        }
        for s in examples {
            if let ex = orderWords(s, rng: &rng) { practice.append(ex) }
        }
        if includeSpeaking, let e = vocab.first(where: { $0.pos != "pronoun" }) {
            practice.append(Exercise(kind: .speak, languageId: languageId, unitId: unitId, conceptId: e.conceptId,
                                     prompt: e.term, answer: e.term, options: [], explanation: "Say the word aloud.",
                                     audioText: e.term, isAssessment: false))
        }

        // Completion assessment: 10 graded items drawn from the unit.
        var assessment: [Exercise] = []
        let sample = Array(vocab.shuffled(using: &rng).prefix(10))
        for (i, e) in sample.enumerated() {
            switch i % 3 {
            case 0: assessment.append(typeTerm(e))
            case 1: assessment.append(chooseTerm(e, pool: vocab, all: all, rng: &rng, assessment: true))
            default: assessment.append(chooseMeaning(e, pool: vocab, all: all, rng: &rng, assessment: true))
            }
        }
        return Lesson(language: lang, unit: unit, grammar: grammar, vocabulary: vocab, examples: examples,
                      practice: practice, assessment: assessment)
    }

    // MARK: - Exercise factories

    private func distractors(for e: VocabEntry, pool: [VocabEntry], all: [VocabEntry], key: (VocabEntry) -> String,
                             rng: inout SplitMix64) -> [String] {
        let correct = key(e)
        var candidates = pool.filter { $0.conceptId != e.conceptId && key($0) != correct }.map(key)
        if candidates.count < 3 {
            candidates += all.filter { $0.pos == e.pos && $0.conceptId != e.conceptId && key($0) != correct }.map(key)
        }
        var seen = Set<String>()
        let unique = candidates.shuffled(using: &rng).filter { seen.insert($0).inserted }
        return Array(unique.prefix(3))
    }

    func chooseMeaning(_ e: VocabEntry, pool: [VocabEntry], all: [VocabEntry], rng: inout SplitMix64, assessment: Bool) -> Exercise {
        let opts = (distractors(for: e, pool: pool, all: all, key: { $0.english }, rng: &rng) + [e.english]).shuffled(using: &rng)
        return Exercise(kind: .chooseMeaning, languageId: e.languageId, unitId: e.unit, conceptId: e.conceptId,
                        prompt: e.term, answer: e.english, options: opts, explanation: explanation(e),
                        audioText: e.term, isAssessment: assessment)
    }

    func chooseTerm(_ e: VocabEntry, pool: [VocabEntry], all: [VocabEntry], rng: inout SplitMix64, assessment: Bool) -> Exercise {
        let opts = (distractors(for: e, pool: pool, all: all, key: { $0.term }, rng: &rng) + [e.term]).shuffled(using: &rng)
        return Exercise(kind: .chooseTerm, languageId: e.languageId, unitId: e.unit, conceptId: e.conceptId,
                        prompt: e.english, answer: e.term, options: opts, explanation: explanation(e),
                        audioText: e.term, isAssessment: assessment)
    }

    func typeTerm(_ e: VocabEntry) -> Exercise {
        Exercise(kind: .typeTerm, languageId: e.languageId, unitId: e.unit, conceptId: e.conceptId,
                 prompt: e.english, answer: e.term, options: [], explanation: explanation(e),
                 audioText: e.term, isAssessment: true)
    }

    func listen(_ e: VocabEntry, pool: [VocabEntry], all: [VocabEntry], rng: inout SplitMix64) -> Exercise {
        let opts = (distractors(for: e, pool: pool, all: all, key: { $0.english }, rng: &rng) + [e.english]).shuffled(using: &rng)
        return Exercise(kind: .listen, languageId: e.languageId, unitId: e.unit, conceptId: e.conceptId,
                        prompt: "Listen and choose the meaning", answer: e.english, options: opts,
                        explanation: "\(e.term) = \(e.english)", audioText: e.term, isAssessment: false)
    }

    func orderWords(_ s: Sentence, rng: inout SplitMix64) -> Exercise? {
        let words = s.text.split(separator: " ").map(String.init)
        guard words.count >= 3 && words.count <= 12 else { return nil }
        var shuffled = words
        for _ in 0..<5 where shuffled == words { shuffled.shuffle(using: &rng) }
        return Exercise(kind: .orderWords, languageId: s.languageId, unitId: s.category, conceptId: nil,
                        prompt: s.english, answer: s.text, options: shuffled,
                        explanation: "\(s.text) — \(s.english)", audioText: s.text, isAssessment: false)
    }

    private func explanation(_ e: VocabEntry) -> String {
        var parts = ["\(e.term) = \(e.english)"]
        if !e.note.isEmpty { parts.append(e.note) }
        return parts.joined(separator: " · ")
    }
}
