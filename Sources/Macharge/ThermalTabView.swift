import SwiftUI
import AppKit
import MachargeCore

struct ThermalTabView: View {
    @ObservedObject var model: AppModel
    @AppStorage("thermalUnitFahrenheit") private var useFahrenheit = false
    @State private var customRPM: Double = 0
    @State private var didInitSlider = false

    var body: some View {
        let snapshot = model.snapshot
        let fans = snapshot.sample.fans
        let thermals = snapshot.sample.thermals
        let control = snapshot.fanControl
        let helper = snapshot.helper
        let helperReady = helper.reachable && helper.fanCapable
        let profile = MacModelCatalog.profile(
            modelIdentifier: model.device.model,
            chipName: model.device.chip,
            fanCount: fans.count
        )

        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                header(fans: fans, control: control, thermals: thermals)
                HStack(alignment: .top, spacing: 10) {
                    VStack(spacing: 10) {
                        MotherboardThermalView(
                            fans: fans,
                            thermals: thermals,
                            useFahrenheit: useFahrenheit,
                            profile: profile
                        )
                        ThermalSensorsCard(thermals: thermals, fans: fans, useFahrenheit: useFahrenheit)
                    }
                    .frame(maxWidth: .infinity, alignment: .top)

                    VStack(spacing: 10) {
                        if fans.isEmpty {
                            noFansCard
                        } else {
                            controlsCard(
                                fans: fans,
                                control: control,
                                helper: helper,
                                helperReady: helperReady
                            )
                            FanReadingsCard(fans: fans)
                        }
                    }
                    .frame(width: 318, alignment: .top)
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .onAppear {
            initializeSlider(fans: fans, control: control)
        }
        .onChange(of: fans) { _, newFans in
            if !didInitSlider {
                initializeSlider(fans: newFans, control: control)
            }
        }
        .onChange(of: customRPM) { _, newValue in
            if didInitSlider {
                model.fanCustomRPM = newValue
            }
        }
    }

    private func initializeSlider(fans: [FanInfo], control: FanControlState) {
        guard !didInitSlider, let first = fans.first else { return }
        let saved = model.fanCustomRPM
        let initial = saved > 0
            ? saved
            : (control.targetRPM ?? max(first.minRPM, min(first.maxRPM, first.currentRPM)))
        customRPM = max(first.minRPM, min(first.maxRPM, initial))
        didInitSlider = true
    }

    private func header(fans: [FanInfo], control: FanControlState, thermals: ThermalSnapshot) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Thermal")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Text("Live component temperatures, logic-board layout and fan control")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(FlowTheme.textTertiary)
            }
            Spacer(minLength: 8)
            HStack(spacing: 2) {
                unitButton("°C", selected: !useFahrenheit) { useFahrenheit = false }
                unitButton("°F", selected: useFahrenheit) { useFahrenheit = true }
            }
            .padding(2)
            .background(Capsule().fill(Color.white.opacity(0.06)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 1))
            if let first = fans.first {
                PillBadge(
                    text: control.active ? "MANUAL · \(control.preset.title.uppercased())" : "FAN AUTO",
                    color: control.active ? FlowTheme.adapter : FlowTheme.charge
                )
                Text("\(Int(first.currentRPM)) RPM")
                    .font(.system(size: 13, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(FlowTheme.textPrimary)
                    .padding(.horizontal, 9)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.white.opacity(0.06)))
            }
        }
        .padding(.bottom, 2)
    }

    private func unitButton(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 10.5, weight: .semibold))
                .foregroundStyle(selected ? Color.black.opacity(0.82) : FlowTheme.textSecondary)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule().fill(selected ? FlowTheme.system.opacity(0.85) : Color.clear)
                )
        }
        .buttonStyle(.plain)
    }

    private var noFansCard: some View {
        VStack(spacing: 8) {
            LucideIcon(name: "fan", size: 30, color: FlowTheme.textTertiary)
            Text("No fans detected on this Mac")
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(FlowTheme.textPrimary)
            Text("SMC key FNum reported 0. Fan controls are hidden for this machine.")
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(FlowTheme.textSecondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .flowCard()
    }

    private func controlsCard(fans: [FanInfo], control: FanControlState, helper: HelperState, helperReady: Bool) -> some View {
        let primary = fans.first
        let minimum = primary?.minRPM ?? 0
        let maximum = primary?.maxRPM ?? 0
        return VStack(alignment: .leading, spacing: 10) {
            SectionLabel(title: "Fan control", detail: "SMC lease")
            if let error = control.error {
                Text(error)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(FlowTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !runningOtherFanApps.isEmpty {
                Text("Macs Fan Control is running. While a manual preset is active, MacPowerFlow keeps reasserting its SMC fan target to override it.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(FlowTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    quitOtherFanTools()
                } label: {
                    Text("Quit Macs Fan Control & Take Over")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                        .frame(maxWidth: .infinity)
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
            } else if otherFanHelperInstalled {
                Text("Macs Fan Control's helper is installed. While a manual preset is active, MacPowerFlow automatically reasserts its SMC fan target if it changes.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(FlowTheme.warning)
                    .fixedSize(horizontal: false, vertical: true)
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)], spacing: 6) {
                presetButton(.auto, control: control, enabled: true)
                presetButton(.silent, control: control, enabled: helperReady, rpm: minimum)
                presetButton(.balanced, control: control, enabled: helperReady, rpm: minimum + (maximum - minimum) * 0.5)
                presetButton(.full, control: control, enabled: helperReady, rpm: maximum)
            }

            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Text("Custom speed")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                    Spacer()
                    Text("\(Int(customRPM)) RPM")
                        .font(.system(size: 11.5, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(FlowTheme.textPrimary)
                }
                Slider(value: $customRPM, in: minimum...max(maximum, minimum + 1), step: 50)
                    .tint(FlowTheme.system)
                    .disabled(!helperReady)
                HStack {
                    Text("min \(Int(minimum))")
                    Spacer()
                    Text("max \(Int(maximum)) RPM")
                }
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                Button {
                    model.setFanCustomRPM(customRPM)
                } label: {
                    Text("Apply custom speed")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(Color.black.opacity(0.82))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 7)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(FlowTheme.system.opacity(helperReady ? 0.88 : 0.35))
                        )
                }
                .buttonStyle(.plain)
                .disabled(!helperReady)
            }

            if !helperReady {
                VStack(alignment: .leading, spacing: 6) {
                    Text(helper.reachable
                         ? "Root helper needs an update for fan control."
                         : (helper.installed ? "Root helper is installed but not answering." : "Fan control needs the root helper."))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FlowTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                    Button {
                        model.installHelper()
                    } label: {
                        Text(helper.reachable || helper.installed ? "Update Helper…" : "Install Helper…")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(Color.black.opacity(0.82))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 7)
                            .background(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .fill(FlowTheme.system.opacity(0.88))
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(model.helperBusy)
                }
            }

            Text("Presets and custom speed write the SMC fan rate with readback and hold a 12 s renewable lease. While manual speed is active, the helper reasserts the target if another fan utility changes it. Quit or lost helper restores automatic mode.")
                .font(.system(size: 9.5, weight: .regular))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private var runningOtherFanApps: [NSRunningApplication] {
        NSWorkspace.shared.runningApplications.filter { app in
            let name = (app.localizedName ?? "").lowercased()
            let bundle = (app.bundleIdentifier ?? "").lowercased()
            return name.contains("macs fan control") || name.contains("fan control") || bundle.contains("macsfancontrol")
        }
    }

    private var otherFanHelperInstalled: Bool {
        FileManager.default.fileExists(atPath: "/Library/PrivilegedHelperTools/com.crystalidea.macsfancontrol.smcwrite")
    }

    private func quitOtherFanTools() {
        let apps = runningOtherFanApps
        for app in apps {
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
            model.reassertFanControl()
        }
    }

    private func presetButton(_ preset: FanPreset, control: FanControlState, enabled: Bool, rpm: Double? = nil) -> some View {
        let selected = control.active ? control.preset == preset : preset == .auto
        return Button {
            model.setFanPreset(preset)
        } label: {
            VStack(spacing: 2) {
                Text(preset.title)
                    .font(.system(size: 11, weight: .semibold))
                if let rpm {
                    Text("\(Int(rpm)) RPM")
                        .font(.system(size: 8.5, weight: .medium))
                        .opacity(0.7)
                }
            }
            .foregroundStyle(selected ? Color.black.opacity(0.82) : FlowTheme.textPrimary)
            .frame(maxWidth: .infinity)
            .padding(.vertical, 6)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(selected ? FlowTheme.system.opacity(0.85) : Color.white.opacity(0.055))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(selected ? Color.clear : Color.white.opacity(0.08), lineWidth: 1)
            )
            .opacity(enabled ? 1 : 0.45)
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
    }
}

// MARK: - Logic board visualization with live temperatures


// MARK: - Sensor list and fan readings

private struct ThermalSensorsCard: View {
    let thermals: ThermalSnapshot
    let fans: [FanInfo]
    let useFahrenheit: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(title: "Temperatures", detail: "live SMC + HID sensors")
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7), GridItem(.flexible(), spacing: 7)], spacing: 7) {
                sensorTile("CPU avg", thermals.cpuAverageC)
                sensorTile("CPU max", thermals.cpuMaxC)
                sensorTile("GPU avg", thermals.gpuAverageC)
                sensorTile("GPU max", thermals.gpuMaxC)
                sensorTile("SSD / NAND", thermals.ssdC)
                sensorTile("Battery", thermals.batteryC)
                sensorTile("Wi-Fi", thermals.wifiC)
                sensorTile("PMU", thermals.pmuC)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func sensorTile(_ title: String, _ celsius: Double?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(ThermalText.format(celsius, decimals: 1, fahrenheit: useFahrenheit))
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThermalText.color(celsius))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
    }
}

private struct FanReadingsCard: View {
    let fans: [FanInfo]

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            SectionLabel(title: "Fan readings", detail: fans.count == 1 ? "1 fan" : "\(fans.count) fans")
            ForEach(fans) { fan in
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text("Fan \(fan.id + 1)")
                                .font(.system(size: 11, weight: .semibold))
                                .foregroundStyle(FlowTheme.textPrimary)
                            Text(fan.mode == 1 ? "Manual target" : "Automatic")
                                .font(.system(size: 9.5, weight: .regular))
                                .foregroundStyle(FlowTheme.textTertiary)
                        }
                        Spacer()
                        Text("\(Int(fan.currentRPM)) RPM")
                            .font(.system(size: 19, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(fan.isRunning ? FlowTheme.system : FlowTheme.textSecondary)
                    }
                    GeometryReader { geometry in
                        let fraction = max(0, min(1, fan.currentRPM / max(1, fan.maxRPM)))
                        ZStack(alignment: .leading) {
                            Capsule().fill(Color.white.opacity(0.08))
                            Capsule()
                                .fill(FlowTheme.system.opacity(fan.isRunning ? 0.85 : 0.25))
                                .frame(width: max(3, geometry.size.width * fraction))
                        }
                    }
                    .frame(height: 4)
                    HStack(spacing: 0) {
                        stat("Target", "\(Int(fan.targetRPM)) RPM")
                        stat("Minimum", "\(Int(fan.minRPM)) RPM")
                        stat("Maximum", "\(Int(fan.maxRPM)) RPM")
                        stat("Mode", fan.mode == 1 ? "Manual" : "Auto")
                    }
                    if fan.currentRPM <= 30 {
                        Text("Fan is off (0 RPM) — visualization is stationary.")
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(FlowTheme.textTertiary)
                    }
                }
                .padding(9)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.white.opacity(0.03))
                )
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func stat(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(title)
                .font(.system(size: 8.5, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
            Text(value)
                .font(.system(size: 10, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(FlowTheme.textPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
