import SwiftUI
import UIKit

/// ZMF visual identity: midnight navy, royal blue, champagne gold, frosted glass.
enum Theme {
    static func dynamic(light: UIColor, dark: UIColor) -> Color {
        Color(UIColor { $0.userInterfaceStyle == .dark ? dark : light })
    }

    static let navy = Color(red: 0.043, green: 0.082, blue: 0.188)            // #0B1530
    static let royal = Color(red: 0.180, green: 0.310, blue: 0.850)           // #2E4FD9
    static let gold = Color(red: 0.890, green: 0.784, blue: 0.561)            // #E3C88F
    static let goldDeep = Color(red: 0.690, green: 0.560, blue: 0.290)

    /// Gold on navy in dark mode; deep gold on ivory in light mode (keeps contrast ≥ 4.5:1 for text).
    static let accent = dynamic(light: UIColor(red: 0.50, green: 0.39, blue: 0.13, alpha: 1),
                                dark: UIColor(red: 0.890, green: 0.784, blue: 0.561, alpha: 1))
    static let background = dynamic(light: UIColor(red: 0.965, green: 0.953, blue: 0.925, alpha: 1),
                                     dark: UIColor(red: 0.031, green: 0.059, blue: 0.137, alpha: 1))
    static let card = dynamic(light: UIColor.white.withAlphaComponent(0.72),
                              dark: UIColor(red: 0.10, green: 0.15, blue: 0.30, alpha: 0.55))
    static let stroke = dynamic(light: UIColor(red: 0.69, green: 0.56, blue: 0.29, alpha: 0.35),
                                dark: UIColor(red: 0.89, green: 0.78, blue: 0.56, alpha: 0.28))
    static let success = Color(red: 0.20, green: 0.66, blue: 0.45)
    static let warning = Color(red: 0.93, green: 0.62, blue: 0.20)
    static let danger = Color(red: 0.86, green: 0.30, blue: 0.30)

    static var backdrop: some View {
        ZStack {
            background
            LinearGradient(colors: [royal.opacity(0.28), .clear, gold.opacity(0.10)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
        }
        .ignoresSafeArea()
    }
}

struct GlassCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(Theme.stroke, lineWidth: 1))
    }
}

struct ScreenScroll<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) { content }
                .padding(.horizontal)
                .padding(.bottom, 24)
        }
        .background(Theme.backdrop)
        .scrollContentBackground(.hidden)
    }
}

struct GoldButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .padding(.vertical, 12).padding(.horizontal, 18)
            .frame(maxWidth: .infinity)
            .foregroundStyle(Theme.navy)
            .background(LinearGradient(colors: [Theme.gold, Theme.goldDeep], startPoint: .top, endPoint: .bottom),
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .opacity(enabled ? (configuration.isPressed ? 0.8 : 1) : 0.45)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .padding(.vertical, 10).padding(.horizontal, 14)
            .frame(maxWidth: .infinity)
            .foregroundStyle(Theme.accent)
            .background(Theme.card, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.stroke))
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

extension ButtonStyle where Self == GoldButtonStyle { static var gold: GoldButtonStyle { .init() } }
extension ButtonStyle where Self == SecondaryButtonStyle { static var secondary: SecondaryButtonStyle { .init() } }
