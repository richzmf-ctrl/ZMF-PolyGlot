import SwiftUI

struct SpeakView: View {
    @EnvironmentObject private var settings: AppSettings
    private let store = ContentStore.shared

    var body: some View {
        let lang = store.language(settings.primaryLanguageId) ?? store.languages[0]
        ScreenScroll {
            SectionTitle(title: "Speak", subtitle: "Everything here runs on this iPhone")
            link("Talk with J.A.R.V.I.S.", "Tutor conversation in \(lang.shortName)", "bubble.left.and.bubble.right.fill") { TutorChatView(language: lang, scenario: nil) }
            link("Immersion Worlds", "\(store.scenarios.count) role-play scenarios", "globe") { ImmersionView() }
            link("Pronunciation Lab", "AccentDNA: recordings, minimal pairs, melody", "waveform.and.mic") { PronunciationLabView(language: lang, unitId: nil) }
            link("Secret Speaker", "Private phrasebooks behind \(BiometricGate.biometryName)", "lock.fill") { SecretSpeakerView() }
            link("Actor's Language Academy", "Scripts, line practice, scene partner", "theatermasks.fill") { ActorAcademyView() }
            link("Babel Translator", "Offline: curated, Apple on-device, experimental AI", "character.bubble.fill") { BabelView() }
        }
        .navigationTitle("Speak")
    }

    private func link<D: View>(_ t: String, _ s: String, _ i: String, @ViewBuilder _ d: @escaping () -> D) -> some View {
        NavigationLink { d() } label: {
            GlassCard {
                HStack {
                    Image(systemName: i).font(.title2).foregroundStyle(Theme.accent).frame(width: 36).accessibilityHidden(true)
                    VStack(alignment: .leading) { Text(t).font(.headline); Text(s).font(.caption).foregroundStyle(.secondary) }
                    Spacer()
                    Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
                }
            }
        }
        .buttonStyle(.plain)
    }
}

struct ImmersionView: View {
    @EnvironmentObject private var settings: AppSettings
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            InfoBanner(text: "Each world sets a role for the tutor and a goal for you. With no tutor model installed, scenes run as scripted practice from curated phrases.")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(store.scenarios) { sc in
                    let lang = store.language(sc.defaultLanguage ?? settings.primaryLanguageId) ?? store.languages[0]
                    NavigationLink { TutorChatView(language: lang, scenario: sc) } label: {
                        GlassCard(padding: 12) {
                            Image(systemName: sc.icon).font(.title2).foregroundStyle(Theme.accent).accessibilityHidden(true)
                            Text(sc.title).font(.headline)
                            Text("\(lang.flag) \(lang.shortName)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Immersion Worlds")
    }
}
