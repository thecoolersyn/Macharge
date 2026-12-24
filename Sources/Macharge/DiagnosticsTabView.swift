import SwiftUI

struct DiagnosticsTabView: View {
    @StateObject private var model = DiagnosticsModel()

    var body: some View {
        ScrollView(.vertical, showsIndicators: false) {
            VStack(spacing: 10) {
                header
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)],
                    alignment: .leading,
                    spacing: 10
                ) {
                    systemCard
                    cpuMemoryCard
                    displayCard
                    storageCard
                    batteryCard
                    adapterCard
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .padding(.bottom, 18)
        }
        .onAppear { model.refresh() }
    }

    private var header: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Diagnostics")
                    .font(.system(size: 19, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Text("Hardware, software, display, storage and adapter details")
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(FlowTheme.textTertiary)
            }
            Spacer()
            Button {
                model.refresh()
            } label: {
                HStack(spacing: 6) {
                    LucideIcon(name: "refresh-cw", size: 13, color: FlowTheme.textSecondary)
                    Text("Refresh")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                }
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
        }
        .padding(.bottom, 2)
    }

    private var systemCard: some View {
        infoCard(icon: "laptop", title: "System") {
            row("Model", model.info.system.modelName)
            row("Identifier", model.info.system.modelIdentifier)
            row("macOS", "\(model.info.system.macOSVersion) (\(model.info.system.build))")
            row("Kernel", model.info.system.kernel)
            row("Architecture", model.info.system.architecture)
            row("Serial number", nil, masked: model.info.system.serial)
            row("Hardware UUID", model.info.system.hardwareUUID)
        }
    }

    private var cpuMemoryCard: some View {
        let sys = model.info.system
        let coreText = sys.performanceCores > 0
            ? "\(sys.physicalCores) (\(sys.performanceCores)P + \(sys.efficiencyCores)E) · \(sys.logicalCores) threads"
            : "\(sys.physicalCores) cores · \(sys.logicalCores) threads"
        return infoCard(icon: "cpu", title: "CPU & Memory") {
            row("Chip", sys.chip)
            row("Cores", coreText)
            row("Memory", formatBytesUInt(sys.memoryBytes))
            row("Page size", "\(sys.pageSize) bytes")
        }
    }

    private var displayCard: some View {
        let d = model.info.display
        return infoCard(icon: "monitor", title: "Display") {
            row("Panel", d.name)
            row("Screen size", d.sizeInches)
            if let panel = d.panelResolution {
                row("Panel resolution", panel)
            }
            row("Current mode", "\(d.pixelWidth) × \(d.pixelHeight)")
            row("Logical resolution", "\(d.logicalWidth) × \(d.logicalHeight) @\(String(format: "%.0f", d.scale))x")
            row("Refresh rate", String(format: "%.0f Hz", d.refreshRate))
        }
    }

    private var storageCard: some View {
        let s = model.info.storage
        return infoCard(icon: "hard-drive", title: "Storage") {
            row("Device", s.name)
            row("Manufacturer", s.manufacturer)
            row("Serial number", nil, masked: s.serial ?? "—")
            row("Firmware", s.firmware ?? "—")
            row("Medium", "\(s.mediumType) · \(s.fileSystem)")
            row("Capacity", "\(formatBytes(s.capacityBytes)) · \(formatBytes(s.freeBytes)) free")
            Divider().overlay(Color.white.opacity(0.07))
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("SSD speed")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(FlowTheme.textSecondary)
                    if model.speedTestRunning {
                        Text("Measuring 64 MB…")
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(FlowTheme.textTertiary)
                    } else if let result = model.speedTestResult {
                        Text(String(format: "Read %.0f MB/s · Write %.0f MB/s", result.readMBps, result.writeMBps))
                            .font(.system(size: 11.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(FlowTheme.charge)
                    } else if let error = model.speedTestError {
                        Text(error)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(FlowTheme.warning)
                    } else {
                        Text("Not measured — 64 MB uncached sequential test")
                            .font(.system(size: 10, weight: .regular))
                            .foregroundStyle(FlowTheme.textTertiary)
                    }
                }
                Spacer(minLength: 4)
                Button {
                    model.runSpeedTest()
                } label: {
                    Text(model.speedTestRunning ? "Testing…" : "Run test")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(FlowTheme.textPrimary)
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.white.opacity(0.07))
                        )
                }
                .buttonStyle(.plain)
                .disabled(model.speedTestRunning)
            }
        }
    }

    private var batteryCard: some View {
        let sys = model.info.system
        return infoCard(icon: "battery-charging", title: "Battery") {
            row("Serial number", nil, masked: sys.batterySerial ?? "—")
            row("Cycle count", "\(sys.batteryCycles)")
            if let health = sys.batteryHealthPercent {
                row("Health", String(format: "%.0f%%", health))
            } else {
                row("Health", "—")
            }
        }
    }

    private var adapterCard: some View {
        let adapter = model.info.adapter
        return infoCard(icon: "plug", title: "Power adapter") {
            if !adapter.present {
                Text("No adapter details available.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FlowTheme.textTertiary)
            } else {
                row("Contract", adapter.watts.map { "\($0) W USB-C PD" } ?? "—")
                if let voltage = adapter.voltage, let current = adapter.current {
                    row("Contract V / A", String(format: "%.1f V · %.2f A", voltage, current))
                }
                row("Manufacturer", adapter.manufacturer ?? "Not reported by adapter")
                if let serial = adapter.serial {
                    row("Serial number", nil, masked: serial)
                } else {
                    row("Serial number", "Not reported by adapter")
                }
            }
        }
    }

    private func infoCard<Content: View>(icon: String, title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 7) {
                LucideIcon(name: icon, size: 15, color: FlowTheme.system)
                Text(title)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(FlowTheme.textPrimary)
                Spacer(minLength: 0)
            }
            VStack(alignment: .leading, spacing: 8) {
                content()
            }
        }
        .padding(13)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private func row(_ label: String, _ value: String?, masked: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Text(label)
                .font(.system(size: 10.5, weight: .regular))
                .foregroundStyle(FlowTheme.textSecondary)
                .frame(width: 112, alignment: .leading)
            if let masked {
                if masked == "—" {
                    Text("—")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(FlowTheme.textTertiary)
                } else {
                    Text("••••••••")
                        .font(.system(size: 11, weight: .medium))
                        .monospacedDigit()
                        .foregroundStyle(FlowTheme.textPrimary)
                        .help(masked)
                }
            } else {
                Text(value ?? "—")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(FlowTheme.textPrimary)
                    .lineLimit(2)
                    .textSelection(.enabled)
            }
            Spacer(minLength: 0)
        }
    }
}
