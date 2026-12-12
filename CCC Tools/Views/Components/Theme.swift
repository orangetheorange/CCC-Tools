import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

enum Theme {
    static let indigo = Color(red: 0.40, green: 0.35, blue: 1.00)
    static let sky = Color(red: 0.16, green: 0.64, blue: 1.00)
    static let mint = Color(red: 0.18, green: 0.80, blue: 0.62)
    static let coral = Color(red: 1.00, green: 0.42, blue: 0.42)
    static let amber = Color(red: 1.00, green: 0.72, blue: 0.22)

    static let brand = LinearGradient(colors: [indigo, sky], startPoint: .topLeading, endPoint: .bottomTrailing)

    static func verdictColor(_ code: String?) -> Color {
        switch code {
        case "AC": mint
        case "WA": coral
        case "TLE", "MLE", "OLE": amber
        case "RTE", "IR": .orange
        case "CE", "IE", "AB": .gray
        case "SC": .secondary
        default: sky
        }
    }
}

// MARK: - Cards

struct CardModifier: ViewModifier {
    var padding: CGFloat = 16
    var radius: CGFloat = 22

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.background.secondary.opacity(0.6), in: .rect(cornerRadius: radius))
            .overlay(RoundedRectangle(cornerRadius: radius).strokeBorder(.white.opacity(0.08)))
    }
}

extension View {
    func card(padding: CGFloat = 16, radius: CGFloat = 22) -> some View {
        modifier(CardModifier(padding: padding, radius: radius))
    }

    /// Liquid Glass where available, material elsewhere.
    @ViewBuilder func glass(radius: CGFloat = 22, tint: Color? = nil, interactive: Bool = false) -> some View {
        #if os(visionOS)
        self.background(.regularMaterial, in: .rect(cornerRadius: radius))
        #else
        self.glassEffect(interactive ? Glass.regular.tint(tint).interactive() : Glass.regular.tint(tint),
                         in: .rect(cornerRadius: radius))
        #endif
    }

    /// Fades and lifts a view in when it first appears, staggered by index.
    func appearAnimation(index: Int = 0) -> some View { modifier(AppearModifier(index: index)) }

    /// Cards that gently scale/fade as they scroll in and out of view.
    func scrollFade() -> some View {
        scrollTransition(.interactive, axis: .vertical) { view, phase in
            view.opacity(phase.isIdentity ? 1 : 0.35)
                .scaleEffect(phase.isIdentity ? 1 : 0.94)
                .blur(radius: phase.isIdentity ? 0 : 1.5)
        }
    }

    @ViewBuilder func inlineTitle() -> some View {
        #if os(iOS)
        self.navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    @ViewBuilder func codeInput() -> some View {
        #if os(iOS) || os(visionOS)
        self.textInputAutocapitalization(.never).autocorrectionDisabled()
        #else
        self.autocorrectionDisabled()
        #endif
    }
}

struct AppearModifier: ViewModifier {
    let index: Int
    @State private var shown = false

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown ? 0 : 18)
            .onAppear {
                withAnimation(.spring(response: 0.55, dampingFraction: 0.82).delay(Double(min(index, 12)) * 0.045)) {
                    shown = true
                }
            }
    }
}

// MARK: - Buttons

struct PressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .opacity(configuration.isPressed ? 0.85 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

struct GradientButtonStyle: ButtonStyle {
    var gradient: LinearGradient = Theme.brand
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(gradient, in: .capsule)
            .shadow(color: Theme.indigo.opacity(0.35), radius: configuration.isPressed ? 4 : 12, y: configuration.isPressed ? 2 : 6)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.spring(response: 0.25, dampingFraction: 0.7), value: configuration.isPressed)
    }
}

// MARK: - Small pieces

struct Pill: View {
    let text: String
    var icon: String? = nil
    var color: Color = .secondary

    var body: some View {
        HStack(spacing: 4) {
            if let icon { Image(systemName: icon).imageScale(.small) }
            Text(text)
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .foregroundStyle(color)
        .background(color.opacity(0.14), in: .capsule)
    }
}

struct SectionHeader: View {
    let title: String
    var icon: String? = nil
    var body: some View {
        HStack(spacing: 6) {
            if let icon { Image(systemName: icon).foregroundStyle(Theme.brand) }
            Text(title).font(.title3.bold())
            Spacer()
        }
    }
}

/// Animated mesh-gradient backdrop used behind hero cards.
struct AnimatedMesh: View {
    var colors: [Color] = [Theme.indigo, Theme.sky, .purple, Theme.mint, Theme.indigo, .pink, Theme.sky, .purple, Theme.indigo]

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30)) { context in
            let t = context.date.timeIntervalSinceReferenceDate
            let s = Float(sin(t * 0.6)) * 0.18
            let c = Float(cos(t * 0.45)) * 0.18
            MeshGradient(width: 3, height: 3, points: [
                [0, 0], [0.5, 0], [1, 0],
                [0, 0.5], [0.5 + s, 0.5 + c], [1, 0.5],
                [0, 1], [0.5 - c, 1], [1, 1],
            ], colors: colors)
        }
    }
}

struct ProgressRing: View {
    var progress: Double
    var lineWidth: CGFloat = 10
    var gradient: AngularGradient = AngularGradient(colors: [Theme.indigo, Theme.sky, Theme.mint, Theme.indigo], center: .center)

    var body: some View {
        ZStack {
            Circle().stroke(.quaternary, lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: max(0.001, min(progress, 1)))
                .stroke(gradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .animation(.spring(response: 0.9, dampingFraction: 0.8), value: progress)
    }
}

struct EmptyStateView: View {
    let icon: String
    let title: String
    let message: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 44))
                .foregroundStyle(Theme.brand)
                .symbolEffect(.pulse)
            Text(title).font(.title3.bold())
            Text(message).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: 420)
    }
}

enum Clipboard {
    static func copy(_ text: String) {
        #if canImport(UIKit)
        UIPasteboard.general.string = text
        #elseif canImport(AppKit)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #endif
    }
}
