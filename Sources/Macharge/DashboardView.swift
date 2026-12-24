import SwiftUI
import AppKit
import MachargeCore

enum AppTab: String, CaseIterable, Identifiable {
    case battery
    case thermal
    case diagnostics
    case settings

    var id: String { rawValue }

    var title: String {
        switch self {
        case .battery: return "Battery"
        case .thermal: return "Thermal"
        case .diagnostics: return "Diagnostics"
        case .settings: return "Settings"
        }
    }

    var icon: String {
        switch self {
        case .battery: return "battery-charging"
        case .thermal: return "thermometer"
        case .diagnostics: return "stethoscope"
        case .settings: return "settings"
        }
    }
}

struct DashboardView: View {
    @ObservedObject var model: AppModel
    @State private var tab: AppTab = {
        if let raw = UserDefaults.standard.string(forKey: SavedKeys.selectedTab),
           let saved = AppTab(rawValue: raw) {
            return saved
        }
        return .battery
    }()
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        ZStack {
            FrostedBackground()
            WindowConfigurator()
                .frame(width: 0, height: 0)
            HStack(spacing: 0) {
                sidebar
                Rectangle()
                    .fill(Color.white.opacity(0.06))
                    .frame(width: 1)
                Group {
                    switch tab {
                    case .battery:
                        BatteryTabContent(model: model)
                    case .thermal:
                        ThermalTabView(model: model)
                    case .diagnostics:
                        DiagnosticsTabView()
                    case .settings:
                        SettingsTabView(model: model)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .environment(\.appTheme, model.theme)
        .frame(minWidth: 1180, minHeight: 700)
        .preferredColorScheme(.dark)
        .task {
            model.startIfNeeded()
            if let index = CommandLine.arguments.firstIndex(of: "--tab"),
               index + 1 < CommandLine.arguments.count {
                let value = CommandLine.arguments[index + 1]
                if let selected = AppTab(rawValue: value) {
                    tab = selected
                } else if value == "fans" {
                    tab = .thermal
                }
            }
            if let index = CommandLine.arguments.firstIndex(of: "--theme"),
               index + 1 < CommandLine.arguments.count,
               let selected = AppTheme(rawValue: CommandLine.arguments[index + 1]) {
                model.theme = selected
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .showMainWindow)) { _ in
            openWindow(id: "main")
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 8) {
                LucideIcon(name: "battery-charging", size: 18, color: FlowTheme.system)
                Text("MacPowerFlow")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 9)
            .padding(.top, 46)
            .padding(.bottom, 12)

            ForEach(AppTab.allCases.filter { $0 != .settings }) { item in
                navButton(item)
            }
            Spacer(minLength: 0)
            navButton(.settings)
                .padding(.bottom, 8)
        }
        .padding(.horizontal, 7)
        .frame(width: 166)
        .background(Color.white.opacity(0.022))
    }

    private func navButton(_ item: AppTab) -> some View {
        let selected = tab == item
        return Button {
            tab = item
            UserDefaults.standard.set(item.rawValue, forKey: SavedKeys.selectedTab)
        } label: {
            HStack(spacing: 9) {
                LucideIcon(
                    name: item.icon,
                    size: 15,
                    color: selected ? FlowTheme.textPrimary : FlowTheme.textSecondary
                )
                Text(item.title)
                    .font(.system(size: 12.5, weight: selected ? .semibold : .regular))
                    .foregroundStyle(selected ? FlowTheme.textPrimary : FlowTheme.textSecondary)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(selected ? 0.09 : 0))
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Battery tab

struct BatteryTabContent: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                header
                if let error = model.snapshot.lastError {
                    ErrorBanner(message: error) {
                        model.dismissError()
                    }
                }
                HStack(alignment: .top, spacing: 10) {
                    leftColumn
                        .frame(maxWidth: .infinity, alignment: .top)
                    rightColumn
                        .frame(width: 326, alignment: .top)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Battery")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Text(model.device.summary)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(FlowTheme.textTertiary)
                    .lineLimit(1)
            }
            Spacer(minLength: 8)
            StatusPill(status: model.snapshot.status)
            Button {
                model.restoreAutomatic()
            } label: {
                Text("Restore Apple")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white.opacity(0.06))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .help("Release adapter isolation and disable Manual Charge Limit (Apple automatic)")
        }
        .padding(.bottom, 2)
    }

    private var leftColumn: some View {
        let snapshot = model.snapshot
        let sample = snapshot.sample
        return VStack(spacing: 10) {
            flowCard(snapshot: snapshot)
            HStack(alignment: .top, spacing: 10) {
                BatteryPanel(sample: sample)
                AdapterPanel(sample: sample)
            }
            .fixedSize(horizontal: false, vertical: true)
            PowerChartView(history: model.history)
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .flowCard()
            DiagnosticsPanel(sample: sample)
        }
    }

    private var rightColumn: some View {
        VStack(spacing: 10) {
            ChargeLimitPanel(model: model)
            HybridPanel(model: model)
            BatteryIsolationPanel(model: model)
            AdapterIsolationPanel(model: model)
            LidAwakePanel(model: model)
            BatteryTargetPanel(sample: model.snapshot.sample)
            SafetyPanel(model: model)
        }
    }

    private func flowCard(snapshot: PowerSnapshot) -> some View {
        let sample = snapshot.sample
        let battery = sample.batteryPower ?? 0
        let batteryAccent: Color = battery > 0.25 ? FlowTheme.charge : (battery < -0.25 ? FlowTheme.discharge : FlowTheme.textSecondary)
        let kind = snapshot.status.kind
        return VStack(spacing: 10) {
            HStack {
                SectionLabel(title: "Live power", detail: "SMC · ~1 Hz")
                Spacer()
                PillBadge(text: diagramBadge(snapshot), color: FlowTheme.color(for: kind))
            }

            PowerFlowView(
                sample: sample,
                isolationActive: snapshot.isolationActive,
                batteryIsolationActive: snapshot.batteryIsolationActive
            )
            .frame(height: 126)

            HStack(spacing: 8) {
                MetricTile(
                    title: "Adapter input",
                    value: formatWatts(sample.adapterPower),
                    caption: "SMC PDTR · at USB-C",
                    symbol: "powerplug",
                    accent: FlowTheme.adapter
                )
                MetricTile(
                    title: "System",
                    value: formatWatts(sample.systemPower),
                    caption: "adapter − battery",
                    symbol: "cpu",
                    accent: FlowTheme.system
                )
                MetricTile(
                    title: "Battery",
                    value: formatWatts(sample.batteryPower, signed: true),
                    caption: "+ charging · − discharging",
                    symbol: "battery.50percent",
                    accent: batteryAccent,
                    valueColor: batteryAccent
                )
            }

            HStack(alignment: .top, spacing: 7) {
                Image(systemName: FlowTheme.symbol(for: kind))
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.color(for: kind))
                    .padding(.top, 1)
                Text(snapshot.status.detail)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(FlowTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.white.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard(radius: 14, highlighted: true)
    }

    private func diagramBadge(_ snapshot: PowerSnapshot) -> String {
        if snapshot.isolationActive { return "ADAPTER ISOLATED" }
        if snapshot.batteryIsolationActive { return "BATTERY ISOLATED" }
        if snapshot.hybrid.enabled {
            switch snapshot.hybrid.phase {
            case .charging: return "HYBRID PULSE"
            case .settling: return "HYBRID SETTLING"
            default: return "HYBRID HOLD"
            }
        }
        switch snapshot.sample.state {
        case .onBattery: return "ON BATTERY"
        case .charging: return "CHARGING"
        case .firmwareDrain: return "FIRMWARE DRAIN"
        case .adapterIsolated: return "CHIE CUT"
        case .acIdle:
            if snapshot.mcl.enabled && snapshot.sample.soc >= snapshot.mcl.limit {
                return "HOLDING \(snapshot.mcl.limit)%"
            }
            return "AC IDLE"
        case .unknown: return "WAITING"
        }
    }
}
