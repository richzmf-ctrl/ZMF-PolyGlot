import MapKit
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct HeritageView: View {
    @State private var profile = HeritageStore.load()
    @State private var editing = false
    @State private var selected: HeritageRegion?
    @State private var camera: MapCameraPosition = .region(MKCoordinateRegion(
        center: CLLocationCoordinate2D(latitude: 51.0, longitude: 3.0), span: MKCoordinateSpan(latitudeDelta: 26, longitudeDelta: 36)))
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            Map(position: $camera, selection: Binding(get: { selected?.id }, set: { id in selected = id.flatMap { store.region($0) } })) {
                ForEach(store.regions) { r in
                    let pct = profile.percent(r.id)
                    Marker(r.name, systemImage: "mappin", coordinate: CLLocationCoordinate2D(latitude: r.lat, longitude: r.lon))
                        .tint(pct > 0 ? Theme.goldDeep : Theme.royal)
                        .tag(r.id)
                }
            }
            .mapStyle(.standard(elevation: .realistic))
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 20))
            .accessibilityLabel("Map of heritage regions")

            InfoBanner(text: store.regionDisclaimer, systemImage: "info.circle")

            HStack {
                SectionTitle(title: "Heritage Atlas", subtitle: profile.isEmpty ? "No profile yet — add yours" : "Your profile · updated \(profile.updatedAt.formatted(date: .abbreviated, time: .omitted))")
                Spacer()
                Button(profile.isEmpty ? "Add" : "Edit") { editing = true }.accessibilityIdentifier("heritage-edit")
            }
            NavigationLink { PassportView(profile: profile) } label: {
                GlassCard {
                    HStack {
                        Image(systemName: "book.closed.fill").font(.title2).foregroundStyle(Theme.accent).accessibilityHidden(true)
                        VStack(alignment: .leading) { Text("Heritage Passport").font(.headline); Text("Stamps earned through study").font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
            .buttonStyle(.plain)

            ForEach(sortedRegions) { r in
                NavigationLink { RegionDetailView(region: r, percent: profile.percent(r.id)) } label: { regionRow(r) }.buttonStyle(.plain)
            }
        }
        .navigationTitle("Heritage")
        .sheet(isPresented: $editing) {
            HeritageEditView(profile: profile) { p in
                profile = p
                try? HeritageStore.save(p)
            }
        }
        .navigationDestination(item: $selected) { r in RegionDetailView(region: r, percent: profile.percent(r.id)) }
    }

    private var sortedRegions: [HeritageRegion] {
        store.regions.sorted { profile.percent($0.id) > profile.percent($1.id) }
    }

    private func regionRow(_ r: HeritageRegion) -> some View {
        let pct = profile.percent(r.id)
        return GlassCard {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.name).font(.headline)
                    Text(r.group).font(.caption).foregroundStyle(.secondary)
                    Text(r.languages.compactMap { store.language($0)?.shortName }.joined(separator: " · ")).font(.caption2).foregroundStyle(Theme.accent)
                }
                Spacer()
                if pct > 0 {
                    Text(pct < 1 ? "<1%" : "\(Int(pct.rounded()))%").font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(Theme.accent)
                }
            }
            if pct > 0 { ProgressView(value: min(pct, 100), total: 100).tint(Theme.accent) }
        }
        .accessibilityElement(children: .combine)
    }
}

struct RegionDetailView: View {
    let region: HeritageRegion
    let percent: Double
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            GlassCard {
                Text(region.name).font(.title.weight(.bold))
                Text(region.group).font(.subheadline).foregroundStyle(.secondary)
                if percent > 0 {
                    Text("Your estimate: \(percent < 1 ? "<1" : String(Int(percent.rounded())))% — a geographic ancestry estimate, not evidence of the languages your ancestors spoke.")
                        .font(.caption)
                }
            }
            GlassCard { Text("History").font(.headline); Text(region.history).font(.subheadline) }
            GlassCard {
                Text("Languages & dialects").font(.headline)
                Text(region.dialects).font(.subheadline)
                ForEach(region.languages, id: \.self) { id in
                    if let l = store.language(id) {
                        NavigationLink { LanguageDetailView(language: l) } label: { Label("Study \(l.shortName)", systemImage: "book") }
                    }
                }
                ForEach(region.varieties, id: \.self) { id in
                    if let v = store.variety(id), let l = store.language(v.parent) {
                        NavigationLink { VarietiesView(language: l) } label: { Label(v.name, systemImage: "map") }
                    }
                }
            }
            GlassCard {
                Text("Culture & traditions").font(.headline)
                Text("Traditions are learned and lived, not inherited genetically.").font(.caption2).foregroundStyle(.secondary)
                ForEach(region.culture, id: \.self) { Label($0, systemImage: "sparkle").font(.subheadline) }
            }
            if !region.vocabulary.isEmpty {
                GlassCard {
                    Text("Regional words").font(.headline)
                    ForEach(region.vocabulary, id: \.self) { v in
                        HStack {
                            VStack(alignment: .leading) { Text(v.term).font(.subheadline.weight(.semibold)); Text(v.english).font(.caption).foregroundStyle(.secondary) }
                            Spacer()
                            if let l = store.language(v.lang) { SpeakButton(text: v.term, language: l, compact: true) }
                        }
                    }
                }
            }
        }
        .navigationTitle(region.name)
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct HeritageEditView: View {
    @State var profile: HeritageProfile
    let save: (HeritageProfile) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pasted = ""
    @State private var unmatched: [String] = []
    @State private var photo: PhotosPickerItem?
    @State private var ocrStatus: String?
    @State private var confirmDelete = false
    private let store = ContentStore.shared

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text("Your profile is encrypted on this iPhone and is never uploaded. Values are estimates from your ancestry provider; edit them freely.")
                        .font(.caption)
                }
                Section {
                    TextField("Paste your ancestry breakdown (e.g. “Region name 40%”)", text: $pasted, axis: .vertical).lineLimit(3...8)
                    Button("Read pasted text") { apply(pasted, source: "pasted") }.disabled(pasted.isEmpty)
                    PhotosPicker(selection: $photo, matching: .images) { Label("Import from screenshot (on-device OCR)", systemImage: "text.viewfinder") }
                    if let ocrStatus { Text(ocrStatus).font(.caption) }
                    if !unmatched.isEmpty {
                        Text("Lines not matched to a region: \(unmatched.joined(separator: "; "))").font(.caption).foregroundStyle(.secondary)
                    }
                } header: { Text("Import") }
                Section {
                    ForEach(store.regions) { r in
                        HStack {
                            Text(r.name).font(.subheadline)
                            Spacer()
                            TextField("0", value: Binding(get: { profile.percentages[r.id] ?? 0 },
                                                         set: { profile.percentages[r.id] = max(0, min(100, $0)) }),
                                      format: .number.precision(.fractionLength(0...1)))
                                .keyboardType(.decimalPad).multilineTextAlignment(.trailing).frame(width: 60)
                            Text("%")
                        }
                    }
                    Text("Total: \(String(format: "%.1f", profile.total))%").font(.caption).foregroundStyle(profile.total > 100.5 ? Theme.danger : .secondary)
                } header: { Text("Regions") }
                Section {
                    Button("Delete heritage profile", role: .destructive) { confirmDelete = true }
                }
            }
            .navigationTitle("Heritage profile")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { profile.updatedAt = Date(); save(profile); dismiss() }
                }
            }
            .onChange(of: photo) { _, item in Task { await ocr(item) } }
            .confirmationDialog("Delete your heritage profile from this iPhone?", isPresented: $confirmDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    HeritageStore.delete()
                    save(HeritageProfile())
                    dismiss()
                }
            }
        }
    }

    private func apply(_ text: String, source: String) {
        let r = HeritageParser.parse(text)
        for (k, v) in r.percentages { profile.percentages[k] = v }
        unmatched = r.unmatchedLines
        profile.source = source
        ocrStatus = "Found \(r.percentages.count) region(s). Check the values below before saving."
    }

    private func ocr(_ item: PhotosPickerItem?) async {
        guard let item else { return }
        ocrStatus = "Reading image on this iPhone…"
        do {
            guard let data = try await item.loadTransferable(type: Data.self), let img = UIImage(data: data) else {
                ocrStatus = "Could not open the image."
                return
            }
            let lines = try await TextRecognizer.lines(in: img)
            apply(lines.joined(separator: "\n"), source: "screenshot-ocr")
        } catch {
            ocrStatus = "OCR failed: \(error.localizedDescription)"
        }
    }
}

struct PassportView: View {
    let profile: HeritageProfile
    @Query private var lessons: [LessonRecord]
    @Query private var cards: [CardRecord]
    private let store = ContentStore.shared

    var body: some View {
        ScreenScroll {
            Text("Stamps are earned by studying a region's languages: one for your first passed unit, gold after five units and 50 retained words.")
                .font(.subheadline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 150))], spacing: 12) {
                ForEach(store.regions) { r in
                    let level = stamp(r)
                    GlassCard(padding: 12) {
                        Image(systemName: level == 2 ? "seal.fill" : (level == 1 ? "seal" : "circle.dashed"))
                            .font(.largeTitle).foregroundStyle(level == 2 ? Theme.gold : (level == 1 ? Theme.accent : .secondary))
                            .accessibilityHidden(true)
                        Text(r.name).font(.subheadline.weight(.semibold))
                        Text(level == 2 ? "Gold stamp" : (level == 1 ? "Stamped" : "Not yet")).font(.caption2).foregroundStyle(.secondary)
                        if profile.percent(r.id) > 0 { Text("In your profile").font(.caption2).foregroundStyle(Theme.accent) }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle("Heritage Passport")
    }

    private func stamp(_ r: HeritageRegion) -> Int {
        let langs = Set(r.languages)
        let passed = lessons.filter { langs.contains($0.languageId) && $0.passed }.count
        let retained = cards.filter { langs.contains($0.languageId) && $0.mastery >= .familiar }.count
        if passed >= 5 && retained >= 50 { return 2 }
        return passed >= 1 ? 1 : 0
    }
}
