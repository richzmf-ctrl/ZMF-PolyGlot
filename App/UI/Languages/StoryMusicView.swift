import SwiftUI

/// Story & Music Academy. Stories are the app's own graded texts. "Music" is call-and-response
/// rhythm chanting over a generated click track using curated phrases — no copyrighted lyrics.
struct StoryMusicView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var languageId = AppSettings.shared.primaryLanguageId
    @State private var showEnglish = true
    @State private var playingAll = false
    @State private var bpm = 80.0
    @State private var chanting = false
    @State private var chantLine: String?
    @State private var quizLine: Sentence?
    @State private var quizOptions: [String] = []
    @State private var quizAnswer: String?
    private let store = ContentStore.shared

    var body: some View {
        let language = store.language(languageId) ?? store.languages[0]
        let story = store.sentences(languageId, set: "story")
        ScreenScroll {
            Picker("Language", selection: $languageId) {
                ForEach(store.languages) { Text("\($0.flag) \($0.shortName)").tag($0.id) }
            }
            .pickerStyle(.menu)

            SectionTitle(title: "Story: The Village", subtitle: "A1 graded reader · original text")
            GlassCard {
                Toggle("Show English", isOn: $showEnglish)
                ForEach(story) { s in
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(s.text).font(.body.weight(.medium))
                            if showEnglish { Text(s.english).font(.caption).foregroundStyle(.secondary) }
                        }
                        Spacer()
                        SpeakButton(text: s.text, language: language, compact: true)
                    }
                }
                Button(playingAll ? "Playing…" : "Listen to the whole story") {
                    Task {
                        playingAll = true
                        for s in story { _ = await SystemSpeech.shared.speak(s.text, locale: language.speechLocale, rate: Float(settings.playbackRate)) }
                        playingAll = false
                    }
                }
                .buttonStyle(.secondary).disabled(playingAll)
            }
            GlassCard {
                Text("Comprehension").font(.headline)
                if let q = quizLine {
                    Text(q.text).font(.title3)
                    ForEach(quizOptions, id: \.self) { o in
                        Button(o) { quizAnswer = o }.buttonStyle(.secondary)
                    }
                    if let a = quizAnswer {
                        Text(a == q.english ? "Correct" : "Answer: \(q.english)").foregroundStyle(a == q.english ? Theme.success : Theme.danger)
                    }
                }
                Button("New question") {
                    quizLine = story.randomElement()
                    quizAnswer = nil
                    if let q = quizLine { quizOptions = ([q.english] + story.filter { $0.id != q.id }.shuffled().prefix(2).map(\.english)).shuffled() }
                }
                .buttonStyle(.gold)
            }

            SectionTitle(title: "Rhythm chant", subtitle: "Listen on the beat, then repeat in the gap")
            GlassCard {
                Slider(value: $bpm, in: 60...120, step: 5) { Text("Tempo") }
                Text("\(Int(bpm)) beats per minute").font(.caption)
                if let chantLine { Text(chantLine).font(.title3.weight(.semibold)) }
                Button(chanting ? "Chanting…" : "Start chant") { Task { await chant(language) } }
                    .buttonStyle(.gold).disabled(chanting)
                Text("Uses curated greetings and phrases with an Apple synthetic voice (labelled). Original practice material, not copyrighted songs.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Story & Music")
    }

    private func chant(_ language: LanguageInfo) async {
        chanting = true
        defer { chanting = false; chantLine = nil }
        let lines = store.sentences(language.id, set: "lesson", category: "u01").map(\.text) + store.sentences(language.id, set: "secret", category: "casual").map(\.text)
        let beat = 60.0 / bpm
        for line in lines.prefix(4) {
            await PlaybackEngine.shared.play(samples: Self.clicks(count: 4, interval: beat), sampleRate: 24_000)
            chantLine = line
            _ = await SystemSpeech.shared.speak(line, locale: language.speechLocale)
            chantLine = "Your turn: \(line)"
            await PlaybackEngine.shared.play(samples: Self.clicks(count: 4, interval: beat), sampleRate: 24_000)
        }
    }

    static func clicks(count: Int, interval: Double, sampleRate: Double = 24_000) -> [Float] {
        let n = Int(interval * sampleRate)
        var out = [Float](repeating: 0, count: n * count)
        for c in 0..<count {
            let f: Float = c == 0 ? 1500 : 1000
            for i in 0..<min(1200, n) {
                let t = Float(i) / Float(sampleRate)
                out[c * n + i] = 0.4 * sin(2 * .pi * f * t) * exp(-t * 60)
            }
        }
        return out
    }
}
