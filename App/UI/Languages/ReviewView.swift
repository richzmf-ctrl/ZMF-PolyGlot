import SwiftData
import SwiftUI

/// FSRS review session. Shows predicted next intervals for each rating.
struct ReviewView: View {
    let language: LanguageInfo
    var forgottenOnly = false

    @Environment(\.modelContext) private var context
    @State private var queue: [CardRecord] = []
    @State private var revealed = false
    @State private var reviewed = 0
    @State private var shownAt = Date()
    @State private var loaded = false
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            if !loaded {
                ProgressView()
            } else if let card = queue.first, let entry = store.entry(language.id, concept: card.conceptId) {
                Text("\(queue.count) left · \(reviewed) reviewed").font(.caption).foregroundStyle(.secondary)
                GlassCard {
                    let recallTerm = card.reps % 2 == 0
                    Text(recallTerm ? "Recall the \(language.shortName) word" : "What does it mean?")
                        .font(.caption.weight(.bold)).foregroundStyle(Theme.accent)
                    Text(recallTerm ? entry.english : entry.term).font(.largeTitle.weight(.bold))
                    if revealed {
                        Divider()
                        Text(recallTerm ? entry.term : entry.english).font(.title2)
                        if !entry.note.isEmpty { Text(entry.note).font(.caption).foregroundStyle(.secondary) }
                        SpeakButton(text: entry.term, language: language)
                        Text("Mastery: \(card.mastery.label) · lapses \(card.lapses)").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                if revealed {
                    let preview = FSRS().preview(card.fsrsCard, at: Date())
                    HStack {
                        ForEach(FSRS.Rating.allCases, id: \.self) { r in
                            Button {
                                rate(card, r)
                            } label: {
                                VStack {
                                    Text(r.label).font(.subheadline.weight(.semibold))
                                    Text(Self.interval(preview[r] ?? 0)).font(.caption2.monospacedDigit())
                                }
                            }
                            .buttonStyle(.secondary)
                            .accessibilityIdentifier("rate-\(r.rawValue)")
                        }
                    }
                } else {
                    Button("Show answer") { revealed = true }.buttonStyle(.gold).accessibilityIdentifier("show-answer")
                }
            } else {
                GlassCard {
                    Image(systemName: "checkmark.seal.fill").font(.largeTitle).foregroundStyle(Theme.success).accessibilityHidden(true)
                    Text(reviewed > 0 ? "Session complete" : "Nothing due").font(.title2.weight(.bold))
                    Text(reviewed > 0 ? "\(reviewed) reviews recorded. The next ones are scheduled by FSRS."
                         : "New words enter review when you study a lesson.").font(.subheadline)
                }
                NavigationLink("Recover forgotten words") { ReviewView(language: language, forgottenOnly: true) }
                    .buttonStyle(.secondary)
            }
        }
        .navigationTitle(forgottenOnly ? "Forgotten words" : "Review")
        .onAppear(perform: load)
    }

    private func load() {
        guard !loaded else { return }
        let study = StudyService(context: context)
        queue = forgottenOnly ? Array(study.forgotten(language.id).prefix(30)) : study.dueCards(language.id, limit: 100)
        loaded = true
        shownAt = Date()
    }

    private func rate(_ card: CardRecord, _ r: FSRS.Rating) {
        let ms = Int(Date().timeIntervalSince(shownAt) * 1000)
        _ = StudyService(context: context).record(language.id, card.conceptId, rating: r, exercise: "review", durationMs: ms)
        queue.removeFirst()
        if r == .again { queue.append(card) }
        reviewed += 1
        revealed = false
        shownAt = Date()
    }

    static func interval(_ t: TimeInterval) -> String {
        if t < 3600 { return "\(max(1, Int(t / 60)))m" }
        if t < 86_400 { return "\(Int(t / 3600))h" }
        if t < 86_400 * 30 { return "\(Int(t / 86_400))d" }
        if t < 86_400 * 365 { return String(format: "%.1fmo", t / (86_400 * 30)) }
        return String(format: "%.1fy", t / (86_400 * 365))
    }
}

struct VocabularyView: View {
    let language: LanguageInfo
    @State private var query = ""
    @State private var unit = "all"
    @Query private var cards: [CardRecord]
    private let store = ContentStore.shared

    var body: some View {
        let mastery = Dictionary(cards.filter { $0.languageId == language.id }.map { ($0.conceptId, $0.mastery) }, uniquingKeysWith: { a, _ in a })
        List {
            Picker("Unit", selection: $unit) {
                Text("All units").tag("all")
                ForEach(store.units) { Text("\($0.number). \($0.title)").tag($0.id) }
            }
            .cardListRowStyle()
            ForEach(filtered) { e in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(e.term).font(.headline)
                        Text(e.english).font(.subheadline).foregroundStyle(.secondary)
                        if !e.note.isEmpty { Text(e.note).font(.caption2).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    Text((mastery[e.conceptId] ?? .new).label).font(.caption2).foregroundStyle(Theme.accent)
                    SpeakButton(text: e.term, language: language, compact: true)
                }
                .cardListRowStyle()
            }
        }
        .scrollContentBackground(.hidden)
        .background(Theme.backdrop)
        .searchable(text: $query, prompt: "Search \(language.shortName) or English")
        .navigationTitle("Vocabulary")
    }

    private var filtered: [VocabEntry] {
        let all = unit == "all" ? store.vocabulary(language.id) : store.vocabulary(language.id, unit: unit)
        let q = TextNormalizer.fold(query)
        guard !q.isEmpty else { return all }
        return all.filter { TextNormalizer.fold($0.term).contains(q) || TextNormalizer.fold($0.english).contains(q) }
    }
}
