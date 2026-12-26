import SwiftUI
import MachargeCore

// MARK: - Metric tile

struct MetricTile: View {
    let title: String
    let value: String
    let caption: String
    let symbol: String
    let accent: Color
    var valueColor: Color? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(accent)
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FlowTheme.textSecondary)
                Spacer(minLength: 0)
            }
            Text(value)
                .font(.system(size: 25, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor ?? FlowTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.72)
            Text(caption)
                .font(.system(size: 10, weight: .regular))
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .fill(Color.white.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 11, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 1)
        )
    }
}

// MARK: - Status pill

struct StatusPill: View {
    let status: DisplayStatus

    var body: some View {
        let color = FlowTheme.color(for: status.kind)
        HStack(spacing: 7) {
            Image(systemName: FlowTheme.symbol(for: status.kind))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(color)
            Text(status.headline)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FlowTheme.textPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background(Capsule(style: .continuous).fill(color.opacity(0.13)))
        .overlay(Capsule(style: .continuous).strokeBorder(color.opacity(0.38), lineWidth: 1))
    }
}

// MARK: - Battery panel

struct BatteryPanel: View {
    let sample: PowerSample

    private var batteryPower: Double { sample.batteryPower ?? 0 }
    private var accent: Color {
        if batteryPower > 0.25 { return FlowTheme.charge }
        if batteryPower < -0.25 { return FlowTheme.discharge }
        return FlowTheme.textSecondary
    }

    private var stateText: String {
        if sample.state == .onBattery { return "ON BATTERY" }
        if batteryPower > 0.25 { return "CHARGING" }
        if batteryPower < -0.25 { return "DISCHARGING" }
        if sample.fullyCharged || sample.soc >= 100 { return "FULL" }
        if sample.isHoldingAtChargeLimit { return "HOLDING" }
        return "IDLE"
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Battery")
                Spacer()
                PillBadge(text: stateText, color: accent)
            }
            HStack(alignment: .center, spacing: 16) {
                SoCRing(percent: sample.soc, accent: accent)
                    .frame(width: 88, height: 88)
                VStack(alignment: .leading, spacing: 8) {
                    detailRow("Net power", formatWatts(sample.batteryPower, signed: true), valueColor: accent)
                    detailRow("Voltage", sample.batteryVoltage.map { String(format: "%.3f V", $0) } ?? "—")
                    detailRow("Current", sample.batteryCurrent.map { formatSigned($0, digits: 3, unit: "A") } ?? "—")
                }
                .frame(maxWidth: .infinity)
            }
            Divider().overlay(Color.white.opacity(0.07))
            HStack(spacing: 0) {
                smallStat("Temperature", sample.batteryTemperature.map { String(format: "%.1f °C", $0) } ?? "—")
                smallStat("Health", sample.batteryHealthPercent.map { "\(Int($0))%" } ?? "—")
                smallStat("Cycles", "\(sample.cycleCount)")
                smallStat("Design", sample.designCapacity > 0 ? "\(sample.designCapacity) mAh" : "—")
            }
            Text("SMC B0AV / B0AC / B0AP / TB0T. Positive current = charging.")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func detailRow(_ label: String, _ value: String, valueColor: Color = FlowTheme.textPrimary) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FlowTheme.textSecondary)
            Spacer(minLength: 6)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(valueColor)
        }
    }

    private func smallStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                
                .foregroundStyle(FlowTheme.textTertiary)
            Text(value)
                .font(.system(size: 12, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(FlowTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct SoCRing: View {
    let percent: Int
    let accent: Color

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.white.opacity(0.09), lineWidth: 6)
            Circle()
                .trim(from: 0, to: CGFloat(min(100, max(0, percent))) / 100.0)
                .stroke(accent.opacity(0.9), style: StrokeStyle(lineWidth: 6, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(percent)")
                    .font(.system(size: 24, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(FlowTheme.textPrimary)
                Text("%")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(FlowTheme.textSecondary)
            }
        }
    }
}

// MARK: - Adapter panel

struct AdapterPanel: View {
    let sample: PowerSample

    var body: some View {
        let info = sample.adapterInfo
        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Adapter")
                Spacer()
                PillBadge(
                    text: sample.adapterAttachedSMC ? (info.watts.map { "\($0) W PD" } ?? "ATTACHED") : "UNPLUGGED",
                    color: sample.adapterAttachedSMC ? FlowTheme.adapter : FlowTheme.textTertiary
                )
            }
            HStack(spacing: 14) {
                adapterStat("Live input", formatWatts(sample.adapterPower), FlowTheme.adapter)
                adapterStat("Voltage", sample.adapterVoltage.map { String(format: "%.2f V", $0) } ?? "—")
                adapterStat("Current", sample.adapterCurrent.map { String(format: "%.3f A", $0) } ?? "—")
            }
            Divider().overlay(Color.white.opacity(0.07))
            HStack(spacing: 7) {
                Image(systemName: "cable.connector")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.adapter)
                Text(info.contractSummary + (info.voltage != nil && info.current != nil ? String(format: " · %.1f V × %.2f A", info.voltage!, info.current!) : ""))
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
            }
            if !info.profiles.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 86), spacing: 6)], alignment: .leading, spacing: 6) {
                    ForEach(info.profiles) { profile in
                        let active = isNegotiated(profile, info: info)
                        HStack(spacing: 4) {
                            Text(String(format: "%.0f V · %.2f A", profile.maxVoltage, profile.maxCurrent))
                                .font(.system(size: 9.5, weight: .semibold))
                                .monospacedDigit()
                            Text(String(format: "%.0f W", profile.maxPower))
                                .font(.system(size: 9, weight: .bold))
                                .foregroundStyle(active ? Color.black.opacity(0.8) : FlowTheme.textTertiary)
                        }
                        .foregroundStyle(active ? Color.black.opacity(0.85) : FlowTheme.textSecondary)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(
                            Capsule().fill(active ? FlowTheme.adapter.opacity(0.9) : Color.white.opacity(0.045))
                        )
                        .overlay(Capsule().strokeBorder(active ? Color.clear : Color.white.opacity(0.08), lineWidth: 1))
                    }
                }
            }
            Text("Contract from IOPSCopyExternalPowerAdapterDetails. Live watts from SMC PDTR (VD0R × ID0R); the advertised wattage is not continuous input.")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func adapterStat(_ label: String, _ value: String, _ color: Color = FlowTheme.textPrimary) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label)
                .font(.system(size: 8.5, weight: .bold))
                
                .foregroundStyle(FlowTheme.textTertiary)
            Text(value)
                .font(.system(size: 17, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func isNegotiated(_ profile: AdapterProfile, info: AdapterInfo) -> Bool {
        guard let voltage = info.voltage, let current = info.current else { return false }
        return abs(profile.maxVoltage - voltage) < 0.08 && abs(profile.maxCurrent - current) < 0.03
    }
}

// MARK: - Native charge limit control

struct ChargeLimitPanel: View {
    @ObservedObject var model: AppModel
    private let choices = [80, 85, 90, 95]

    var body: some View {
        let snapshot = model.snapshot
        let mcl = snapshot.mcl
        let locked = snapshot.isolationActive || snapshot.hybrid.enabled || snapshot.batteryIsolationActive || snapshot.batteryIsolationArmed
        let calibrationOverride = mcl.enabled
            && snapshot.sample.adapterAttachedSMC
            && snapshot.sample.soc >= mcl.limit
            && (snapshot.sample.batteryPower ?? 0) > 0.8

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Native charge limit", detail: "PowerUI · private")
                Spacer()
                PillBadge(
                    text: mcl.supported ? (mcl.enabled ? "ON · \(mcl.limit)%" : "AUTOMATIC") : "UNAVAILABLE",
                    color: mcl.supported ? (mcl.enabled ? FlowTheme.charge : FlowTheme.textSecondary) : FlowTheme.danger,
                    filled: mcl.supported && mcl.enabled
                )
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Manual Charge Limit")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                    Text(mcl.enabled
                         ? "macOS holds the battery at \(mcl.limit)% and powers the Mac from the adapter."
                         : "Apple automatic charging is active.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { mcl.enabled },
                    set: { model.setMCLEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(FlowTheme.charge)
                .disabled(!mcl.supported || locked)
            }

            HStack(spacing: 7) {
                ForEach(choices, id: \.self) { limit in
                    let selected = mcl.enabled && mcl.limit == limit
                    Button {
                        model.setChargeLimit(limit)
                    } label: {
                        Text("\(limit)%")
                            .font(.system(size: 11.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(selected ? Color.black.opacity(0.85) : FlowTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? FlowTheme.charge.opacity(0.92) : Color.white.opacity(0.055))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(selected ? Color.clear : Color.white.opacity(0.10), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!mcl.supported || locked)
                }
            }

            VStack(alignment: .leading, spacing: 5) {
                bullet("At the limit, battery current falls to ~0 W and the adapter powers the Mac (AC pass-through).")
                bullet("A limit below the current charge makes macOS drain the battery to it; adapter input falls to ~0.2 W, so discharge power follows system load.")
                if snapshot.isolationActive {
                    bullet("Disabled while adapter isolation is active.")
                } else if snapshot.hybrid.enabled {
                    bullet("Disabled while hybrid charge mode is active; stop hybrid first to change the ceiling.")
                } else if snapshot.batteryIsolationActive || snapshot.batteryIsolationArmed {
                    bullet("Disabled while battery isolation is active or armed; stop battery isolation first to change the ceiling.")
                }
                if calibrationOverride {
                    Text("macOS calibration override: macOS is charging to 100% and temporarily ignoring the limit.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let error = mcl.error {
                    Text(error)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FlowTheme.danger)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(FlowTheme.textTertiary.opacity(0.7)).frame(width: 3.5, height: 3.5).padding(.top, 5)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Averaged hybrid charge mode (1–5 W to battery)

struct HybridPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let snapshot = model.snapshot
        let hybrid = snapshot.hybrid
        let sample = snapshot.sample
        let active = hybrid.enabled
        let available = snapshot.mcl.supported
            && sample.adapterAttachedSMC
            && (80...98).contains(sample.soc)
        let otherModeActive = snapshot.isolationActive || snapshot.batteryIsolationActive || snapshot.batteryIsolationArmed
        let badgeText: String = {
            if active {
                switch hybrid.phase {
                case .charging: return "CHARGE PULSE"
                case .settling: return "SETTLING"
                default: return "RESTING HOLD"
                }
            }
            if otherModeActive { return "ISOLATION ON" }
            return "CAPPED 1–5 W"
        }()
        let badgeColor: Color = active
            ? (hybrid.phase == .charging ? FlowTheme.charge : FlowTheme.system)
            : (otherModeActive ? FlowTheme.system : FlowTheme.textSecondary)

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Hybrid charge mode")
                Spacer()
                PillBadge(text: badgeText, color: badgeColor, filled: active && hybrid.phase == .charging)
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Send 1–5 W to the battery")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                    Text(active
                         ? "Target \(String(format: "%.0f", hybrid.targetWatts)) W average. Short capped pulses, then native hold."
                         : "Average battery charge target; the adapter supplies the rest of system load.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { active },
                    set: { model.setHybridEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(FlowTheme.charge)
                .disabled(!active && !available)
            }

            HStack(spacing: 6) {
                ForEach(1...5, id: \.self) { watts in
                    let selected = abs(hybrid.targetWatts - Double(watts)) < 0.01
                    Button {
                        model.setHybridTarget(Double(watts))
                    } label: {
                        Text("\(watts) W")
                            .font(.system(size: 11.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(selected ? Color.black.opacity(0.86) : FlowTheme.textPrimary)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .fill(selected ? FlowTheme.system.opacity(0.92) : Color.white.opacity(0.055))
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                    .strokeBorder(selected ? Color.clear : Color.white.opacity(0.10), lineWidth: 1)
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!active && !available)
                }
            }

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                hybridStat("Target", String(format: "%.0f W", hybrid.targetWatts), FlowTheme.system)
                hybridStat(
                    "\(hybrid.windowSeconds)s average",
                    active ? (hybrid.measuredAverageWatts.map { String(format: "%.2f W", $0) } ?? "collecting…") : "—",
                    FlowTheme.charge
                )
                hybridStat(
                    "\(hybrid.windowSeconds)s peak",
                    active ? (hybrid.measuredPeakWatts.map { String(format: "%.2f W", $0) } ?? "collecting…") : "—",
                    FlowTheme.system
                )
                hybridStat(
                    "Instant battery",
                    active ? formatWatts(sample.batteryPower, signed: true) : "—",
                    (sample.batteryPower ?? 0) > 0.25 ? FlowTheme.charge : FlowTheme.textSecondary
                )
            }

            VStack(alignment: .leading, spacing: 5) {
                bullet("Capped pulses: each pulse is one 1 s native-limit step (~13 W peak on this Mac), not the full ~20–25 W charge. Energy feedback spaces pulses to average 1–5 W.")
                bullet("Most of the time battery power is 0 W; the adapter carries system load plus the average charge target. Adapter output is dynamic, not a fixed 40 W split.")
                bullet("Uses PowerUI only (no root), needs SoC 80–98%. Stopping leaves a native hold at the current SoC; shallow micro-cycles are expected.")
                if snapshot.isolationActive {
                    bullet("Turning hybrid on automatically turns off adapter isolation.")
                } else if snapshot.batteryIsolationActive || snapshot.batteryIsolationArmed {
                    bullet("Turning hybrid on automatically turns off battery isolation.")
                }
                if sample.soc < 80 {
                    Text("Charge to at least 80% first (PowerUI's charge-limit floor is 80%).")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                } else if sample.soc >= 99 {
                    Text("At 99–100% SoC there is no room above the hold ceiling; use native hold.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                } else if !sample.adapterAttachedSMC {
                    Text("Connect the adapter to start hybrid charge mode.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard(highlighted: active)
    }

    private func hybridStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.system(size: 13 , weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(FlowTheme.textTertiary.opacity(0.7)).frame(width: 3.5, height: 3.5).padding(.top, 5)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Lid-closed low-power awake

struct LidAwakePanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let state = model.snapshot.lidAwake
        let helper = model.snapshot.helper
        let active = state.active
        let badgeText: String = {
            if state.enabled && !state.helperCapable {
                return helper.reachable ? "HELPER UPDATE" : "HELPER NEEDED"
            }
            if active { return state.lidClosed ? "AWAKE · LID CLOSED" : "ARMED" }
            if state.enabled { return "ARMED · WAITING" }
            return "OFF"
        }()
        let badgeColor: Color = active
            ? FlowTheme.charge
            : ((state.error != nil && state.enabled) ? FlowTheme.warning : FlowTheme.textSecondary)

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Lid-closed awake")
                Spacer()
                PillBadge(text: badgeText, color: badgeColor, filled: active)
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Stay awake with lid closed, low power")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                    Text(state.enabled
                         ? "Holds the kernel SleepDisabled switch while on AC. Display stays off; no display-sleep or user-active assertions."
                         : "Off. Plain caffeinate assertions do not override lid-close sleep on a MacBook.")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { model.lidAwakeEnabled },
                    set: { model.setLidAwakeEnabled($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(FlowTheme.charge)
            }

            HStack(spacing: 8) {
                awakeStat("Lid", state.lidClosed ? "Closed" : "Open", state.lidClosed ? FlowTheme.charge : FlowTheme.textSecondary)
                awakeStat("SleepDisabled", state.sleepDisabled ? "1" : "0", state.sleepDisabled ? FlowTheme.charge : FlowTheme.textSecondary)
                awakeStat("Lease", active ? "Held" : (state.enabled ? "—" : "Off"), active ? FlowTheme.charge : FlowTheme.textSecondary)
            }

            VStack(alignment: .leading, spacing: 5) {
                bullet("Uses pmset disablesleep (SleepDisabled=1) through the root helper, renewed every 2 s with a 12 s lease. Released on unplug, toggle off, quit or lease expiry.")
                bullet("Only prevents sleep while on AC. A SleepDisabled flag that was already on before this app set it is left untouched.")
                if let error = state.error, state.enabled {
                    Text(error)
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FlowTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if state.enabled && helper.reachable && !helper.sleepCapable {
                    awakeButton("Update Helper…")
                } else if state.enabled && !helper.reachable {
                    awakeButton(helper.installed ? "Reload Helper…" : "Install Helper…")
                }
                if model.helperBusy {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for administrator approval…")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(FlowTheme.textSecondary)
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard(highlighted: active)
    }

    private func awakeStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
    }

    private func awakeButton(_ title: String) -> some View {
        Button {
            model.installHelper()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                Text(title)
            }
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(Color.black.opacity(0.85))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(FlowTheme.system.opacity(0.90))
            )
        }
        .buttonStyle(.plain)
        .disabled(model.helperBusy)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(FlowTheme.textTertiary.opacity(0.7)).frame(width: 3.5, height: 3.5).padding(.top, 5)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Battery isolation control (run on adapter)

struct BatteryIsolationPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let snapshot = model.snapshot
        let sample = snapshot.sample
        let active = snapshot.batteryIsolationActive
        let armed = snapshot.batteryIsolationArmed || active
        let waiting = armed && !active
        let calibrationOverride = active && (sample.batteryPower ?? 0) > 0.8
        let available = snapshot.mcl.supported
            && sample.adapterAttachedSMC
            && (80...100).contains(sample.soc)
        let otherModeActive = snapshot.isolationActive || snapshot.hybrid.enabled
        let badgeText: String = {
            if active && calibrationOverride { return "CALIBRATION OVERRIDE" }
            if active { return "ACTIVE · ON ADAPTER" }
            if waiting { return "WAITING FOR ADAPTER" }
            if snapshot.isolationActive { return "ADAPTER ON" }
            if snapshot.hybrid.enabled { return "HYBRID ON" }
            if available { return "READY" }
            if !snapshot.mcl.supported { return "UNAVAILABLE" }
            return "UNAVAILABLE"
        }()
        let badgeColor: Color = active
            ? (calibrationOverride ? FlowTheme.warning : FlowTheme.charge)
            : (waiting ? FlowTheme.warning : (otherModeActive ? FlowTheme.system : (available ? FlowTheme.system : FlowTheme.textSecondary)))

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Battery isolation")
                Spacer()
                PillBadge(text: badgeText, color: badgeColor, filled: active)
            }

            HStack(alignment: .center, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Isolate battery (run on adapter)")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                    Text(active
                         ? (calibrationOverride
                            ? "macOS is calibrating the battery and charging to 100%; the native hold resumes after calibration."
                            : "Native hold at \(snapshot.mcl.limit)%; battery current sits near 0 W and the adapter powers the Mac.")
                         : (waiting
                            ? "Armed. Reconnect the adapter and isolation resumes automatically at 80%+ SoC."
                            : (snapshot.isolationActive
                               ? "Enabling battery isolation turns off adapter isolation automatically."
                               : (snapshot.hybrid.enabled
                                  ? "Enabling battery isolation stops hybrid charge mode automatically."
                                  : "Holds the native charge limit at the current SoC so apps draw from the adapter, not the battery."))))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 4)
                Toggle("", isOn: Binding(
                    get: { armed },
                    set: { model.setBatteryIsolation($0) }
                ))
                .labelsHidden()
                .toggleStyle(.switch)
                .tint(FlowTheme.charge)
                .disabled(!armed && !available)
            }

            HStack(spacing: 8) {
                isolationStat("Adapter", formatWatts(sample.adapterPower), FlowTheme.adapter)
                isolationStat("Battery", formatWatts(sample.batteryPower, signed: true), (sample.batteryPower ?? 0) < -0.25 ? FlowTheme.discharge : FlowTheme.charge)
                isolationStat("Hold", active ? "\(snapshot.mcl.limit)%" : (waiting ? "Armed" : "—"), active || waiting ? FlowTheme.system : FlowTheme.textTertiary)
            }

            VStack(alignment: .leading, spacing: 5) {
                bullet("Uses PowerUI only (no root): sets Manual Charge Limit to the current SoC and keeps it there, so the battery rests at ~0 W.")
                bullet("Exclusive with adapter isolation and hybrid: turning this on switches them off automatically.")
                bullet("The adapter carries the whole Mac. If total system load exceeds the adapter's capability, firmware can still supplement from the battery; the battery stat shows any negative current.")
                bullet("Unplug pauses the hold and restores the previous limit; while armed it keeps watching and resumes isolation automatically when the adapter is reconnected and SoC is at least 80%.")
                if calibrationOverride {
                    Text("macOS calibration override: macOS is charging to 100% and ignoring all charge limits. Unplug and reconnect the adapter to clear the override — battery isolation will resume automatically.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if waiting && !sample.adapterAttachedSMC {
                    Text("Waiting for the adapter — isolation will resume automatically when connected.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.system)
                } else if waiting && sample.soc < 80 {
                    Text("Waiting for at least 80% charge before resuming isolation.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                } else if !sample.adapterAttachedSMC {
                    Text("Connect the adapter to enable battery isolation.")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                } else if sample.soc < 80 {
                    Text("Charge to at least 80% first (PowerUI's charge-limit floor is 80%).")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.warning)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard(highlighted: active || waiting)
    }

    private func isolationStat(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(.system(size: 8.5, weight: .bold))
                
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(value)
                .font(.system(size: 13, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .padding(.horizontal, 9)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.white.opacity(0.035))
        )
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(FlowTheme.textTertiary.opacity(0.7)).frame(width: 3.5, height: 3.5).padding(.top, 5)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Adapter isolation control (root helper, CHIE)

struct AdapterIsolationPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        let snapshot = model.snapshot
        let helper = snapshot.helper
        let active = snapshot.isolationActive

        VStack(alignment: .leading, spacing: 13) {
            HStack {
                SectionLabel(title: "Adapter isolation")
                Spacer()
                PillBadge(
                    text: active ? "ACTIVE" : (helper.reachable ? "HELPER READY" : (helper.installed ? "HELPER OFFLINE" : "OPTIONAL")),
                    color: active ? FlowTheme.discharge : (helper.reachable ? FlowTheme.system : (helper.installed ? FlowTheme.warning : FlowTheme.textSecondary)),
                    filled: active
                )
            }

            if helper.reachable {
                HStack(alignment: .center, spacing: 10) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Isolate adapter (run on battery)")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(FlowTheme.textPrimary)
                        Text(active
                             ? "CHIE=0x08 · lease \(helper.remainingLease) s · CHIE is renewed every 2 s."
                             : "Cuts adapter input while the cable stays connected. No regulated current.")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(FlowTheme.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 4)
                    Toggle("", isOn: Binding(
                        get: { active },
                        set: { model.setAdapterIsolation($0) }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(FlowTheme.discharge)
                    .disabled(!snapshot.mcl.supported)
                }

                VStack(alignment: .leading, spacing: 5) {
                    bullet("Writes only SMC key CHIE: 0x08 disconnects adapter input, 0x00 reconnects it.")
                    bullet("Exclusive with battery isolation and hybrid: enabling this switches them off automatically.")
                    bullet("Native Manual Charge Limit is disabled first: firmware ignores CHIE while a native limit is active.")
                    bullet("The 12 s lease reconnects automatically on app crash, unplug, helper restart, or quit.")
                }

                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(FlowTheme.charge)
                    Text("Helper reachable · CHIE \(chieText(helper.chieInhibited))")
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(FlowTheme.textTertiary)
                    Spacer()
                    Button("Uninstall") {
                        model.uninstallHelper()
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textSecondary)
                    .disabled(active || model.helperBusy)
                }
            } else if helper.installed {
                Text("The root helper is installed but not answering. Reloading reinstalls its launch daemon.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FlowTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                helperButton(title: "Reload Helper…", action: "install")
            } else {
                Text("Optional. A small root daemon is needed because SMC writes require root. It only writes CHIE and keeps a renewable lease; telemetry and the native limit need no privileges.")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(FlowTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                helperButton(title: "Install Helper…", action: "install")
            }

            if model.helperBusy {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Waiting for administrator approval…")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                }
            }
            if let notice = model.notice {
                Text(notice)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FlowTheme.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let error = helper.error, helper.reachable, !active {
                Text(error)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(FlowTheme.warning)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func helperButton(title: String, action: String) -> some View {
        Button {
            model.installHelper()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "lock.shield.fill")
                Text(title)
            }
            .font(.system(size: 11.5, weight: .bold))
            .foregroundStyle(Color.black.opacity(0.85))
            .frame(maxWidth: .infinity)
            .padding(.vertical, 9)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(FlowTheme.system.opacity(0.90))
            )
        }
        .buttonStyle(.plain)
        .disabled(model.helperBusy)
    }

    private func bullet(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 6) {
            Circle().fill(FlowTheme.textTertiary.opacity(0.7)).frame(width: 3.5, height: 3.5).padding(.top, 5)
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func chieText(_ inhibited: Bool) -> String {
        inhibited ? "0x08" : "0x00"
    }
}

// MARK: - 5 W target research result

struct BatteryTargetPanel: View {
    let sample: PowerSample

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                SectionLabel(title: "5 W battery target")
                Spacer()
                PillBadge(text: "NO CURRENT SETPOINT", color: FlowTheme.warning)
            }

            targetRow(
                title: "Discharge at −5 W",
                badge: "NO STEADY STATE",
                badgeColor: FlowTheme.warning,
                text: "Needs adapter and battery to share load at a set current. macOS drain runs the whole Mac from the battery: adapter falls to ~0.2 W and battery power follows system load (~5 W only at idle)."
            )
            Divider().overlay(Color.white.opacity(0.07))
            targetRow(
                title: "Charge at +5 W",
                badge: "CAPPED PULSES ABOVE",
                badgeColor: FlowTheme.system,
                text: "No continuous current register. Hybrid Charge Mode uses 1 s capped native-limit pulses (~13 W peak on this Mac) spaced to average 1–5 W into the battery; the adapter supplies system load + the target. Instant battery power pulses rather than holding 5 W."
            )
            Text("The 45 W adapter rating is a contract ceiling, not a fixed split: adapter output is whatever the Mac consumes plus the battery target, up to PD/charger limits. No undocumented current register is written.")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func targetRow(title: String, badge: String, badgeColor: Color, text: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Spacer()
                PillBadge(text: badge, color: badgeColor)
            }
            Text(text)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

// MARK: - Safety panel

struct SafetyPanel: View {
    @ObservedObject var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Safety & restore", detail: "least privilege")
            Button {
                model.restoreAutomatic()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "arrow.uturn.backward.circle.fill")
                    Text("Restore Apple Automatic")
                    Spacer()
                    Image(systemName: "return")
                        .font(.system(size: 10, weight: .bold))
                        .opacity(0.65)
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color.black.opacity(0.86))
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(FlowTheme.charge.opacity(0.90))
                )
            }
            .buttonStyle(.plain)

            Button {
                model.emergencyReset()
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "exclamationmark.octagon.fill")
                    Text("Emergency Reset")
                    Spacer()
                }
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(FlowTheme.danger)
                .padding(.horizontal, 12)
                .padding(.vertical, 10)
                .background(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(FlowTheme.danger.opacity(0.10))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(FlowTheme.danger.opacity(0.45), lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Text("Restore releases CHIE, disables Manual Charge Limit, and verifies PowerUI state. Quitting reconnects the adapter and returns to Apple automatic if this app changed charge management. On a crash, the helper lease expires within 12 s.")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }
}

// MARK: - Diagnostics panel

struct DiagnosticsPanel: View {
    let sample: PowerSample

    private let keys = ["CHIE", "CHTE", "CH0B", "CH0C", "bfD0", "bfE0", "bfF0", "PDTR", "PSTR"]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                SectionLabel(title: "Interface diagnostics", detail: "live availability")
                Spacer()
                Text("macOS \(ProcessInfo.processInfo.operatingSystemVersionString.replacingOccurrences(of: "Version ", with: ""))")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(FlowTheme.textTertiary)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 6)], alignment: .leading, spacing: 6) {
                ForEach(keys, id: \.self) { key in
                    let present = sample.smcKeyPresence[key] ?? false
                    HStack(spacing: 5) {
                        Circle()
                            .fill(present ? FlowTheme.charge : FlowTheme.danger.opacity(0.78))
                            .frame(width: 5.5, height: 5.5)
                        Text(key)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(FlowTheme.textPrimary)
                        Spacer(minLength: 2)
                        Text(present ? "present" : "no value")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(present ? FlowTheme.charge : FlowTheme.textTertiary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                            .fill(Color.white.opacity(0.035))
                    )
                }
            }
            Text("Power path: SMC VD0R / ID0R / PDTR / PSTR, B0AV / B0AC / B0AP, TB0T, AC-W, CHIE. State & SoC: IORegistry AppleSmartBattery. Adapter contract: public IOPowerSources. System watts are derived as adapter − battery; PSTR lags one sample, and registry PowerTelemetryData can be stale for tens of seconds. bfD0/E0/F0 are listed in the SMC index but return no key info on this Mac.")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }
}

// MARK: - Error banner

struct ErrorBanner: View {
    let message: String
    let onDismiss: () -> Void

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(FlowTheme.warning)
                .padding(.top, 1)
            Text(message)
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(FlowTheme.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button {
                onDismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 10, weight: .bold))
                    .foregroundStyle(FlowTheme.textSecondary)
                    .padding(4)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 11)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(FlowTheme.warning.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(FlowTheme.warning.opacity(0.35), lineWidth: 1)
        )
    }
}
