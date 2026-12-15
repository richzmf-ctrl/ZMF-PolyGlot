import SwiftData
import SwiftUI

enum AppTab: Hashable { case today, languages, speak, heritage, profile }

struct RootView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var context
    @State private var tab: AppTab = .today
    @State private var locked = false

    var body: some View {
        ZStack {
            TabView(selection: $tab) {
                NavigationStack { TodayView(tab: $tab) }
                    .tabItem { Label("Today", systemImage: "sun.horizon.fill") }.tag(AppTab.today)
                NavigationStack { LanguagesView() }
                    .tabItem { Label("Languages", systemImage: "character.book.closed.fill") }.tag(AppTab.languages)
                NavigationStack { SpeakView() }
                    .tabItem { Label("Speak", systemImage: "waveform") }.tag(AppTab.speak)
                NavigationStack { HeritageView() }
                    .tabItem { Label("Heritage", systemImage: "globe.europe.africa.fill") }.tag(AppTab.heritage)
                NavigationStack { ProfileView() }
                    .tabItem { Label("Profile", systemImage: "person.crop.circle") }.tag(AppTab.profile)
            }
            if locked {
                LockView { locked = false }
                    .transition(.opacity)
            }
        }
        .fullScreenCover(isPresented: Binding(get: { !settings.hasOnboarded }, set: { _ in })) {
            OnboardingView()
        }
        .onAppear { locked = settings.appLockEnabled }
        .onChange(of: scenePhase) { _, phase in
            if phase == .background && settings.appLockEnabled { locked = true }
            if phase == .background && settings.reminderEnabled { scheduleReminder() }
        }
    }

    private func scheduleReminder() {
        let study = StudyService(context: context)
        let lang = ContentStore.shared.language(settings.primaryLanguageId)
        let forgotten = settings.activeLanguages.reduce(0) { $0 + study.forgotten($1.languageId).count }
        let due = study.dueCount()
        let hour = settings.reminderHour
        Task { await ReviewReminder.schedule(hour: hour, dueCount: due, forgottenCount: forgotten, languageName: lang?.shortName ?? "") }
    }
}

struct LockView: View {
    let unlocked: () -> Void
    @State private var failed = false

    var body: some View {
        ZStack {
            Theme.backdrop
            VStack(spacing: 20) {
                Image(systemName: "lock.shield.fill").font(.system(size: 56)).foregroundStyle(Theme.accent)
                    .accessibilityHidden(true)
                Text("ZMF Polyglot is locked").font(.title2.weight(.semibold))
                Button("Unlock with \(BiometricGate.biometryName)") { attempt() }
                    .buttonStyle(.gold).frame(maxWidth: 280)
                if failed { Text("Authentication failed. Try again.").font(.footnote).foregroundStyle(.secondary) }
            }
            .padding()
        }
        .task { attempt() }
    }

    private func attempt() {
        Task {
            if await BiometricGate.authenticate(reason: "Unlock ZMF Polyglot") { unlocked() } else { failed = true }
        }
    }
}
