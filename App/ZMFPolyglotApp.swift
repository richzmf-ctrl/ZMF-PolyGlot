import SwiftData
import SwiftUI

@main
struct ZMFPolyglotApp: App {
    @StateObject private var settings = AppSettings.shared
    @StateObject private var models = ModelManager.shared
    @StateObject private var voice = VoiceDNA.shared
    private let container: ModelContainer

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-uitest-reset") {
            AppSettings.shared.resetAll()
            AppSettings.shared.hasOnboarded = true
        }
        do {
            container = try PersistenceSchema.makeContainer(inMemory: args.contains("-uitest-reset"))
        } catch {
            // A damaged store must not brick the app: fall back to memory and tell the user in Settings.
            container = try! PersistenceSchema.makeContainer(inMemory: true)
            UserDefaults.standard.set("The progress database could not be opened (\(error.localizedDescription)). Progress this session is temporary.", forKey: "storeError")
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(settings)
                .environmentObject(models)
                .environmentObject(voice)
                .preferredColorScheme(settings.appearance.colorScheme)
                .tint(Theme.accent)
        }
        .modelContainer(container)
    }
}
