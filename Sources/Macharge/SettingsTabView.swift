import SwiftUI
import AppKit
import MachargeCore

struct SettingsTabView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Settings")
                        .font(.system(size: 19, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                    Text("Appearance, auto-save, startup and menu bar behavior")
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(FlowTheme.textTertiary)
                }
                .padding(.bottom, 2)

                themeCard
                autoSaveCard
                startupCard
                trayCard

                HStack(spacing: 8) {
                    LucideIcon(name: "info", size: 13, color: FlowTheme.textTertiary)
                    Text("MacPowerFlow 0.1.0 · helper \(model.snapshot.helper.reachable ? "running" : (model.snapshot.helper.installed ? "offline" : "not installed"))")
                        .font(.system(size: 10.5, weight: .regular))
                        .foregroundStyle(FlowTheme.textTertiary)
                }
                .padding(.top, 2)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 18)
            .frame(maxWidth: 720, alignment: .leading)
        }
    }

    private var themeCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                LucideIcon(name: "palette", size: 15, color: FlowTheme.system)
                Text("Theme")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
            }
            HStack(spacing: 9) {
                ForEach(AppTheme.allCases) { theme in
                    Button {
                        model.theme = theme
                    } label: {
                        VStack(alignment: .leading, spacing: 5) {
                            HStack(spacing: 6) {
                                Text(theme.title)
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(FlowTheme.textPrimary)
                                Spacer(minLength: 0)
                                if model.theme == theme {
                                    Image(systemName: "checkmark.circle.fill")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(FlowTheme.charge)
                                }
                            }
                            Text(theme.detail)
                                .font(.system(size: 10, weight: .regular))
                                .foregroundStyle(FlowTheme.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(11)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .fill(Color.white.opacity(model.theme == theme ? 0.085 : 0.04))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 10, style: .continuous)
                                .strokeBorder(
                                    model.theme == theme ? FlowTheme.system.opacity(0.45) : Color.white.opacity(0.08),
                                    lineWidth: 1
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private var autoSaveCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                LucideIcon(name: "activity", size: 15, color: FlowTheme.system)
                Text("Auto-save")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Spacer(minLength: 0)
                PillBadge(text: "ON", color: FlowTheme.charge)
            }
            Text("Settings are saved automatically and restored on launch: selected tab (defaults to Battery), charge limit and on/off state, hybrid target, battery/adapter isolation, fan preset and custom RPM, theme, °C/°F unit, lid-awake and tray behavior.")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(FlowTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private var startupCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                LucideIcon(name: "rocket", size: 15, color: FlowTheme.system)
                Text("Startup")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Spacer(minLength: 0)
                Toggle("", isOn: Binding(
                    get: { model.launchAtLogin },
                    set: { model.setLaunchAtLogin($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(FlowTheme.charge)
            }
            Text("Run MacPowerFlow at login so charge limiting, lid-awake and fan control are available after restart.")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(FlowTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let error = model.loginItemError {
                Text(error)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(FlowTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private var trayCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                LucideIcon(name: "monitor-down", size: 15, color: FlowTheme.system)
                Text("Menu bar")
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Spacer(minLength: 0)
                Toggle("", isOn: $model.minimizeToTray)
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(FlowTheme.charge)
            }
            Text("Show a menu bar icon and keep MacPowerFlow running when the window is closed, so it can be reopened from the tray.")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(FlowTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            Button {
                NotificationCenter.default.post(name: .hideMainWindow, object: nil)
            } label: {
                HStack(spacing: 6) {
                    LucideIcon(name: "minimize-2", size: 13, color: FlowTheme.textPrimary)
                    Text("Minimize to Menu Bar")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.07))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
            .disabled(!model.minimizeToTray)
            .opacity(model.minimizeToTray ? 1 : 0.45)
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }
}
