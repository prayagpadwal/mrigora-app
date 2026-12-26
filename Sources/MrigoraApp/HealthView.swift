import Charts
import MrigoraCore
import SwiftUI

/// Mac Health: live readings in plain words, every second.
struct HealthView: View {
    let health: HealthModel
    @AppStorage(MenuBarReadings.key) private var showsReadings = false
    @State private var span = HealthModel.Span.hour
    @State private var busiestBy = BusiestBy.processor

    enum BusiestBy: String, CaseIterable, Identifiable {
        case processor = "Processor", memory = "Memory", energy = "Energy", disk = "Disk"
        var id: Self { self }

        func value(of app: AppGroup) -> Double {
            switch self {
            case .processor: app.cpu
            case .memory: Double(app.memory)
            case .energy: app.watts
            case .disk: app.disk
            }
        }

        func format(_ app: AppGroup) -> String {
            switch self {
            case .processor: String(format: "%.0f%%", app.cpu * 100)
            case .memory: ByteFormat.memory(app.memory)
            case .energy: String(format: "%.1f W", app.watts)
            case .disk: ByteFormat.string(Int64(app.disk)) + "/s"
            }
        }

        var columnWidth: CGFloat { self == .processor ? 48 : 76 }
    }

    private let columns = [GridItem(.adaptive(minimum: 280), spacing: 16)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                header
                LazyVGrid(columns: columns, alignment: .leading, spacing: 16) {
                    cpuCard
                    heatCard
                    networkCard
                    memoryCard
                    storageCard
                    sleepCard
                    if let battery = health.battery { batteryCard(battery) }
                }
                HStack(alignment: .top, spacing: 16) {
                    busiestCard
                    historyCard
                }
                Toggle("Show processor, memory and network in the menu bar", isOn: $showsReadings)
                    .toggleStyle(.checkbox)
                    .foregroundStyle(.secondary)
            }
            .padding(28)
        }
        .onAppear { health.watch() }
        .onDisappear { health.unwatch() }
    }

    private var header: some View {
        let score = health.score
        return HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Health").font(.largeTitle.weight(.semibold))
                Text("Live, every second · Up for \(Self.uptime)").foregroundStyle(.secondary)
            }
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 6)
                Circle().trim(from: 0, to: Double(score.value) / 100)
                    .stroke(Self.color(for: score.rating), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(score.value)").font(.title3.weight(.semibold)).monospacedDigit()
            }
            .frame(width: 56, height: 56)
            VStack(alignment: .leading, spacing: 2) {
                Text(score.rating.rawValue).font(.headline)
                Text(score.advice ?? "Nothing needs doing.").font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    // MARK: Cards

    private var cpuCard: some View {
        HealthCard(title: "Processor", symbol: "cpu", value: Self.percent(health.cpu)) {
            let counts = health.coreCounts
            Text(counts.efficiency > 0
                 ? "\(health.cores.count) cores · \(counts.performance) performance, \(counts.efficiency) efficiency"
                 : "\(health.cores.count) cores")
                .font(.caption).foregroundStyle(.secondary)
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(Array(health.cores.enumerated()), id: \.offset) { _, load in
                    ZStack(alignment: .bottom) {
                        RoundedRectangle(cornerRadius: 2).fill(.quaternary)
                        RoundedRectangle(cornerRadius: 2).fill(.blue).frame(height: max(2, 40 * load))
                    }
                    .frame(height: 40)
                }
            }
        }
    }

    private var heatCard: some View {
        HealthCard(title: "Heat", symbol: "thermometer.medium", value: health.heat.title) {
            Text(health.heat.explanation).font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 4) {
                ForEach(Heat.allCases, id: \.self) { level in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 3)
                            .fill(level == health.heat ? Self.color(for: level) : Color.secondary.opacity(0.15))
                            .frame(height: 24)
                        Text(level.title).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private var networkCard: some View {
        HealthCard(title: "Network", symbol: "network", value: "\(ByteFormat.string(Int64(health.download)))/s") {
            Text("Down \(ByteFormat.string(Int64(health.download)))/s, up \(ByteFormat.string(Int64(health.upload)))/s")
                .font(.caption).foregroundStyle(.secondary).monospacedDigit()
        }
    }

    @ViewBuilder private var memoryCard: some View {
        if let memory = health.memory {
            HealthCard(title: "Memory", symbol: "memorychip", value: Self.percent(memory.usedFraction)) {
                Text("\(ByteFormat.memory(memory.used)) of \(ByteFormat.memory(memory.total)) used")
                    .font(.caption).foregroundStyle(.secondary).monospacedDigit()
                StackedBar(total: memory.total, parts: [(memory.app, .blue), (memory.wired, .orange),
                                                        (memory.compressed, .purple)])
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 2) {
                    GridRow { legend("Apps", memory.app, .blue); legend("Kept by macOS", memory.wired, .orange) }
                    GridRow { legend("Compressed", memory.compressed, .purple); legend("Swap", memory.swapUsed, .gray) }
                }
                Text("Pressure: \(health.pressure.title). \(health.pressure.explanation)")
                    .font(.caption).foregroundStyle(health.pressure == .normal ? Color.secondary : Color.orange)
            }
        }
    }

    @ViewBuilder private var storageCard: some View {
        if let storage = health.storage {
            HealthCard(title: "Storage", symbol: "internaldrive", value: ByteFormat.string(storage.available)) {
                Text("available of \(ByteFormat.string(storage.total))").font(.caption).foregroundStyle(.secondary)
                StackedBar(total: storage.total, parts: [(storage.total - storage.available, .blue)])
                Text("Includes space macOS frees by itself when it needs it, as Finder counts it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var sleepCard: some View {
        let apps = Dictionary(grouping: health.awake, by: Self.awakeName)
        return HealthCard(title: "Sleep", symbol: "moon.zzz",
                          value: apps.isEmpty ? "Can sleep" : "Kept awake") {
            if apps.isEmpty {
                Text("Nothing is keeping your Mac awake.").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(apps.keys.sorted().prefix(4), id: \.self) { name in
                let reasons = apps[name] ?? []
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.callout.weight(.medium))
                    Text(reasons.contains(where: \.keepsDisplayOn) ? "Keeping the display on" : "Keeping the Mac awake")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func batteryCard(_ battery: BatteryReading) -> some View {
        HealthCard(title: "Battery", symbol: battery.isCharging ? "battery.100.bolt" : "battery.75",
                   value: "\(battery.percent)%") {
            Text(Self.batteryState(battery)).font(.caption).foregroundStyle(.secondary)
            Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 2) {
                GridRow {
                    Text("Health").foregroundStyle(.secondary)
                    Text(battery.healthPercent.map { "\($0)%" } ?? "–").monospacedDigit()
                    Text("Cycles").foregroundStyle(.secondary)
                    Text(battery.cycleCount.map(String.init) ?? "–").monospacedDigit()
                }
                GridRow {
                    Text("Condition").foregroundStyle(.secondary)
                    Text(battery.condition).gridCellColumns(3)
                }
            }
            .font(.caption)
        }
    }

    private var busiestCard: some View {
        let list = health.busiest.sorted { busiestBy.value(of: $0.usage) > busiestBy.value(of: $1.usage) }
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Using the Most", systemImage: "list.bullet").font(.headline)
                Spacer()
                Picker("Using the most", selection: $busiestBy) {
                    ForEach(BusiestBy.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            ForEach(list.prefix(6)) { app in
                HStack(spacing: 8) {
                    if let icon = app.icon {
                        Image(nsImage: icon).resizable().frame(width: 18, height: 18)
                    } else {
                        Image(systemName: "gearshape").frame(width: 18, height: 18).foregroundStyle(.secondary)
                    }
                    Text(app.usage.name).lineLimit(1)
                    if app.usage.processCount > 1 {
                        Text("\(app.usage.processCount) processes").font(.caption).foregroundStyle(.secondary)
                            .help("The app plus its helper processes, added together")
                    }
                    Spacer()
                    ForEach(BusiestBy.allCases) { kind in
                        Text(kind.format(app.usage)).monospacedDigit()
                            .foregroundStyle(busiestBy == kind ? .primary : .secondary)
                            .frame(width: kind.columnWidth, alignment: .trailing)
                    }
                }
                .font(.callout)
            }
            Text("Each app includes its helper processes. Processor is a share of one core, as Activity Monitor counts it; energy is the power macOS measures for the app.")
                .font(.caption).foregroundStyle(.secondary)
        }
        .healthCardStyle()
    }

    private var historyCard: some View {
        let history = health.history(span)
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("History", systemImage: "chart.xyaxis.line").font(.headline)
                Spacer()
                Picker("Span", selection: $span) {
                    ForEach(HealthModel.Span.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented).labelsHidden().fixedSize()
            }
            if history.samples.count < 2 {
                Text("Mrigora is still collecting readings for this span.")
                    .font(.callout).foregroundStyle(.secondary).frame(maxWidth: .infinity, minHeight: 140)
            } else {
                Chart(history.samples, id: \.date) { sample in
                    LineMark(x: .value("Time", sample.date), y: .value("Use", sample.cpu * 100),
                             series: .value("Reading", "Processor"))
                        .foregroundStyle(by: .value("Reading", "Processor"))
                    LineMark(x: .value("Time", sample.date), y: .value("Use", sample.memory * 100),
                             series: .value("Reading", "Memory"))
                        .foregroundStyle(by: .value("Reading", "Memory"))
                }
                .chartYScale(domain: 0...100)
                .chartYAxis {
                    AxisMarks(values: [0, 50, 100]) { value in
                        AxisGridLine()
                        AxisValueLabel("\(value.as(Int.self) ?? 0)%")
                    }
                }
                .frame(height: 140)
                Text("Processor \(Self.percent(history.averageCPU)) on average, up to \(Self.percent(history.peakCPU)). Memory \(Self.percent(history.averageMemory)) in use on average.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .healthCardStyle()
    }

    // MARK: Helpers

    private func legend(_ title: String, _ bytes: Int64, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(title).foregroundStyle(.secondary)
            Text(ByteFormat.memory(bytes)).monospacedDigit()
        }
        .font(.caption)
    }

    static func percent(_ fraction: Double) -> String {
        "\(Int((fraction * 100).rounded()))%"
    }

    private static var uptime: String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        formatter.unitsStyle = .full
        return formatter.string(from: ProcessInfo.processInfo.systemUptime) ?? ""
    }

    /// The app behind a keep-awake hold: the app itself, the app a macOS
    /// service holds it for, or "macOS" for the system's own work.
    private static func awakeName(_ reason: SystemReader.AwakeReason) -> String {
        if let bundleID = reason.onBehalfOfBundleID,
           let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: "")
        }
        if let app = NSRunningApplication(processIdentifier: reason.pid), app.activationPolicy == .regular,
           let name = app.localizedName {
            return name
        }
        return "macOS (\(reason.processName))"
    }

    private static func batteryState(_ battery: BatteryReading) -> String {
        if battery.isCharging { return "Charging" }
        if battery.isPluggedIn { return "Plugged in, not charging" }
        guard let minutes = battery.minutesLeft else { return "On battery" }
        return "On battery, \(minutes / 60) hr \(minutes % 60) min left"
    }

    private static func color(for rating: HealthScore.Rating) -> Color {
        switch rating {
        case .excellent: .green
        case .good: .teal
        case .fair: .orange
        case .poor: .red
        }
    }

    private static func color(for heat: Heat) -> Color {
        switch heat {
        case .normal: .green
        case .warm: .yellow
        case .hot: .orange
        case .veryHot: .red
        }
    }
}

private struct HealthCard<Content: View>: View {
    let title: String
    let symbol: String
    let value: String
    @ViewBuilder let content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Label(title, systemImage: symbol).font(.headline)
                Spacer()
                Text(value).font(.title2.weight(.semibold)).monospacedDigit().contentTransition(.numericText())
            }
            content
        }
        .healthCardStyle()
    }
}

/// One bar split into coloured parts of a total.
private struct StackedBar: View {
    let total: Int64
    let parts: [(Int64, Color)]

    var body: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    part.1.frame(width: proxy.size.width * Double(part.0) / Double(max(total, 1)))
                }
                Spacer(minLength: 0)
            }
            .background(.quaternary)
            .clipShape(.capsule)
        }
        .frame(height: 8)
    }
}

extension View {
    func healthCardStyle() -> some View {
        padding(16)
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background(.background, in: .rect(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Color.primary.opacity(0.08)))
    }
}

/// Processor, memory and network beside Mrigora's icon in the menu bar, when turned on.
enum MenuBarReadings {
    static let key = "menuBarReadings"
}

struct MenuBarLabel: View {
    let health: HealthModel
    @AppStorage(MenuBarReadings.key) private var showsReadings = false
    @AppStorage(MenuBarReading.key) private var chosen = ""

    var body: some View {
        if showsReadings, health.hasSampled, let image = readingsImage {
            Image(nsImage: image)
        } else {
            Image(systemName: "sparkle.magnifyingglass")
        }
    }

    /// The menu bar shows only one image or line of text, so the stacked
    /// readings are drawn into an image. As a template image, macOS tints
    /// it for light and dark menu bars.
    @MainActor private var readingsImage: NSImage? {
        let renderer = ImageRenderer(content: MenuBarReadingsView(readings: values))
        renderer.scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let image = renderer.nsImage else { return nil }
        image.isTemplate = true
        return image
    }

    private var values: [(title: String, value: String)] {
        MenuBarReading.load(chosen).compactMap { reading in
            switch reading {
            case .processor: (reading.title, MenuBarReading.percent(health.cpu))
            case .memory: (reading.title, MenuBarReading.percent(health.memory?.usedFraction ?? 0))
            case .network: (reading.title, MenuBarReading.rate(health.download))
            case .battery: health.battery.map { (reading.title, "\($0.percent)%") }
            }
        }
    }
}

/// Small label over value, side by side, like a system status menu.
private struct MenuBarReadingsView: View {
    let readings: [(title: String, value: String)]

    var body: some View {
        HStack(spacing: 7) {
            Image(systemName: "sparkle.magnifyingglass").font(.system(size: 13))
            ForEach(readings, id: \.title) { reading in
                VStack(alignment: .leading, spacing: -1) {
                    Text(reading.title).font(.system(size: 7, weight: .medium))
                    Text(reading.value).font(.system(size: 10, weight: .semibold)).monospacedDigit()
                }
                .frame(minWidth: 26, alignment: .leading)
            }
        }
        .foregroundStyle(.black)
        .frame(height: 22)
    }
}
