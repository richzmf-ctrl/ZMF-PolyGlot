import Foundation
import SwiftUI

struct ActiveLanguage: Codable, Hashable, Identifiable {
    var languageId: String
    var role: DailyPlanner.Role
    var id: String { languageId }
}

enum AppearanceMode: String, CaseIterable, Identifiable, Codable {
    case system, light, dark
    var id: String { rawValue }
    var colorScheme: ColorScheme? {
        switch self {
        case .system: return nil
        case .light: return .light
        case .dark: return .dark
        }
    }
}

/// User preferences. Stored in UserDefaults (non-sensitive). Sensitive data lives in SecureStore.
@MainActor
final class AppSettings: ObservableObject {
    static let shared = AppSettings()
    private let defaults: UserDefaults

    @Published var activeLanguages: [ActiveLanguage] { didSet { saveJSON(activeLanguages, "activeLanguages") } }
    @Published var dailyMinutes: Int { didSet { defaults.set(dailyMinutes, forKey: "dailyMinutes") } }
    @Published var interests: [String] { didSet { saveJSON(interests, "interests") } }
    @Published var appearance: AppearanceMode { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    @Published var lightweightMode: Bool { didSet { defaults.set(lightweightMode, forKey: "lightweightMode") } }
    @Published var appLockEnabled: Bool { didSet { defaults.set(appLockEnabled, forKey: "appLockEnabled") } }
    @Published var reminderEnabled: Bool { didSet { defaults.set(reminderEnabled, forKey: "reminderEnabled") } }
    @Published var reminderHour: Int { didSet { defaults.set(reminderHour, forKey: "reminderHour") } }
    @Published var selectedLLMId: String? { didSet { defaults.set(selectedLLMId, forKey: "selectedLLMId") } }
    @Published var selectedASRId: String? { didSet { defaults.set(selectedASRId, forKey: "selectedASRId") } }
    @Published var hasOnboarded: Bool { didSet { defaults.set(hasOnboarded, forKey: "hasOnboarded") } }
    @Published var playbackRate: Double { didSet { defaults.set(playbackRate, forKey: "playbackRate") } }
    @Published var hideSubtitles: Bool { didSet { defaults.set(hideSubtitles, forKey: "hideSubtitles") } }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func json<T: Decodable>(_ key: String, _ type: T.Type) -> T? {
            defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
        }
        activeLanguages = json("activeLanguages", [ActiveLanguage].self) ?? [
            ActiveLanguage(languageId: "fr", role: .primary),
            ActiveLanguage(languageId: "nl", role: .heritage),
        ]
        dailyMinutes = defaults.object(forKey: "dailyMinutes") as? Int ?? 20
        interests = json("interests", [String].self) ?? []
        appearance = AppearanceMode(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        lightweightMode = defaults.bool(forKey: "lightweightMode")
        appLockEnabled = defaults.bool(forKey: "appLockEnabled")
        reminderEnabled = defaults.bool(forKey: "reminderEnabled")
        reminderHour = defaults.object(forKey: "reminderHour") as? Int ?? 19
        selectedLLMId = defaults.string(forKey: "selectedLLMId")
        selectedASRId = defaults.string(forKey: "selectedASRId")
        hasOnboarded = defaults.bool(forKey: "hasOnboarded")
        playbackRate = defaults.object(forKey: "playbackRate") as? Double ?? 1.0
        hideSubtitles = defaults.bool(forKey: "hideSubtitles")
    }

    private func saveJSON<T: Encodable>(_ v: T, _ key: String) {
        defaults.set(try? JSONEncoder().encode(v), forKey: key)
    }

    var primaryLanguageId: String {
        activeLanguages.first { $0.role == .primary }?.languageId ?? activeLanguages.first?.languageId ?? "fr"
    }

    func isActive(_ id: String) -> Bool { activeLanguages.contains { $0.languageId == id } }

    func toggle(_ id: String, role: DailyPlanner.Role = .secondary) {
        if let i = activeLanguages.firstIndex(where: { $0.languageId == id }) {
            activeLanguages.remove(at: i)
        } else {
            activeLanguages.append(ActiveLanguage(languageId: id, role: role))
        }
    }

    func setRole(_ id: String, _ role: DailyPlanner.Role) {
        if role == .primary {
            for i in activeLanguages.indices where activeLanguages[i].role == .primary { activeLanguages[i].role = .secondary }
        }
        if let i = activeLanguages.firstIndex(where: { $0.languageId == id }) { activeLanguages[i].role = role }
    }

    func resetAll() {
        if let bundle = Bundle.main.bundleIdentifier { defaults.removePersistentDomain(forName: bundle) }
        activeLanguages = [ActiveLanguage(languageId: "fr", role: .primary)]
        dailyMinutes = 20
        interests = []
        appearance = .system
        lightweightMode = false
        appLockEnabled = false
        reminderEnabled = false
        selectedLLMId = nil
        selectedASRId = nil
        hasOnboarded = false
        hideSubtitles = false
        playbackRate = 1.0
    }
}
