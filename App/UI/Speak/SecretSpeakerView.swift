import SwiftData
import SwiftUI

struct SecretSpeakerView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query(sort: \PhraseRecord.createdAt, order: .reverse) private var phrases: [PhraseRecord]
    @State private var unlocked = false
    @State private var languageId = AppSettings.shared.primaryLanguageId
    @State private var category = "family"
    @State private var newEnglish = ""
    @State private var newTarget = ""
    @State private var practice: String?
    @State private var appleRequest: (text: String, from: String, to: String)?
    @State private var status: String?
    private let store = ContentStore.shared
    private let categories = ["family", "friends", "emotions", "compliments", "jokes", "casual", "thoughts"]

    var body: some View {
        Group {
            if unlocked { content } else { locked }
        }
        .navigationTitle("Secret Speaker")
    }

    private var locked: some View {
        ScreenScroll {
            GlassCard {
                Image(systemName: "lock.fill").font(.largeTitle).foregroundStyle(Theme.accent).accessibilityHidden(true)
                Text("Private phrasebooks").font(.title2.weight(.bold))
                Text("Unlock with \(BiometricGate.biometryName) to see your private phrases.").font(.subheadline)
                Button("Unlock") { Task { unlocked = await BiometricGate.authenticate(reason: "Open your private phrasebook") } }
                    .buttonStyle(.gold)
            }
        }
        .task { unlocked = await BiometricGate.authenticate(reason: "Open your private phrasebook") }
    }

    private var content: some View {
        let lang = store.language(languageId) ?? store.languages[0]
        return ScreenScroll {
            InfoBanner(text: "Speaking a less-common language can keep a conversation private from many listeners, but not from anyone who understands it. Secrecy is never guaranteed.", systemImage: "eye.slash")
            Picker("Language", selection: $languageId) { ForEach(store.languages) { Text("\($0.flag) \($0.shortName)").tag($0.id) } }
                .pickerStyle(.menu)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack {
                    ForEach(categories, id: \.self) { c in
                        Button(c.capitalized) { category = c }
                            .padding(.horizontal, 12).padding(.vertical, 6)
                            .background(category == c ? Theme.gold.opacity(0.3) : Theme.card, in: Capsule())
                    }
                }
            }
            SectionTitle(title: "Curated", subtitle: "From the course · \(lang.reviewStatus)")
            ForEach(store.sentences(lang.id, set: "secret", category: category)) { s in
                phraseCard(target: s.text, english: s.english, source: "Curated", lang: lang)
            }
            let mine = phrases.filter { $0.languageId == lang.id && $0.category == category }
            SectionTitle(title: "Yours", subtitle: "\(mine.count) saved on this iPhone")
            ForEach(mine) { p in
                phraseCard(target: p.target, english: p.english, source: p.verified ? "Yours · verified" : "Yours · \(p.source), unverified", lang: lang)
                    .contextMenu { Button("Delete", role: .destructive) { context.delete(p) } }
            }
            GlassCard {
                Text("Add a phrase").font(.headline)
                TextField("English", text: $newEnglish)
                HStack {
                    Button("Phrasebook") {
                        newTarget = Babel.curated(newEnglish, from: "en", to: lang.id).first?.text ?? ""
                        status = newTarget.isEmpty ? "No curated match — try Apple translation or type it yourself." : nil
                    }.buttonStyle(.secondary)
                    Button("Apple on-device") { appleRequest = (newEnglish, "en", lang.translationCode) }.buttonStyle(.secondary)
                }
                TextField("\(lang.shortName)", text: $newTarget)
                if let status { Text(status).font(.caption).foregroundStyle(.secondary) }
                Button("Save privately") {
                    let curated = !Babel.curated(newEnglish, from: "en", to: lang.id).filter { $0.text == newTarget }.isEmpty
                    context.insert(PhraseRecord(languageId: lang.id, english: newEnglish, target: newTarget, category: category,
                                                isPrivate: true, source: curated ? "curated" : "user", verified: curated))
                    newEnglish = ""; newTarget = ""
                }
                .buttonStyle(.gold)
                .disabled(newEnglish.isEmpty || newTarget.isEmpty)
            }
        }
        .modifier(AppleTranslator(request: $appleRequest) { r in
            switch r {
            case .success(let t): newTarget = t; status = "Apple on-device translation — unverified."
            case .failure(let e): status = "Apple translation unavailable: \(e.localizedDescription)"
            }
        })
        .sheet(item: Binding(get: { practice.map { PracticeItem(text: $0) } }, set: { practice = $0?.text })) { item in
            NavigationStack {
                ScreenScroll {
                    Text(item.text).font(.title2.weight(.bold))
                    VoicePlaybackButton(text: item.text, language: lang)
                    SpeakAndCheckView(target: item.text, language: lang)
                }
                .navigationTitle("Repeat after")
            }
        }
    }

    struct PracticeItem: Identifiable { let text: String; var id: String { text } }

    private func phraseCard(target: String, english: String, source: String, lang: LanguageInfo) -> some View {
        GlassCard {
            Text(target).font(.title3.weight(.semibold))
            Text(english).font(.caption).foregroundStyle(.secondary)
            Text(source).font(.caption2).foregroundStyle(.secondary)
            HStack {
                SpeakButton(text: target, language: lang, compact: true)
                Spacer()
                Button("Translate → my voice → repeat") { practice = target }.font(.caption.weight(.semibold))
            }
        }
    }
}
