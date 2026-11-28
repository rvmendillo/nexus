import SwiftUI
import UIKit

/// NEXUS visual language: deep-space gradients, luminous cyan/violet accents, glass cards.
enum Theme {
    static let indigo = Color(red: 0.039, green: 0.055, blue: 0.180)
    static let night = Color(red: 0.020, green: 0.027, blue: 0.090)
    static let cyan = Color(red: 0.471, green: 0.902, blue: 1.0)
    static let violet = Color(red: 0.667, green: 0.549, blue: 1.0)
    static let pink = Color(red: 1.0, green: 0.46, blue: 0.72)
    static let gold = Color(red: 1.0, green: 0.78, blue: 0.42)
    static let mint = Color(red: 0.45, green: 0.95, blue: 0.75)
    static let coral = Color(red: 1.0, green: 0.55, blue: 0.45)

    static let accentGradient = LinearGradient(colors: [cyan, violet], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let warmGradient = LinearGradient(colors: [gold, pink], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let background = LinearGradient(colors: [night, indigo, Color(red: 0.10, green: 0.05, blue: 0.22)], startPoint: .top, endPoint: .bottom)

    static let palette: [Color] = [cyan, violet, pink, gold, mint, coral, Color(red: 0.4, green: 0.6, blue: 1), Color(red: 0.95, green: 0.9, blue: 0.4)]
    static func color(for index: Int) -> Color { palette[abs(index) % palette.count] }
}

struct CosmicBackground: View {
    var body: some View {
        ZStack {
            Theme.background
            RadialGradient(colors: [Theme.violet.opacity(0.28), .clear], center: .topTrailing, startRadius: 10, endRadius: 420)
            RadialGradient(colors: [Theme.cyan.opacity(0.16), .clear], center: .bottomLeading, startRadius: 10, endRadius: 380)
            StarField(count: 50).opacity(0.55)
        }
        .ignoresSafeArea()
    }
}

struct StarField: View {
    let count: Int
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 8, paused: false)) { context in
            Canvas { ctx, size in
                let t = context.date.timeIntervalSinceReferenceDate
                var rng = SplitMix(seed: 7)
                for i in 0..<count {
                    let x = rng.next() * size.width
                    let y = rng.next() * size.height
                    let r = 0.6 + rng.next() * 1.4
                    let phase = rng.next() * 6.28
                    let alpha = 0.35 + 0.65 * (0.5 + 0.5 * sin(t * (0.6 + Double(i % 5) * 0.15) + phase))
                    ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: r, height: r)), with: .color(.white.opacity(alpha)))
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Double {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z = z ^ (z >> 31)
        return Double(z >> 11) / Double(1 << 53)
    }
}

struct GlassCard: ViewModifier {
    var padding: CGFloat = 16
    var cornerRadius: CGFloat = 22
    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.ultraThinMaterial)
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).fill(Color.white.opacity(0.04)))
                    .overlay(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).strokeBorder(LinearGradient(colors: [.white.opacity(0.22), .white.opacity(0.04)], startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 1))
            }
    }
}

extension View {
    func glassCard(padding: CGFloat = 16, cornerRadius: CGFloat = 22) -> some View { modifier(GlassCard(padding: padding, cornerRadius: cornerRadius)) }

    func cosmicScreen() -> some View {
        self.scrollContentBackground(.hidden).background(CosmicBackground())
    }

    /// Fades content that scrolls under the status bar on screens without a navigation bar.
    @MainActor
    func statusBarScrim() -> some View {
        overlay(alignment: .top) {
            LinearGradient(stops: [.init(color: Theme.night, location: 0), .init(color: Theme.night.opacity(0.9), location: 0.72), .init(color: Theme.night.opacity(0), location: 1)],
                           startPoint: .top, endPoint: .bottom)
                .frame(height: StatusBar.height + 12)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
    }

    @ViewBuilder func `if`<T: View>(_ condition: Bool, transform: (Self) -> T) -> some View {
        if condition { transform(self) } else { self }
    }
}

enum Haptics {
    static func tap() { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
    static func soft() { UIImpactFeedbackGenerator(style: .soft).impactOccurred() }
    static func success() { UINotificationFeedbackGenerator().notificationOccurred(.success) }
    static func error() { UINotificationFeedbackGenerator().notificationOccurred(.error) }
}

/// Height of the top safe area (status bar / Dynamic Island) of the app's window.
enum StatusBar {
    @MainActor static var height: CGFloat {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.flatMap { $0.windows }.first { $0.isKeyWindow } ?? scenes.first?.windows.first
        return window?.safeAreaInsets.top ?? 50
    }
}
