import SwiftData
import SwiftUI

struct LanguagesView: View {
    @EnvironmentObject private var settings: AppSettings
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            SectionTitle(title: "Studying", subtitle: "Tap a language to open it. No lesson is locked.")
            ForEach(store.languages.filter { settings.isActive($0.id) }) { l in
                NavigationLink { LanguageDetailView(language: l) } label: { row(l) }.buttonStyle(.plain)
            }
            SectionTitle(title: "All core languages")
            ForEach(store.languages.filter { !settings.isActive($0.id) }) { l in
                NavigationLink { LanguageDetailView(language: l) } label: { row(l) }.buttonStyle(.plain)
            }
            SectionTitle(title: "Tools")
            NavigationLink { CompareView() } label: { tool("Compare languages", "Cognates, false friends and shared roots", "square.split.2x1") }.buttonStyle(.plain)
            NavigationLink { StoryMusicView() } label: { tool("Story & Music Academy", "Graded stories and original practice songs", "music.note.list") }.buttonStyle(.plain)
            SectionTitle(title: "Planned", subtitle: "Architecture is ready; content is not yet written")
            GlassCard {
                ForEach(store.futureLanguages) { f in
                    HStack { Text(f.name); Spacer(); Text(f.nativeName).foregroundStyle(.secondary); Text("Planned").font(.caption2).foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle("Languages")
    }

    private func row(_ l: LanguageInfo) -> some View {
        GlassCard {
            HStack {
                Text(l.flag).font(.title2).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(l.shortName).font(.headline)
                    Text("\(l.nativeName) · \(l.family)").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if settings.isActive(l.id) { Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent).accessibilityLabel("Active") }
            }
        }
    }

    private func tool(_ title: String, _ sub: String, _ icon: String) -> some View {
        GlassCard {
            HStack {
                Image(systemName: icon).font(.title3).foregroundStyle(Theme.accent).frame(width: 32).accessibilityHidden(true)
                VStack(alignment: .leading) { Text(title).font(.headline); Text(sub).font(.caption).foregroundStyle(.secondary) }
                Spacer()
                Image(systemName: "chevron.right").foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
    }
}

struct LanguageDetailView: View {
    let language: LanguageInfo
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query private var lessons: [LessonRecord]
    @State private var translationStatus: Capability.Status?
    private let store = ContentStore.shared

    var body: some View {
        let progress = StudyService(context: context).progress(language.id)
        ScreenScroll {
            GlassCard {
                HStack {
                    Text(language.flag).font(.largeTitle).accessibilityHidden(true)
                    VStack(alignment: .leading) {
                        Text(language.nativeName).font(.title2.weight(.bold))
                        Text(language.family).font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    VStack {
                        Text(progress.estimatedLevel).font(.title3.weight(.bold)).foregroundStyle(Theme.accent)
                        Text("estimated").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                Text("Studied \(progress.studied) · retained \(progress.mastered + progress.strong + progress.familiar) · due \(progress.due) · lessons passed \(progress.lessonsPassed)/20")
                    .font(.caption)
                Text("Level is estimated from words retained in spaced review, not from lessons completed.").font(.caption2).foregroundStyle(.secondary)
                Text("Content: \(language.reviewStatus)").font(.caption2).foregroundStyle(.secondary)
                Toggle("Include in daily plan", isOn: Binding(get: { settings.isActive(language.id) }, set: { _ in settings.toggle(language.id) }))
                if settings.isActive(language.id) {
                    Picker("Role", selection: Binding(get: { settings.activeLanguages.first { $0.languageId == language.id }?.role ?? .secondary },
                                                      set: { settings.setRole(language.id, $0) })) {
                        ForEach(DailyPlanner.Role.allCases) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.segmented)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                NavigationLink { ReviewView(language: language) } label: { tile("Review", "\(progress.due) due", "clock.arrow.circlepath") }
                NavigationLink { VocabularyView(language: language) } label: { tile("Vocabulary", "300 words", "text.book.closed") }
                NavigationLink { PronunciationLabView(language: language, unitId: nil) } label: { tile("Pronunciation", "AccentDNA", "waveform.and.mic") }
                NavigationLink { TutorChatView(language: language, scenario: nil) } label: { tile("Tutor", "J.A.R.V.I.S.", "bubble.left.and.bubble.right") }
                NavigationLink { VarietiesView(language: language) } label: { tile("Regional", "\(store.varieties(for: language.id).count) modules", "map") }
                NavigationLink { CustomLessonView(language: language) } label: { tile("Custom lesson", "Build your own", "wand.and.stars") }
            }
            .buttonStyle(.plain)

            SectionTitle(title: "On this iPhone")
            GlassCard {
                ForEach(CapabilityService.matrix(for: language, appleTranslation: translationStatus)) { c in
                    VStack(alignment: .leading, spacing: 2) {
                        HStack { Text(c.feature).font(.subheadline); Spacer(); StatusPill(status: c.status) }
                        Text(c.note).font(.caption2).foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .combine)
                }
            }

            SectionTitle(title: "Course", subtitle: "A0–A1 units released. A2–C2 are planned and not yet released.")
            ForEach(store.units) { u in
                let rec = lessons.first { $0.languageId == language.id && $0.unitId == u.id }
                NavigationLink { LessonView(language: language, unitId: u.id) } label: {
                    GlassCard {
                        HStack {
                            Text(u.cefr).font(.caption.weight(.bold)).padding(6).background(Theme.gold.opacity(0.25), in: Capsule())
                            VStack(alignment: .leading) {
                                Text(u.title).font(.headline)
                                Text(u.objective).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                            }
                            Spacer()
                            if let rec {
                                if rec.passed { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.success).accessibilityLabel("Passed") }
                                else { Text("\(Int(rec.bestScore * 100))%").font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
                .buttonStyle(.plain)
            }
            GlassCard {
                Text("Planned levels").font(.headline)
                ForEach(["A2", "B1", "B2", "C1", "C2"], id: \.self) { lvl in
                    HStack { Text(lvl).font(.subheadline.weight(.semibold)); Text("Not yet released").font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
        .navigationTitle(language.shortName)
        .task { translationStatus = await CapabilityService.appleTranslationStatus(for: language) }
    }

    private func tile(_ t: String, _ s: String, _ i: String) -> some View {
        GlassCard(padding: 12) {
            Image(systemName: i).font(.title3).foregroundStyle(Theme.accent).accessibilityHidden(true)
            Text(t).font(.headline)
            Text(s).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
