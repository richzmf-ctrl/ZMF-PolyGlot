import SwiftData
import SwiftUI

struct PronunciationLabView: View {
    @State var language: LanguageInfo
    let unitId: String?
    @Query(sort: \PronunciationAttemptRecord.createdAt, order: .reverse) private var attempts: [PronunciationAttemptRecord]
    @State private var target = ""
    @State private var pairIndex = 0
    @EnvironmentObject private var settings: AppSettings
    private let store = ContentStore.shared
    private let pairs = MinimalPair.all()

    var body: some View {
        ScreenScroll {
            Picker("Language", selection: Binding(get: { language.id }, set: { id in if let l = store.language(id) { language = l; pick() } })) {
                ForEach(store.languages) { Text("\($0.flag) \($0.shortName)").tag($0.id) }
            }
            .pickerStyle(.menu)

            InfoBanner(text: "AccentDNA measures what it can on this iPhone: which words a recogniser heard, speaking rate, pauses and melody shape. It does not score individual sounds — no on-device model can do that reliably yet.", systemImage: "waveform.badge.magnifyingglass")

            GlassCard {
                Text("Practice phrase").font(.headline)
                TextField("Type any phrase, or pick one", text: $target, axis: .vertical).font(.title3)
                HStack {
                    Button("Random phrase") { pick() }.buttonStyle(.secondary)
                    Button("Slow reference") {
                        Task { _ = await SystemSpeech.shared.speak(target, locale: language.speechLocale, rate: 0.6) }
                    }.buttonStyle(.secondary)
                }
                VoicePlaybackButton(text: target, language: language)
                if !target.isEmpty { SpeakAndCheckView(target: target, language: language).id(target + language.id) }
            }

            let lp = pairs.filter { $0.language == language.id }
            SectionTitle(title: "Minimal pairs", subtitle: lp.isEmpty ? "None curated for \(language.shortName) yet" : "Words that differ by one sound")
            if !lp.isEmpty {
                let p = lp[pairIndex % lp.count]
                GlassCard {
                    HStack(spacing: 16) {
                        VStack { Text(p.a).font(.title.weight(.bold)); SpeakButton(text: p.a, language: language, compact: true) }
                        Text("vs").foregroundStyle(.secondary)
                        VStack { Text(p.b).font(.title.weight(.bold)); SpeakButton(text: p.b, language: language, compact: true) }
                    }
                    Text(p.contrast).font(.subheadline.monospaced())
                    Text(p.note).font(.caption).foregroundStyle(.secondary)
                    Button("Practise “\(p.a)”") { target = p.a }.buttonStyle(.secondary)
                    Button("Practise “\(p.b)”") { target = p.b }.buttonStyle(.secondary)
                    Button("Next pair") { pairIndex += 1 }.buttonStyle(.gold)
                }
            }

            let mine = attempts.filter { $0.languageId == language.id }.prefix(10)
            if !mine.isEmpty {
                SectionTitle(title: "Recent attempts")
                GlassCard {
                    ForEach(Array(mine)) { a in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(a.target).font(.subheadline.weight(.semibold))
                            Text("Heard “\(a.transcript)” · \(Int((a.wordMatchRatio ?? 0) * 100))% words recognised\(a.speakingRate.map { " · \(Int($0)) wpm" } ?? "")")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Pronunciation Lab")
        .onAppear { if target.isEmpty { pick() } }
    }

    private func pick() {
        let pool = unitId.map { store.sentences(language.id, set: "lesson", category: $0) } ?? store.sentences(language.id, set: "lesson")
        target = pool.randomElement()?.text ?? ""
    }
}
