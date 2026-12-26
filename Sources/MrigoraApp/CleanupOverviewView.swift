import MrigoraCore
import SwiftUI

/// Scans code folders and caches together and shows one number:
/// how much space Mrigora can free.
struct CleanupOverviewView: View {
    let projects: DevCleanModel
    let caches: CachesModel
    let open: (Screen) -> Void
    @State private var selectedCard: CleanupSummary.CardKind?

    private var isScanning: Bool { projects.phase == .scanning || caches.phase == .scanning }
    private var hasScanned: Bool { projects.phase == .done && caches.phase == .done }
    private var summary: CleanupSummary {
        CleanupSummary(projects: projects.projects, caches: caches.entries)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                hero
                if hasScanned && !isScanning { cardGrid }
            }
            .padding(28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { if projects.phase == .idle && caches.phase == .idle { await scanAll() } }
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Developer Junk").font(.largeTitle.weight(.semibold))
            Text("To reclaim").font(.title3).foregroundStyle(.secondary)
            Text(isScanning || !hasScanned ? "…" : ByteFormat.string(summary.totalBytes))
                .font(.system(size: 56, weight: .bold, design: .rounded))
                .monospacedDigit()
                .contentTransition(.numericText())
            Text(subtitle).foregroundStyle(.secondary)
            HStack {
                Button(isScanning ? "Scanning…" : "Scan Again") { Task { await scanAll() } }
                    .disabled(isScanning)
                    .keyboardShortcut("r")
                Button("Add Code Folder…") { projects.chooseFolder(); open(.projects) }
            }
            .padding(.top, 4)
        }
    }

    private var subtitle: String {
        if isScanning { return "Looking through your code folders and toolchain caches." }
        if let roots = projects.rootsDescription {
            return "From projects in \(roots) and your toolchain caches."
        }
        return "No code folder found in your home folder. Add one to include projects."
    }

    @ViewBuilder private var cardGrid: some View {
        if summary.cards.isEmpty {
            ContentUnavailableView("All tidy", systemImage: "sparkles",
                                   description: Text("Nothing regenerable is taking up space."))
        } else {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 16, alignment: .top)],
                      alignment: .leading, spacing: 16) {
                ForEach(summary.cards) { card in
                    SummaryCardView(card: card)
                        .opensOnDoubleClick(isSelected: selectedCard == card.kind, select: { selectedCard = card.kind },
                                            open: { open(card.kind.screen) })
                }
            }
            if summary.reviewOnlyBytes > 0 {
                Text("Plus \(ByteFormat.string(summary.reviewOnlyBytes)) in Xcode Archives and simulators to review yourself.")
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
    }

    private func scanAll() async {
        async let projectScan: Void = projects.scan(roots: ProjectRoots.existing())
        async let cacheScan: Void = caches.refresh()
        _ = await (projectScan, cacheScan)
    }
}

private struct SummaryCardView: View {
    let card: CleanupSummary.Card

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
                Image(systemName: card.kind.symbol)
                    .font(.title2).foregroundStyle(card.kind.tint)
                Text(ByteFormat.string(card.bytes))
                    .font(.title.bold()).monospacedDigit()
                Text(card.kind.title).font(.headline)
                Text(card.kind.detail(count: card.itemCount))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Double-click to review").font(.callout.weight(.medium)).foregroundStyle(.tint)
            }
            .padding(18)
            .frame(maxWidth: .infinity, minHeight: 220, alignment: .topLeading)
            .background(.quaternary.opacity(0.5), in: .rect(cornerRadius: 14))
    }
}

private extension CleanupSummary.CardKind {
    var screen: Screen {
        switch self {
        case .staleProjects, .activeProjects: .projects
        case .xcode, .packageManagers: .caches
        }
    }

    var title: String {
        switch self {
        case .staleProjects: "Stale projects"
        case .activeProjects: "Active projects"
        case .xcode: "Xcode & Simulator"
        case .packageManagers: "Package managers"
        }
    }

    func detail(count: Int) -> String {
        switch self {
        case .staleProjects:
            "\(Plural.count(count, "project")) untouched for 90+ days. Dependencies reinstall when you return."
        case .activeProjects:
            "\(Plural.count(count, "project")) worked on recently. Cleaning means a reinstall on the next build."
        case .xcode: "\(Plural.count(count, "cache")) that Xcode rebuilds on the next build."
        case .packageManagers: "\(Plural.count(count, "cache")) from npm, pip, Homebrew and others."
        }
    }

    var symbol: String {
        switch self {
        case .staleProjects: "moon.zzz"
        case .activeProjects: "hammer"
        case .xcode: "swift"
        case .packageManagers: "shippingbox"
        }
    }

    var tint: Color {
        switch self {
        case .staleProjects: .purple
        case .activeProjects: .orange
        case .xcode: .blue
        case .packageManagers: .green
        }
    }
}
