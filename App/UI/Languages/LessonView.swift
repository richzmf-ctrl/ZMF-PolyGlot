import SwiftData
import SwiftUI

struct LessonView: View {
    let language: LanguageInfo
    let unitId: String

    enum Phase { case reference, practice, assessment, summary }

    @Environment(\.modelContext) private var context
    @State private var lesson: LessonBuilder.Lesson?
    @State private var phase: Phase = .reference
    @State private var index = 0
    @State private var assessmentCorrect = 0
    @State private var missed: [Exercise] = []
    @State private var started = Date()

    var body: some View {
        ScreenScroll {
            if let lesson {
                switch phase {
                case .reference: reference(lesson)
                case .practice: run(lesson.practice, graded: false)
                case .assessment: run(lesson.assessment, graded: true)
                case .summary: summary(lesson)
                }
            } else {
                ProgressView()
            }
        }
        .navigationTitle(lesson?.unit.title ?? "Lesson")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if lesson == nil {
                lesson = LessonBuilder(includeListening: SystemSpeech.hasVoice(for: language.speechLocale),
                                       includeSpeaking: AppleRecognizer.supportsOnDevice(language.speechLocale) || language.whisperCode != nil)
                    .build(languageId: language.id, unitId: unitId)
            }
        }
    }

    @ViewBuilder
    private func reference(_ l: LessonBuilder.Lesson) -> some View {
        GlassCard {
            Text("\(l.unit.cefr) · Unit \(l.unit.number)").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
            Text(l.unit.title).font(.title2.weight(.bold))
            Text("Objective: \(l.unit.objective)").font(.subheadline)
        }
        if let g = l.grammar {
            GlassCard {
                Text(g.title).font(.headline)
                Text(g.explanation).font(.subheadline)
            }
        }
        SectionTitle(title: "Vocabulary", subtitle: "\(l.vocabulary.count) words")
        GlassCard {
            ForEach(l.vocabulary) { e in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.term).font(.headline)
                        Text(e.english).font(.subheadline).foregroundStyle(.secondary)
                        if !e.note.isEmpty { Text(e.note).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    SpeakButton(text: e.term, language: language, compact: true)
                }
                Divider()
            }
        }
        if !l.examples.isEmpty {
            SectionTitle(title: "Examples")
            GlassCard {
                ForEach(l.examples) { s in
                    VStack(alignment: .leading) {
                        Text(s.text).font(.body.weight(.medium))
                        Text(s.english).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        Button("Start practice") { phase = .practice; index = 0 }.buttonStyle(.gold).accessibilityIdentifier("start-practice")
        Button("Skip to the completion check") { phase = .assessment; index = 0 }.buttonStyle(.secondary)
    }

    @ViewBuilder
    private func run(_ items: [Exercise], graded: Bool) -> some View {
        if index < items.count {
            ProgressView(value: Double(index), total: Double(items.count)).tint(Theme.accent)
            Text(graded ? "Completion check \(index + 1) of \(items.count)" : "Practice \(index + 1) of \(items.count)")
                .font(.caption).foregroundStyle(.secondary)
            ExerciseView(exercise: items[index], language: language) { correct in
                handle(items[index], correct: correct, graded: graded)
            }
            .id(items[index].id)
        } else {
            Color.clear.onAppear { advancePhase(graded: graded) }
        }
    }

    private func handle(_ e: Exercise, correct: Bool?, graded: Bool) {
        let study = StudyService(context: context)
        if let cid = e.conceptId, let correct, e.kind != .introduce {
            let rating: FSRS.Rating = correct ? .good : .again
            _ = study.record(language.id, cid, rating: rating, exercise: e.kind.rawValue)
        }
        if let correct, !correct {
            study.recordMistake(language.id, unit: unitId, concept: e.conceptId, category: e.kind.rawValue,
                                prompt: e.prompt, given: "", expected: e.answer)
            missed.append(e)
        }
        if graded, correct == true { assessmentCorrect += 1 }
        index += 1
    }

    private func advancePhase(graded: Bool) {
        index = 0
        phase = graded ? .summary : .assessment
        if graded, let lesson {
            let score = lesson.assessment.isEmpty ? 0 : Double(assessmentCorrect) / Double(lesson.assessment.count)
            let study = StudyService(context: context)
            study.recordLesson(language.id, unitId, score: score)
            study.logStudy(minutes: Date().timeIntervalSince(started) / 60, lessons: 1)
        }
    }

    @ViewBuilder
    private func summary(_ l: LessonBuilder.Lesson) -> some View {
        let score = l.assessment.isEmpty ? 0 : Double(assessmentCorrect) / Double(l.assessment.count)
        GlassCard {
            HStack {
                ProgressRing(value: score, lineWidth: 10).frame(width: 70, height: 70)
                VStack(alignment: .leading) {
                    Text(score >= LessonRecord.passMark ? "Unit passed" : "Keep practising").font(.title2.weight(.bold))
                    Text("\(assessmentCorrect) of \(l.assessment.count) correct · pass mark \(Int(LessonRecord.passMark * 100))%").font(.subheadline)
                }
            }
            Text("Words from this unit are now in spaced review. They count as retained only after you recall them on later days.")
                .font(.caption).foregroundStyle(.secondary)
        }
        if !missed.isEmpty {
            SectionTitle(title: "To revisit")
            GlassCard {
                ForEach(missed) { e in
                    VStack(alignment: .leading) {
                        Text("\(e.prompt) → \(e.answer)").font(.subheadline)
                        Text(e.explanation).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
        Button("Try the completion check again") {
            assessmentCorrect = 0; missed = []; index = 0; phase = .assessment
        }
        .buttonStyle(.secondary)
    }
}

/// One exercise. Calls `done(true/false)` for graded answers, `done(nil)` for intro cards.
struct ExerciseView: View {
    let exercise: Exercise
    let language: LanguageInfo
    let done: (Bool?) -> Void

    @State private var typed = ""
    @State private var verdict: AnswerChecker.Verdict?
    @State private var chosen: String?
    @State private var built: [String] = []
    @State private var spoken: PronunciationReport?

    var body: some View {
        GlassCard {
            switch exercise.kind {
            case .introduce: introduce
            case .chooseMeaning, .chooseTerm, .listen: choose
            case .typeTerm: type
            case .orderWords: order
            case .speak: speak
            }
        }
        .onAppear {
            if exercise.kind == .listen, let t = exercise.audioText {
                Task { await SystemSpeech.shared.speak(t, locale: language.speechLocale) }
            }
        }
    }

    private var introduce: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("New word").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
            Text(exercise.prompt).font(.largeTitle.weight(.bold))
            Text(exercise.answer).font(.title3)
            if !exercise.explanation.isEmpty { Text(exercise.explanation).font(.caption).foregroundStyle(.secondary) }
            SpeakButton(text: exercise.prompt, language: language)
            Button("Continue") { done(nil) }.buttonStyle(.gold).accessibilityIdentifier("continue")
        }
    }

    private var choose: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(exercise.kind == .chooseTerm ? "Choose the \(language.shortName) word" : "What does this mean?")
                .font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
            if exercise.kind == .listen {
                if let t = exercise.audioText { SpeakButton(text: t, language: language) }
            } else {
                Text(exercise.prompt).font(.title.weight(.semibold))
            }
            ForEach(exercise.options, id: \.self) { o in
                Button { if chosen == nil { chosen = o } } label: {
                    HStack {
                        Text(o)
                        Spacer()
                        if chosen != nil, o == exercise.answer { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.success) }
                        else if chosen == o { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.danger) }
                    }
                }
                .buttonStyle(.secondary)
            }
            if let chosen {
                Text(exercise.explanation).font(.caption).foregroundStyle(.secondary)
                Button("Next") { done(chosen == exercise.answer) }.buttonStyle(.gold)
            }
        }
    }

    private var type: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Type in \(language.shortName)").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
            Text(exercise.prompt).font(.title.weight(.semibold))
            TextField("Your answer", text: $typed)
                .textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(10).background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                .disabled(verdict != nil)
                .onSubmit(check)
            if let verdict {
                switch verdict {
                case .correct: Label("Correct", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.success)
                case .accentMistake(let e): Label("Accepted — check the accents: \(e)", systemImage: "exclamationmark.circle").foregroundStyle(Theme.warning)
                case .typo(let e): Label("Accepted with a typo: \(e)", systemImage: "exclamationmark.circle").foregroundStyle(Theme.warning)
                case .wrong(let e): Label("Answer: \(e)", systemImage: "xmark.circle.fill").foregroundStyle(Theme.danger)
                }
                Text(exercise.explanation).font(.caption).foregroundStyle(.secondary)
                Button("Next") { done(verdict.isAcceptable) }.buttonStyle(.gold)
            } else {
                Button("Check", action: check).buttonStyle(.gold).disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }

    private func check() { verdict = AnswerChecker.check(typed, expected: exercise.answer) }

    private var order: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Build the sentence").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
            Text(exercise.prompt).font(.headline)
            Text(built.joined(separator: " ")).font(.title3).frame(minHeight: 30)
            let remaining = remainingWords
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 80))], spacing: 8) {
                ForEach(Array(remaining.enumerated()), id: \.offset) { _, w in
                    Button(w) { built.append(w) }.buttonStyle(.secondary)
                }
            }
            HStack {
                Button("Undo") { if !built.isEmpty { built.removeLast() } }.buttonStyle(.secondary)
                if remaining.isEmpty {
                    let ok = built.joined(separator: " ") == exercise.answer
                    Button(ok ? "Correct — next" : "Answer: \(exercise.answer)") { done(ok) }.buttonStyle(.gold)
                }
            }
        }
    }

    private var remainingWords: [String] {
        var pool = exercise.options
        for w in built { if let i = pool.firstIndex(of: w) { pool.remove(at: i) } }
        return pool
    }

    private var speak: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Say it aloud").font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
            Text(exercise.prompt).font(.title.weight(.semibold))
            SpeakButton(text: exercise.prompt, language: language)
            SpeakAndCheckView(target: exercise.prompt, language: language) { spoken = $0 }
            Button(spoken == nil ? "Skip" : "Next") { done(nil) }.buttonStyle(.secondary)
        }
    }
}
