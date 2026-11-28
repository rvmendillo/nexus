import SwiftUI
import NexusKit

@main
struct NexusApp: App {
    @StateObject private var app = AppState.shared
    @StateObject private var ai = AIHub.shared
    @StateObject private var models = ModelStore.shared
    @StateObject private var lock = PrivacyLock.shared
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(app)
                .environmentObject(ai)
                .environmentObject(models)
                .environmentObject(lock)
                .preferredColorScheme(.dark)
                .tint(Theme.cyan)
                .onOpenURL { url in app.handleOpenURL(url) }
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .background:
                lock.lockIfNeeded()
            case .active:
                AIHub.shared.refreshAppleStatus()
                ModelStore.shared.refresh()
                if app.phase == .ready { Task { await app.scanInbox() } }
            default:
                break
            }
        }
    }
}

extension AppState {
    func handleOpenURL(_ url: URL) {
        if url.isFileURL {
            if url.pathExtension.lowercased() == "gguf" {
                Task {
                    if let spec = try? await ModelStore.shared.importGGUF(from: url) { toast = "Imported \(spec.name) to AI Models" }
                }
                return
            }
            // Files iOS put in Documents/Inbox become the local copy in Imported (so they're never re-queued);
            // files opened in place from other apps are copied there.
            let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("Inbox").standardizedFileURL.path
            enqueueImport([url], force: false, localCopy: url.standardizedFileURL.path.hasPrefix(inbox) ? .move : .copy)
            selectedTab = .connect
            return
        }
        guard url.scheme == "nexus" else { return }
        switch url.host {
        case "chat":
            selectedTab = .chat
            if let q = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "q" })?.value {
                ChatLaunchRequest.shared.pending = q
            }
        case "import": selectedTab = .connect
        case "you": selectedTab = .you
        default: break
        }
    }
}

/// Lets other screens (and URLs) open Chat with a question ready to send.
@MainActor
final class ChatLaunchRequest: ObservableObject {
    static let shared = ChatLaunchRequest()
    @Published var pending: String?
}

struct RootView: View {
    @EnvironmentObject var app: AppState
    @EnvironmentObject var lock: PrivacyLock

    var body: some View {
        ZStack {
            switch app.phase {
            case .launching:
                SplashView()
                    .transition(.opacity)
            case .ready:
                MainTabView()
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            case .failed(let message):
                ZStack {
                    CosmicBackground()
                    EmptyStateView(symbol: "exclamationmark.triangle.fill", title: "NEXUS couldn't start", message: message)
                        .padding()
                }
            }
            if lock.isLocked && app.phase == .ready {
                LockScreen().transition(.opacity)
            }
        }
        .task { await app.bootstrap() }
    }
}

struct SplashView: View {
    @EnvironmentObject var app: AppState
    @State private var draw: CGFloat = 0
    @State private var glow = false

    var body: some View {
        ZStack {
            CosmicBackground()
            VStack(spacing: 28) {
                Spacer()
                ConstellationLogo(progress: draw)
                    .frame(width: 168, height: 168)
                    .shadow(color: Theme.cyan.opacity(glow ? 0.8 : 0.3), radius: glow ? 30 : 12)
                VStack(spacing: 6) {
                    Text("NEXUS")
                        .font(.system(size: 42, weight: .heavy, design: .rounded))
                        .tracking(8)
                        .foregroundStyle(Theme.accentGradient)
                    Text("Your personal knowledge universe")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.7))
                }
                Spacer()
                VStack(spacing: 10) {
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.1))
                            Capsule().fill(Theme.accentGradient)
                                .frame(width: max(8, geo.size.width * app.launchProgress))
                                .shadow(color: Theme.cyan.opacity(0.7), radius: 8)
                        }
                    }
                    .frame(height: 6)
                    Text(app.launchMessage)
                        .font(.footnote.weight(.medium))
                        .foregroundStyle(.white.opacity(0.65))
                        .contentTransition(.opacity)
                }
                .padding(.horizontal, 56)
                Text("Private · On-device · No accounts")
                    .font(.caption2)
                    .foregroundStyle(.white.opacity(0.4))
                    .padding(.bottom, 24)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 1.1)) { draw = 1 }
            withAnimation(.easeInOut(duration: 1.4).repeatForever(autoreverses: true)) { glow = true }
        }
    }
}

/// The brand mark: three linked stars forming an "N" around a glowing core.
struct ConstellationLogo: View {
    var progress: CGFloat = 1
    private let nodes: [CGPoint] = [CGPoint(x: 0.27, y: 0.70), CGPoint(x: 0.27, y: 0.30), CGPoint(x: 0.50, y: 0.50), CGPoint(x: 0.73, y: 0.70), CGPoint(x: 0.73, y: 0.30)]
    var body: some View {
        GeometryReader { geo in
            let s = min(geo.size.width, geo.size.height)
            let pts = nodes.map { CGPoint(x: $0.x * s, y: $0.y * s) }
            ZStack {
                Circle().fill(RadialGradient(colors: [Theme.gold.opacity(0.55), .clear], center: .center, startRadius: 2, endRadius: s * 0.45))
                Ellipse().stroke(Theme.cyan.opacity(0.45), lineWidth: 2)
                    .frame(width: s * 0.95, height: s * 0.38)
                    .rotationEffect(.degrees(-28))
                    .opacity(Double(progress))
                Path { p in
                    p.move(to: pts[0]); p.addLine(to: pts[1]); p.addLine(to: pts[2]); p.addLine(to: pts[3]); p.addLine(to: pts[4])
                }
                .trim(from: 0, to: progress)
                .stroke(Theme.cyan, style: StrokeStyle(lineWidth: s * 0.06, lineCap: .round, lineJoin: .round))
                .shadow(color: Theme.cyan, radius: 8)
                Path { p in p.move(to: pts[0]); p.addLine(to: pts[2]); p.move(to: pts[2]); p.addLine(to: pts[4]) }
                    .trim(from: 0, to: progress)
                    .stroke(Theme.violet.opacity(0.8), style: StrokeStyle(lineWidth: s * 0.025, lineCap: .round))
                ForEach(0..<pts.count, id: \.self) { i in
                    Circle()
                        .fill(.white)
                        .overlay(Circle().fill(i == 2 ? Theme.gold : Theme.cyan).padding(s * (i == 2 ? 0.03 : 0.018)))
                        .frame(width: s * (i == 2 ? 0.13 : 0.085), height: s * (i == 2 ? 0.13 : 0.085))
                        .position(pts[i])
                        .scaleEffect(progress > CGFloat(i) / 5 ? 1 : 0.01)
                        .animation(.spring(duration: 0.5).delay(Double(i) * 0.12), value: progress)
                }
            }
        }
    }
}
