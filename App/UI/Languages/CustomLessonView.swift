import SwiftData
import SwiftUI

/// Custom Lesson Generator: curated matches first, optional local-AI suggestions, every item labelled
/// with how it was verified, and every item editable.
struct CustomLessonView: View {
    let language: LanguageInfo
    @Environment(\.modelContext) private var context
    @EnvironmentObject private var settings: AppSettings
    @Query(sort: \CustomLessonRecord.createdAt, order: .reverse) private var saved: [CustomLessonRecord]
    @State private var request = ""
    @State private var working = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                TextField("e.g. ordering at a bakery, my grandfather's village, words for family", text: $request, axis: .vertical)
                    .lineLimit(2...4)
                Button(working ? "Building…" : "Build lesson") { Task { await build() } }
                    .disabled(working || request.trimmingCharacters(in: .whitespaces).isEmpty)
                if let error { Text(error).font(.caption).foregroundStyle(Theme.warning) }
                Text("Curated words that match your request are added first. If a tutor model is installed, it suggests extra phrases, which are checked against the curated course and marked “unverified” when they can't be.")
                    .font(.caption).foregroundStyle(.secondary)
            } header: { Text("New \(language.shortName) lesson") }
            Section {
                ForEach(saved.filter { $0.languageId == language.id }) { r in
                    NavigationLink { CustomLessonDetail(record: r, language: language) } label: {
                        VStack(alignment: .leading) {
                            Text(r.title).font(.headline)
                            Text("\(r.items.count) items · \(r.source)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                .onDelete { idx in
                    let mine = saved.filter { $0.languageId == language.id }
                    for i in idx { context.delete(mine[i]) }
                }
            } header: { Text("Saved") }
        }
        .navigationTitle("Custom lesson")
    }

    static func curatedItems(for request: String, language: LanguageInfo, store: ContentStore = .shared) -> [CustomLessonItem] {
        let words = Set(request.lowercased().split { !$0.isLetter }.map(String.init).filter { $0.count > 2 })
        let stop: Set<String> = ["the", "and", "for", "with", "words", "word", "about", "some", "phrases", "lesson", "my", "how"]
        let keys = words.subtracting(stop)
        var matches: [VocabEntry] = []
        for e in store.vocabulary(language.id) {
            let eng = Set(e.english.lowercased().split { !$0.isLetter }.map(String.init))
            let unitTitle = store.unit(e.unit)?.title.lowercased() ?? ""
            if !eng.isDisjoint(with: keys) || keys.contains(where: { unitTitle.contains($0) }) { matches.append(e) }
        }
        return matches.prefix(25).map { CustomLessonItem(english: $0.english, target: $0.term, note: $0.note, verification: "curated-match") }
    }

    static func verify(_ target: String, english: String, language: LanguageInfo, store: ContentStore = .shared) -> (String, String?) {
        let byEnglish = store.vocabulary(language.id).first { TextNormalizer.fold($0.english) == TextNormalizer.fold(english) }
        if let e = byEnglish {
            return AnswerChecker.check(target, expected: e.term).isAcceptable ? ("curated-match", nil) : ("curated-mismatch", e.term)
        }
        if store.lookup(target, languageId: language.id).isEmpty == false { return ("curated-match", nil) }
        return ("unverified", nil)
    }

    private func build() async {
        working = true
        defer { working = false }
        error = nil
        var items = Self.curatedItems(for: request, language: language)
        var source = "curated"
        if !settings.lightweightMode, TutorEngine.runtimeAvailable,
           let pick = ModelManager.shared.installedLLM(preferred: settings.selectedLLMId) {
            let (m, url) = pick
            let ctx = TutorContext(language: language, level: "A1", mode: .lessonGenerator, scenario: nil, focusUnits: [])
            do {
                let out = try await TutorEngine.shared.complete(system: TutorPrompt.system(ctx),
                                                               user: "Make 10 useful \(language.shortName) phrases for: \(request)",
                                                               modelPath: url.path, template: m.chatTemplate)
                for line in out.split(separator: "\n") {
                    let parts = line.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
                    guard parts.count >= 2, !parts[0].isEmpty else { continue }
                    let target = parts[0].replacingOccurrences(of: TutorPrompt.uncertainTag, with: "").trimmingCharacters(in: .whitespaces)
                    let (status, curated) = Self.verify(target, english: parts[1], language: language)
                    let note = curated.map { "Curated course uses: \($0)" } ?? (line.contains(TutorPrompt.uncertainTag) ? "Model marked this uncertain." : "")
                    items.append(CustomLessonItem(english: parts[1], target: target, note: note, verification: status))
                }
                source = "curated + \(m.name) (local)"
            } catch {
                self.error = error.localizedDescription
            }
        }
        guard !items.isEmpty else {
            error = "No curated words matched. Try different keywords, or install a tutor model for AI suggestions."
            return
        }
        let title = String(request.prefix(40))
        context.insert(CustomLessonRecord(languageId: language.id, title: title, request: request, items: items, source: source))
        request = ""
    }
}

struct CustomLessonDetail: View {
    @Bindable var record: CustomLessonRecord
    let language: LanguageInfo
    @State private var practice = false

    var body: some View {
        List {
            Section { Button("Practise these") { practice = true } }
            Section {
                ForEach($record.items) { $item in
                    VStack(alignment: .leading, spacing: 4) {
                        TextField(language.shortName, text: $item.target).font(.headline)
                        TextField("English", text: $item.english).font(.subheadline)
                        HStack {
                            Text(label(item.verification)).font(.caption2.weight(.semibold))
                                .foregroundStyle(item.verification == "curated-match" ? Theme.success : Theme.warning)
                            if !item.note.isEmpty { Text(item.note).font(.caption2).foregroundStyle(.secondary) }
                        }
                    }
                }
                .onDelete { record.items.remove(atOffsets: $0) }
            } header: { Text("Items (editable)") }
            Section {
                TextField("Corrections from a teacher or native speaker", text: $record.correctionNotes, axis: .vertical)
            } header: { Text("Notes") }
        }
        .navigationTitle(record.title)
        .sheet(isPresented: $practice) {
            NavigationStack { FlashcardsView(items: record.items, language: language) }
        }
    }

    private func label(_ v: String) -> String {
        switch v {
        case "curated-match": return "In curated course"
        case "curated-mismatch": return "Differs from curated course"
        default: return "Unverified (AI suggestion)"
        }
    }
}

struct FlashcardsView: View {
    let items: [CustomLessonItem]
    let language: LanguageInfo
    @Environment(\.dismiss) private var dismiss
    @State private var i = 0
    @State private var flipped = false

    var body: some View {
        ScreenScroll {
            if items.isEmpty {
                Text("No items")
            } else {
                let item = items[i % items.count]
                GlassCard {
                    Text(flipped ? item.target : item.english).font(.largeTitle.weight(.bold))
                    if flipped { SpeakButton(text: item.target, language: language) }
                }
                .onTapGesture { flipped.toggle() }
                .accessibilityAddTraits(.isButton)
                .accessibilityHint("Flips the card")
                Button(flipped ? "Next" : "Show") { if flipped { i += 1; flipped = false } else { flipped = true } }.buttonStyle(.gold)
                Text("\(i % items.count + 1) / \(items.count)").font(.caption).foregroundStyle(.secondary)
            }
        }
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } } }
    }
}
