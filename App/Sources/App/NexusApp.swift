import SwiftUI
import NexusKit

@main
struct NexusApp: App {
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 12) {
                Text("NEXUS").font(.largeTitle.bold())
                Text("Core \(NexusKitInfo.version)").foregroundStyle(.secondary)
            }
            .accessibilityIdentifier("bootstrap.root")
        }
    }
}
