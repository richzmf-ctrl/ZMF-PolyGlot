import SwiftUI

struct SectionTitle: View {
    let title: String
    var subtitle: String? = nil
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.title3.weight(.semibold))
            if let subtitle { Text(subtitle).font(.footnote).foregroundStyle(.secondary) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// Shows where an audio clip comes from (synthetic / Personal Voice / VoiceDNA / recording).
struct SourceBadge: View {
    let source: VoiceSource
    var body: some View {
        Label(source.label, systemImage: source.isSynthetic ? "waveform.badge.exclamationmark" : "mic.fill")
            .font(.caption2)
            .foregroundStyle(.secondary)
            .accessibilityLabel(source.label)
    }
}

struct StatusPill: View {
    let status: Capability.Status
    var color: Color {
        switch status {
        case .available: return Theme.success
        case .experimental: return Theme.warning
        case .needsDownload, .needsSetup: return Theme.royal
        case .unavailable: return .gray
        }
    }
    var body: some View {
        Text(status.rawValue)
            .font(.caption2.weight(.semibold))
            .padding(.horizontal, 8).padding(.vertical, 3)
            .background(color.opacity(0.18), in: Capsule())
            .foregroundStyle(color)
    }
}

struct MetricRow: View {
    let title: String
    let metric: PronunciationReport.Metric
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.subheadline.weight(.semibold))
                Spacer()
                switch metric {
                case .measured(let v, _): Text(v).font(.subheadline.monospacedDigit()).foregroundStyle(Theme.accent)
                case .unavailable: Text("Not measured").font(.caption).foregroundStyle(.secondary)
                }
            }
            switch metric {
            case .measured(_, let d): Text(d).font(.caption).foregroundStyle(.secondary)
            case .unavailable(let r): Text(r).font(.caption).foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct WaveformView: View {
    let values: [Float]
    var color: Color = Theme.accent
    var body: some View {
        GeometryReader { g in
            let maxV = max(values.max() ?? 1, 0.0001)
            HStack(alignment: .center, spacing: 1) {
                ForEach(Array(values.enumerated()), id: \.offset) { _, v in
                    Capsule().fill(color)
                        .frame(height: max(2, CGFloat(v / maxV) * g.size.height))
                }
            }
            .frame(maxHeight: .infinity)
        }
        .accessibilityHidden(true)
    }
}

struct ContourView: View {
    let user: [Float]
    let reference: [Float]?

    private static func path(_ v: [Float], size: CGSize, lo: Float, span: Float) -> Path {
        Path { p in
            for (i, y) in v.enumerated() {
                let pt = CGPoint(x: size.width * CGFloat(i) / CGFloat(max(v.count - 1, 1)),
                                 y: size.height * (1 - CGFloat((y - lo) / span)))
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
        }
    }

    var body: some View {
        GeometryReader { g in
            let all = user + (reference ?? [])
            let lo = all.min() ?? -1
            let span = max((all.max() ?? 1) - lo, 0.5)
            ZStack {
                if let reference {
                    Self.path(reference, size: g.size, lo: lo, span: span)
                        .stroke(Color.secondary, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
                }
                Self.path(user, size: g.size, lo: lo, span: span).stroke(Theme.accent, lineWidth: 2.5)
            }
        }
        .accessibilityLabel("Pitch contour: solid line is you, dashed line is the reference")
    }
}

struct ProgressRing: View {
    let value: Double
    var lineWidth: CGFloat = 8
    var body: some View {
        ZStack {
            Circle().stroke(Theme.stroke, lineWidth: lineWidth)
            Circle().trim(from: 0, to: min(max(value, 0), 1))
                .stroke(Theme.accent, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .accessibilityValue("\(Int(value * 100)) percent")
    }
}

struct LanguageChip: View {
    let language: LanguageInfo
    var selected = false
    var body: some View {
        HStack(spacing: 6) {
            Text(language.flag).accessibilityHidden(true)
            Text(language.shortName).font(.subheadline.weight(.medium))
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
        .background(selected ? Theme.gold.opacity(0.3) : Theme.card, in: Capsule())
        .overlay(Capsule().strokeBorder(selected ? Theme.accent : Theme.stroke))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct InfoBanner: View {
    let text: String
    var systemImage = "info.circle"
    var tint: Color = Theme.royal
    var body: some View {
        Label(text, systemImage: systemImage)
            .font(.footnote)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Plays curated text with the best honest voice and shows its source label.
struct SpeakButton: View {
    let text: String
    let language: LanguageInfo
    var compact = false
    @State private var source: VoiceSource?
    @State private var unavailable = false
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Button {
                Task {
                    let s = await SystemSpeech.shared.speak(text, locale: language.speechLocale, rate: Float(settings.playbackRate))
                    source = s
                    unavailable = s == nil
                }
            } label: {
                Label(compact ? "" : "Listen", systemImage: "speaker.wave.2.fill")
            }
            .accessibilityLabel("Listen to \(text)")
            if let source, !compact { SourceBadge(source: source) }
            if unavailable { Text("No \(language.shortName) voice on this iPhone").font(.caption2).foregroundStyle(.secondary) }
        }
    }
}

extension View {
    func cardListRowStyle() -> some View {
        listRowBackground(Theme.card)
    }
}
