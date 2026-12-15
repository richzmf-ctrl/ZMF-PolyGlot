import SwiftData
import SwiftUI

struct TodayView: View {
    @Binding var tab: AppTab
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.modelContext) private var context
    @Query private var cards: [CardRecord]
    @Query private var lessons: [LessonRecord]
    @State private var blocks: [DailyPlanner.Block] = []
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            header
            if let err = UserDefaults.standard.string(forKey: "storeError") {
                InfoBanner(text: err, systemImage: "exclamationmark.triangle", tint: Theme.warning)
            }
            SectionTitle(title: "Today's plan", subtitle: "\(settings.dailyMinutes) minutes across \(settings.activeLanguages.count) language(s)")
            if settings.activeLanguages.isEmpty {
                InfoBanner(text: "Add a language in the Languages tab to get a daily plan.")
            }
            ForEach(blocks) { b in
                NavigationLink { destination(for: b) } label: { blockCard(b) }
                    .buttonStyle(.plain)
            }
            SectionTitle(title: "Your languages")
            ForEach(settings.activeLanguages) { a in
                if let l = store.language(a.languageId) {
                    NavigationLink { LanguageDetailView(language: l) } label: { languageRow(l, role: a.role) }
                        .buttonStyle(.plain)
                }
            }
        }
        .navigationTitle("Today")
        .onAppear(perform: plan)
        .onChange(of: settings.activeLanguages) { _, _ in plan() }
        .onChange(of: settings.dailyMinutes) { _, _ in plan() }
    }

    private var header: some View {
        let study = StudyService(context: context)
        let streak = study.streak()
        let due = study.dueCount()
        return GlassCard {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(greeting).font(.title2.weight(.bold))
                    Text("J.A.R.V.I.S. has prepared your session.").font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "sparkles").font(.title).foregroundStyle(Theme.accent).accessibilityHidden(true)
            }
            HStack(spacing: 20) {
                stat("\(streak)", "day streak", "flame.fill")
                stat("\(due)", "reviews due", "clock.arrow.circlepath")
                stat("\(cards.filter { $0.mastery >= .familiar }.count)", "words retained", "brain.head.profile")
            }
        }
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 12 ? "Good morning" : (h < 18 ? "Good afternoon" : "Good evening")
    }

    private func stat(_ value: String, _ label: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Label(value, systemImage: icon).font(.headline.monospacedDigit()).foregroundStyle(Theme.accent)
            Text(label).font(.caption).foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private func blockCard(_ b: DailyPlanner.Block) -> some View {
        GlassCard {
            HStack {
                Image(systemName: icon(b.kind)).font(.title3).foregroundStyle(Theme.accent).frame(width: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(b.title).font(.headline)
                    Text(blockLanguages(b)).font(.subheadline)
                    Text(b.reason).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Text("\(b.minutes) min").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint("Opens this activity")
    }

    private func blockLanguages(_ b: DailyPlanner.Block) -> String {
        let a = store.language(b.languageId)?.shortName ?? b.languageId
        if let s = b.secondLanguageId, let l2 = store.language(s) { return "\(a) ↔ \(l2.shortName)" }
        if let u = b.unitId, let unit = store.unit(u) { return "\(a) · \(unit.title)" }
        return a
    }

    private func icon(_ k: DailyPlanner.BlockKind) -> String {
        switch k {
        case .review: return "clock.arrow.circlepath"
        case .newLesson: return "book.fill"
        case .weakness: return "target"
        case .speaking: return "mic.fill"
        case .switchDrill: return "arrow.left.arrow.right"
        case .heritage: return "globe.europe.africa.fill"
        case .tutor: return "bubble.left.and.bubble.right.fill"
        }
    }

    @ViewBuilder
    private func destination(for b: DailyPlanner.Block) -> some View {
        if let l = store.language(b.languageId) {
            switch b.kind {
            case .review: ReviewView(language: l)
            case .newLesson, .weakness, .heritage: LessonView(language: l, unitId: b.unitId ?? "u01")
            case .speaking: PronunciationLabView(language: l, unitId: b.unitId)
            case .switchDrill: SwitchDrillView(first: l, second: store.language(b.secondLanguageId ?? "") ?? l)
            case .tutor: TutorChatView(language: l, scenario: nil)
            }
        } else {
            Text("Language not found")
        }
    }

    private func languageRow(_ l: LanguageInfo, role: DailyPlanner.Role) -> some View {
        let p = StudyService(context: context).progress(l.id)
        return GlassCard {
            HStack {
                Text(l.flag).font(.title2).accessibilityHidden(true)
                VStack(alignment: .leading) {
                    Text(l.shortName).font(.headline)
                    Text("\(role.label) · est. \(p.estimatedLevel) · \(p.due) due").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                ProgressRing(value: Double(p.lessonsPassed) / 20).frame(width: 36, height: 36)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func plan() {
        let study = StudyService(context: context)
        let inputs = settings.activeLanguages.map { a -> DailyPlanner.LanguageInput in
            let passed = Set(lessons.filter { $0.languageId == a.languageId && $0.passed }.map(\.unitId))
            let next = store.units.first { !passed.contains($0.id) }?.id
            let p = study.progress(a.languageId)
            let speakable = store.language(a.languageId).map { SystemSpeech.hasVoice(for: $0.speechLocale) || AppleRecognizer.supportsOnDevice($0.speechLocale) } ?? false
            return .init(languageId: a.languageId, role: a.role, dueReviews: study.dueCount(a.languageId), nextUnit: next,
                         recentErrorUnits: study.weakUnits(a.languageId).map(\.unit), accuracy: p.accuracy,
                         speakingAvailable: speakable)
        }
        blocks = DailyPlanner.plan(minutes: settings.dailyMinutes, languages: inputs, interests: settings.interests,
                                   heritageRegionName: HeritageStore.load().ranked.first.flatMap { store.region($0.regionId)?.name })
    }
}
