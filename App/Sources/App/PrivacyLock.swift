import SwiftUI
import LocalAuthentication

@MainActor
final class PrivacyLock: ObservableObject {
    static let shared = PrivacyLock()
    @Published var enabled: Bool = UserDefaults.standard.bool(forKey: "privacy.lock") {
        didSet { UserDefaults.standard.set(enabled, forKey: "privacy.lock") }
    }
    @Published private(set) var isLocked: Bool

    private init() { isLocked = UserDefaults.standard.bool(forKey: "privacy.lock") }

    func lockIfNeeded() { if enabled { isLocked = true } }

    func unlock() {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { isLocked = false; return }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Unlock your private NEXUS vault") { ok, _ in
            Task { @MainActor in if ok { withAnimation { self.isLocked = false } } }
        }
    }
}

struct LockScreen: View {
    @EnvironmentObject var lock: PrivacyLock
    var body: some View {
        ZStack {
            CosmicBackground()
            VStack(spacing: 22) {
                ConstellationLogo().frame(width: 110, height: 110)
                Text("NEXUS is locked").font(.title2.weight(.bold)).foregroundStyle(.white)
                Button { lock.unlock() } label: {
                    Label("Unlock", systemImage: "faceid").font(.headline).padding(.horizontal, 26).padding(.vertical, 12)
                }
                .buttonStyle(GlowButtonStyle())
            }
        }
        .onAppear { lock.unlock() }
    }
}
