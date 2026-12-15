import SwiftData
import SwiftUI
import Translation

/// Runs Apple's on-device Translation framework for one request at a time.
struct AppleTranslator: ViewModifier {
    @Binding var request: (text: String, from: String, to: String)?
    let completion: (Result<String, Error>) -> Void
    @State private var config: TranslationSession.Configuration?
    @State private var pending: String?

    func body(content: Content) -> some View {
        content
            .translationTask(config) { session in
                guard let text = pending else { return }
                pending = nil
                do {
                    let r = try await session.translate(text)
                    completion(.success(r.targetText))
                } catch {
                    completion(.failure(error))
                }
            }
            .onChange(of: request?.text) { _, _ in
                guard let r = request else { return }
                pending = r.text
                let src = Locale.Language(identifier: r.from), dst = Locale.Language(identifier: r.to)
                if config?.source == src && config?.target == dst {
                    config?.invalidate()
                } else {
                    config = TranslationSession.Configuration(source: src, target: dst)
                }
                request = nil
            }
    }
}

struct BabelView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var from = "en"
    @State private var to = AppSettings.shared.primaryLanguageId
    @State private var text = ""
    @State private var results: [TranslationResult] = []
    @State private var appleRequest: (text: String, from: String, to: String)?
    @State private var appleStatus: String?
    @State private var working = false
    private let store = ContentStore.shared

    var body: some View {
        let target = store.language(to) ?? store.languages[0]
        ScreenScroll {
            GlassCard {
                HStack {
                    Picker("From", selection: $from) { ForEach(store.languages) { Text($0.shortName).tag($0.id) } }
                    Button { let t = from; from = to; to = t } label: { Image(systemName: "arrow.left.arrow.right") }.accessibilityLabel("Swap languages")
                    Picker("To", selection: $to) { ForEach(store.languages) { Text($0.shortName).tag($0.id) } }
                }
                TextField("Text to translate", text: $text, axis: .vertical).lineLimit(2...6)
                    .padding(10).background(Theme.card, in: RoundedRectangle(cornerRadius: 10))
                HStack {
                    Button("Phrasebook") { results = Babel.curated(text, from: from, to: to) ; if results.isEmpty { appleStatus = "No curated match." } }
                        .buttonStyle(.gold)
                    Button("Apple on-device") { translateApple() }.buttonStyle(.secondary)
                }
                if !settings.lightweightMode && TutorEngine.runtimeAvailable {
                    Button(working ? "Generating…" : "Experimental (local AI)") { Task { await experimental(target) } }
                        .buttonStyle(.secondary).disabled(working)
                }
                if let appleStatus { Text(appleStatus).font(.caption).foregroundStyle(.secondary) }
            }
            ForEach(results) { r in
                GlassCard {
                    Text(r.tier.label).font(.caption.weight(.bold)).foregroundStyle(r.tier == .llmExperimental ? Theme.warning : Theme.accent)
                    Text(r.text).font(.title3).textSelection(.enabled)
                    if let n = r.note { Text(n).font(.caption).foregroundStyle(.secondary) }
                    VoicePlaybackButton(text: r.text, language: target)
                }
            }
            InfoBanner(text: "Babel never sends text off this iPhone. Apple's translation runs on-device once iOS has downloaded the language pair (iOS asks first). Unsupported pairs are reported, not guessed.", systemImage: "lock.shield")
        }
        .navigationTitle("Babel")
        .modifier(AppleTranslator(request: $appleRequest) { result in
            switch result {
            case .success(let t):
                results.insert(TranslationResult(text: t, tier: .appleOnDevice, note: nil), at: 0)
                appleStatus = nil
            case .failure(let e):
                appleStatus = "Apple translation unavailable for this pair: \(e.localizedDescription)"
            }
        })
    }

    private func translateApple() {
        guard let f = store.language(from), let t = store.language(to) else { return }
        Task {
            let fs = await CapabilityService.appleTranslationStatus(for: f)
            let ts = await CapabilityService.appleTranslationStatus(for: t)
            if fs == .unavailable || ts == .unavailable {
                appleStatus = "Apple's on-device translation does not support \(fs == .unavailable ? f.shortName : t.shortName)."
                return
            }
            appleRequest = (text, f.translationCode, t.translationCode)
        }
    }

    private func experimental(_ target: LanguageInfo) async {
        working = true
        defer { working = false }
        do {
            if let r = try await Babel.experimental(text, from: store.language(from), to: target) { results.append(r) }
            else { appleStatus = "No tutor model installed." }
        } catch { appleStatus = error.localizedDescription }
    }
}
