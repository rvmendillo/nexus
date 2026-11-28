import SwiftUI
import NexusKit

struct MainTabView: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        TabView(selection: $app.selectedTab) {
            Tab("Home", systemImage: "sparkles", value: MainTab.home) {
                NavigationStack { HomeView() }
            }
            Tab("Explore", systemImage: "point.3.filled.connected.trianglepath.dotted", value: MainTab.explore) {
                NavigationStack { ExploreView() }
            }
            Tab("Chat", systemImage: "bubble.left.and.text.bubble.right.fill", value: MainTab.chat) {
                NavigationStack { ChatView() }
            }
            Tab("You", systemImage: "person.crop.circle.badge.checkmark", value: MainTab.you) {
                NavigationStack { YouView() }
            }
            Tab("Connect", systemImage: "square.and.arrow.down.on.square.fill", value: MainTab.connect) {
                NavigationStack { ConnectView() }
            }
        }
        .overlay(alignment: .bottom) { StatusOverlay().padding(.bottom, 58) }
        .sheet(item: $app.pendingReimport) { job in
            ReimportSheet(job: job).presentationDetents([.medium])
        }
    }
}

/// Floating banners for background imports, analysis and short confirmations.
struct StatusOverlay: View {
    @EnvironmentObject var app: AppState

    var body: some View {
        VStack(spacing: 8) {
            if let job = app.importJobs.last(where: { !["Done", "Failed", "Already imported", "Waiting"].contains($0.phase) }) {
                banner(symbol: "square.and.arrow.down.fill", title: "Importing \(job.name)", detail: job.phase + (job.detail.isEmpty ? "" : " · \(job.detail)"), fraction: job.fraction)
            } else if let s = app.analysisStatus {
                banner(symbol: "brain.head.profile", title: "Updating your insights", detail: s.phase, fraction: s.fraction)
            }
            if let toast = app.toast {
                ToastView(text: toast)
                    .onAppear {
                        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { withAnimation { if app.toast == toast { app.toast = nil } } }
                    }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .padding(.horizontal, 16)
        .animation(.spring(duration: 0.4), value: app.analysisStatus)
        .animation(.spring(duration: 0.4), value: app.toast)
    }

    func banner(symbol: String, title: String, detail: String, fraction: Double) -> some View {
        HStack(spacing: 12) {
            ProgressRing(progress: fraction, lineWidth: 4).frame(width: 30, height: 30)
                .overlay(Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(.white))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                Text(detail).font(.caption).foregroundStyle(.white.opacity(0.65)).lineLimit(1)
            }
            Spacer()
            Text(fraction.percentString).font(.caption.monospacedDigit()).foregroundStyle(Theme.cyan)
        }
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 18, style: .continuous).fill(.ultraThinMaterial))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
        .shadow(color: .black.opacity(0.3), radius: 12)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct ReimportSheet: View {
    let job: AppState.ImportJob
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(spacing: 16) {
            GradientIcon(symbol: "checkmark.seal.fill", colors: [Theme.mint, Theme.cyan], size: 56)
            Text("Already imported").font(.title2.weight(.bold))
            Text("“\(job.name)” was imported \(formatDate(job.summary?.previousImportDate)). Nothing was duplicated.\n\nIf this export has changed, rescan it — NEXUS adds only new records and updates changed ones.")
                .multilineTextAlignment(.center).foregroundStyle(.secondary)
            Button { app.rescan(job); dismiss() } label: { Text("Rescan for updates").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12) }
                .buttonStyle(GlowButtonStyle())
            Button("Keep as is") { dismiss() }
        }
        .padding(24)
    }
}
