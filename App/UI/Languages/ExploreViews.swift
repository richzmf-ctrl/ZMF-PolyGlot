import SwiftData
import SwiftUI

struct VarietiesView: View {
    let language: LanguageInfo
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            InfoBanner(text: "A language is a standardised system; a dialect is a regional or social variety of it; an accent is pronunciation only. Some modules below (e.g. Walloon, Low German, Bavarian, Scots) are separate languages or language varieties in their own right — each is labelled.")
            let list = store.varieties(for: language.id)
            if list.isEmpty {
                GlassCard { Text("No regional modules for \(language.shortName) yet.") }
            }
            ForEach(list) { v in
                GlassCard {
                    HStack {
                        Text(v.name).font(.headline)
                        Spacer()
                        Text(v.kind.capitalized).font(.caption2.weight(.semibold)).padding(5).background(Theme.gold.opacity(0.25), in: Capsule())
                    }
                    Text(v.region).font(.caption).foregroundStyle(.secondary)
                    Text(v.description).font(.subheadline)
                    ForEach(v.features, id: \.self) { f in Label(f, systemImage: "smallcircle.filled.circle").font(.caption) }
                    if !v.samples.isEmpty {
                        Divider()
                        ForEach(v.samples, id: \.self) { s in
                            VStack(alignment: .leading, spacing: 2) {
                                HStack { Text(s.variety).font(.subheadline.weight(.semibold)); Text("(standard: \(s.standard))").font(.caption).foregroundStyle(.secondary) }
                                Text(s.english).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    let hasVoice = SystemSpeech.hasVoice(for: v.speechLocale)
                    Text(hasVoice ? "iOS has a \(v.speechLocale) voice; regional pronunciation of the samples may still be standardised."
                                  : "No regional voice on iOS for this variety; samples are text only.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Regional modules")
    }
}

struct CompareView: View {
    @State private var a = "fr"
    @State private var b = "it"
    @State private var onlyCognates = true
    private let store = ContentStore.shared

    var body: some View {
        let cmp = CrossLanguageComparison(a, b)
        List {
            Section {
                ForEach(Array(CrossLanguageComparison.featuredPairs.enumerated()), id: \.offset) { _, p in
                    Button(p.2) { a = p.0; b = p.1 }
                }
            } header: { Text("Suggested pairs") }
            Section {
                Picker("First", selection: $a) { ForEach(store.languages) { Text($0.shortName).tag($0.id) } }
                Picker("Second", selection: $b) { ForEach(store.languages) { Text($0.shortName).tag($0.id) } }
                Text("Likely cognates by spelling: \(Int(cmp.cognateShare * 100))% of \(cmp.rows.count) shared concepts")
                    .font(.subheadline)
                Text("Spelling similarity is a hint, not proof of shared origin.").font(.caption).foregroundStyle(.secondary)
                Toggle("Show only likely cognates", isOn: $onlyCognates)
            }
            if !cmp.falseFriends.isEmpty {
                Section {
                    ForEach(cmp.falseFriends, id: \.self) { f in
                        VStack(alignment: .leading) {
                            Text("\(f.termA) (\(f.langA)) ≠ \(f.termB) (\(f.langB))").font(.headline)
                            Text("\(f.langA): \(f.meaningA) · \(f.langB): \(f.meaningB)").font(.caption)
                        }
                    }
                } header: { Text("False friends") }
            }
            Section {
                ForEach(cmp.rows.filter { !onlyCognates || $0.likelyCognate }.prefix(150)) { r in
                    HStack {
                        Text(r.a.term)
                        Spacer()
                        Text(r.concept.english).font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Text(r.b.term)
                    }
                    .accessibilityElement(children: .combine)
                }
            } header: { Text("Side by side") }
        }
        .navigationTitle("Compare")
    }
}

/// Rapid switching drill: alternate the target language on every prompt.
struct SwitchDrillView: View {
    let first: LanguageInfo
    let second: LanguageInfo
    @Environment(\.modelContext) private var context
    @State private var round = 0
    @State private var score = 0
    @State private var current: DrillItem?
    @State private var chosen: String?
    @State private var started = Date()
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            InfoBanner(text: "Answer in the language shown. The language switches every round.", systemImage: "arrow.left.arrow.right")
            Text("Round \(round + 1) · \(score) correct").font(.caption).foregroundStyle(.secondary)
            if let item = current {
                let lang = item.lang, entry = item.entry
                GlassCard {
                    Text("In \(lang.flag) \(lang.shortName):").font(.headline).foregroundStyle(Theme.accent)
                    Text(entry.english).font(.largeTitle.weight(.bold))
                    ForEach(item.options, id: \.self) { o in
                        Button(o) { answer(o, item) }.buttonStyle(.secondary)
                    }
                    if let chosen {
                        Text(chosen == entry.term ? "Correct" : "Answer: \(entry.term)")
                            .foregroundStyle(chosen == entry.term ? Theme.success : Theme.danger)
                        Button("Next") { next() }.buttonStyle(.gold)
                    }
                }
            }
        }
        .navigationTitle("Switching drill")
        .onAppear { if current == nil { next() } }
    }

    struct DrillItem {
        let lang: LanguageInfo
        let entry: VocabEntry
        let options: [String]
    }

    private func answer(_ o: String, _ item: DrillItem) {
        guard chosen == nil else { return }
        chosen = o
        let ok = o == item.entry.term
        if ok { score += 1 }
        _ = StudyService(context: context).record(item.lang.id, item.entry.conceptId, rating: ok ? .good : .again, exercise: "switch")
    }

    private func next() {
        chosen = nil
        let lang = round % 2 == 0 ? first : second
        round += 1
        let shared = Set(store.vocabulary(first.id).map(\.conceptId)).intersection(store.vocabulary(second.id).map(\.conceptId))
        let pool = store.vocabulary(lang.id).filter { shared.contains($0.conceptId) }
        guard let e = pool.randomElement() else { return }
        // Distractors deliberately include the other language's word for the same concept.
        var opts = Set([e.term])
        let other = round % 2 == 1 ? second : first
        if let twin = store.entry(other.id, concept: e.conceptId)?.term, twin != e.term { opts.insert(twin) }
        var tries = 0
        while opts.count < 4 && tries < 50, let d = pool.randomElement() { opts.insert(d.term); tries += 1 }
        current = DrillItem(lang: lang, entry: e, options: opts.shuffled())
    }
}
