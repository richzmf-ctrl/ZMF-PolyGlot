import SwiftUI

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @State private var page = 0
    private let store = ContentStore.shared

    var body: some View {
        NavigationStack {
            ZStack {
                Theme.backdrop
                TabView(selection: $page) {
                    welcome.tag(0)
                    languages.tag(1)
                    schedule.tag(2)
                }
                .tabViewStyle(.page(indexDisplayMode: .always))
            }
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    if page == 2 {
                        Button("Start") { settings.hasOnboarded = true }.accessibilityIdentifier("onboarding-start")
                    } else {
                        Button("Next") { withAnimation { page += 1 } }.accessibilityIdentifier("onboarding-next")
                    }
                }
            }
        }
    }

    private var welcome: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("ZMF POLYGLOT").font(.caption.weight(.bold)).tracking(4).foregroundStyle(Theme.accent)
                Text("The Language of My Ancestors").font(.largeTitle.weight(.bold))
                Text("Heritage Languages · V0.1.0").font(.headline).foregroundStyle(.secondary)
                GlassCard {
                    Label("Everything runs on this iPhone. No account, no subscription, no analytics.", systemImage: "lock.iphone")
                    Label("AI models are optional downloads. The course works without them.", systemImage: "arrow.down.circle")
                    Label("Every voice is labelled: Apple synthetic, your Personal Voice, your VoiceDNA clone, or your recording.", systemImage: "waveform.badge.exclamationmark")
                    Label("Features a language can't support on-device are shown as unavailable, never faked.", systemImage: "checkmark.seal")
                }
                .font(.subheadline)
            }
            .padding()
        }
    }

    private var languages: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Choose your languages").font(.title.weight(.bold))
                Text("Tap to add or remove. You can change roles any time in Languages.").font(.subheadline).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 10) {
                    ForEach(store.languages) { l in
                        Button { settings.toggle(l.id) } label: { LanguageChip(language: l, selected: settings.isActive(l.id)) }
                            .buttonStyle(.plain)
                    }
                }
                ForEach(settings.activeLanguages) { a in
                    if let l = store.language(a.languageId) {
                        HStack {
                            Text("\(l.flag) \(l.shortName)")
                            Spacer()
                            Picker("Role", selection: Binding(get: { a.role }, set: { settings.setRole(a.languageId, $0) })) {
                                ForEach(DailyPlanner.Role.allCases) { Text($0.label).tag($0) }
                            }
                            .pickerStyle(.menu)
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var schedule: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Text("Daily plan").font(.title.weight(.bold))
                GlassCard {
                    Stepper("Study \(settings.dailyMinutes) minutes a day", value: $settings.dailyMinutes, in: 5...120, step: 5)
                    Toggle("Lightweight mode (no large AI models)", isOn: $settings.lightweightMode)
                    Text("Lightweight mode keeps lessons, review, Apple voices and on-device recognition, and skips the tutor and voice-cloning models.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                GlassCard {
                    Text("Heritage profile").font(.headline)
                    Text("You can paste or scan your ancestry breakdown later in the Heritage tab. It is encrypted on this iPhone and never uploaded. Ancestry estimates describe geography, not languages you inherited.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            }
            .padding()
        }
    }
}
