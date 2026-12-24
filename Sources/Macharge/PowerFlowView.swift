import SwiftUI
import MachargeCore

// MARK: - Live power-flow diagram

struct PowerFlowView: View {
    let sample: PowerSample
    let isolationActive: Bool
    var batteryIsolationActive: Bool = false

    private var adapterPower: Double { max(0, sample.adapterPower ?? 0) }
    private var batteryPower: Double { sample.batteryPower ?? 0 }
    private var batteryColor: Color {
        if batteryPower > 0.25 { return FlowTheme.charge }
        if batteryPower < -0.25 { return FlowTheme.discharge }
        return FlowTheme.textTertiary
    }
    private var adapterActive: Bool {
        sample.adapterAttachedSMC && adapterPower > 0.5 && !isolationActive
            && sample.state != .adapterIsolated && sample.state != .firmwareDrain
    }

    var body: some View {
        HStack(alignment: .center, spacing: 6) {
            FlowNode(
                title: "Adapter",
                subtitle: sample.adapterAttachedSMC
                    ? (sample.adapterInfo.watts.map { "\($0) W PD" } ?? "USB-C")
                    : "Unplugged",
                symbol: "powerplug",
                value: sample.adapterAttachedSMC ? formatWatts(adapterPower) : "—",
                detail: adapterDetail,
                accent: FlowTheme.adapter,
                dimmed: !sample.adapterAttachedSMC,
                active: adapterActive
            )
            .frame(width: 148)

            FlowConnector(
                label: adapterLabel,
                value: adapterActive ? formatWatts(adapterPower) : (sample.adapterAttachedSMC ? "≈ 0 W" : "—"),
                color: FlowTheme.adapter,
                active: adapterActive,
                reversed: false
            )

            FlowNode(
                title: "System",
                subtitle: "Derived",
                symbol: "cpu",
                value: formatWatts(sample.systemPower),
                detail: "adapter − battery",
                accent: FlowTheme.system,
                dimmed: false,
                active: true
            )
            .frame(width: 160)

            FlowConnector(
                label: batteryFlowLabel,
                value: batteryFlowValue,
                color: batteryColor,
                active: abs(batteryPower) > 0.25,
                reversed: batteryPower < -0.25
            )

            BatteryNode(
                soc: sample.soc,
                value: formatWatts(batteryPower, signed: true),
                detail: batteryDetail,
                accent: batteryColor,
                isCharging: batteryPower > 0.25,
                isDischarging: batteryPower < -0.25,
                isolated: batteryIsolationActive
            )
            .frame(width: 150)
        }
        .frame(maxWidth: .infinity)
    }

    private var adapterDetail: String {
        if sample.adapterAttachedSMC, adapterActive,
           let volts = sample.adapterVoltage, let amps = sample.adapterCurrent {
            return String(format: "%.1f V · %.2f A", volts, amps)
        }
        if sample.adapterAttachedSMC {
            return sample.adapterInfo.watts.map { "\($0) W contract" } ?? "attached"
        }
        return "no adapter"
    }

    private var adapterLabel: String {
        if adapterActive { return "Adapter → system" }
        if !sample.adapterAttachedSMC { return "No adapter" }
        if isolationActive || sample.state == .adapterIsolated || sample.state == .firmwareDrain {
            return "Adapter input cut"
        }
        return "Adapter idle"
    }

    private var batteryFlowLabel: String {
        if batteryPower > 0.25 { return "System → battery" }
        if batteryPower < -0.25 { return "Battery → system" }
        return batteryIsolationActive ? "Battery isolated" : "Battery idle"
    }

    private var batteryFlowValue: String {
        if abs(batteryPower) > 0.25 { return formatWatts(batteryPower, signed: true) }
        if batteryIsolationActive { return "0.00 W" }
        return "0.00 W"
    }

    private var batteryDetail: String {
        if batteryIsolationActive { return "isolated · \(sample.soc)%" }
        if let temp = sample.batteryTemperature {
            return String(format: "%.1f °C · %d%%", temp, sample.soc)
        }
        return "\(sample.soc)%"
    }
}

private struct FlowNode: View {
    let title: String
    let subtitle: String
    let symbol: String
    let value: String
    let detail: String
    let accent: Color
    let dimmed: Bool
    let active: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(dimmed ? FlowTheme.textTertiary : accent)
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.textSecondary)
                Spacer(minLength: 0)
                Text(subtitle)
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(FlowTheme.textTertiary)
                    .lineLimit(1)
            }
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(dimmed ? FlowTheme.textSecondary : FlowTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(detail)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(active ? 0.06 : 0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(active ? 0.12 : 0.07), lineWidth: 1)
        )
    }
}

private struct BatteryNode: View {
    let soc: Int
    let value: String
    let detail: String
    let accent: Color
    let isCharging: Bool
    let isDischarging: Bool
    let isolated: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 6) {
                Image(systemName: isCharging ? "battery.75percent" : (isDischarging ? "battery.25percent" : "battery.50percent"))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)
                Text("Battery")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(FlowTheme.textSecondary)
                Spacer(minLength: 0)
                Text("\(soc)%")
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(FlowTheme.textTertiary)
            }
            Text(value)
                .font(.system(size: 24, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(FlowTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.09))
                    Capsule()
                        .fill(accent.opacity(0.85))
                        .frame(width: max(3, geometry.size.width * CGFloat(min(100, max(0, soc))) / 100.0))
                }
            }
            .frame(height: 3.5)
            Text(detail)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.white.opacity(isolated ? 0.075 : 0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(accent.opacity(isolated ? 0.35 : 0.18), lineWidth: 1)
        )
    }
}

private struct FlowConnector: View {
    let label: String
    let value: String
    let color: Color
    let active: Bool
    let reversed: Bool

    var body: some View {
        VStack(spacing: 5) {
            Text(label)
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(active ? FlowTheme.textSecondary : FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            ZStack {
                Capsule()
                    .fill(Color.white.opacity(0.13))
                    .frame(height: 1.5)
                if active {
                    TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: false)) { timeline in
                        Canvas { context, size in
                            let phase = timeline.date.timeIntervalSinceReferenceDate
                            let count = 3
                            for index in 0..<count {
                                var t = (Double(index) / Double(count) + phase * 0.7)
                                    .truncatingRemainder(dividingBy: 1.0)
                                if t < 0 { t += 1 }
                                if reversed { t = 1.0 - t }
                                let center = CGPoint(x: size.width * CGFloat(t), y: size.height / 2)
                                let dot = CGRect(x: center.x - 1.8, y: center.y - 1.8, width: 3.6, height: 3.6)
                                context.fill(Path(ellipseIn: dot), with: .color(color))
                            }
                        }
                    }
                    .frame(height: 8)
                }
            }
            .frame(height: 8)
            Text(value)
                .font(.system(size: 12.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(active ? FlowTheme.textPrimary : FlowTheme.textTertiary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .frame(maxWidth: .infinity)
    }
}

// MARK: - Power history chart

struct PowerChartView: View {
    let history: [PowerSample]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                SectionLabel(title: "Power history", detail: "last \(min(history.count, 120)) s")
                Spacer(minLength: 0)
                legendDot("Adapter", FlowTheme.adapter)
                legendDot("System", FlowTheme.system)
                legendDot("Battery", FlowTheme.charge)
            }
            Canvas { context, size in
                drawChart(context: &context, size: size)
            }
            .frame(height: 156)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.black.opacity(0.12))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.06), lineWidth: 1)
            )
        }
    }

    private func legendDot(_ title: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5, height: 5)
            Text(title)
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(FlowTheme.textSecondary)
        }
    }

    private func drawChart(context: inout GraphicsContext, size: CGSize) {
        let left: CGFloat = 34
        let right: CGFloat = 10
        let top: CGFloat = 10
        let bottom: CGFloat = 18
        let plot = CGRect(x: left, y: top, width: max(1, size.width - left - right), height: max(1, size.height - top - bottom))

        let samples = Array(history.suffix(120))
        var peak = 10.0
        for sample in samples {
            peak = max(peak, sample.adapterPower ?? 0, sample.systemPower ?? 0, abs(sample.batteryPower ?? 0))
        }
        let maxY = ceil(peak / 10.0) * 10.0

        for step in 0...4 {
            let fraction = CGFloat(step) / 4.0
            let y = plot.maxY - plot.height * fraction
            var grid = Path()
            grid.move(to: CGPoint(x: plot.minX, y: y))
            grid.addLine(to: CGPoint(x: plot.maxX, y: y))
            context.stroke(
                grid,
                with: .color(Color.white.opacity(step == 0 ? 0.12 : 0.05)),
                style: StrokeStyle(lineWidth: 1, dash: step == 0 ? [] : [2, 5])
            )
            let label = Text(String(format: "%.0f W", maxY * Double(fraction)))
                .font(.system(size: 9, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
            context.draw(label, at: CGPoint(x: left - 6, y: y), anchor: .trailing)
        }

        guard samples.count >= 2 else {
            let waiting = Text("Collecting samples…")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(FlowTheme.textTertiary)
            context.draw(waiting, at: CGPoint(x: plot.midX, y: plot.midY), anchor: .center)
            return
        }

        let count = samples.count
        func point(index: Int, value: Double) -> CGPoint {
            let x = plot.minX + plot.width * CGFloat(index) / CGFloat(max(1, count - 1))
            let clamped = min(max(value, 0), maxY)
            let y = plot.maxY - plot.height * CGFloat(clamped / maxY)
            return CGPoint(x: x, y: y)
        }

        func strokeSeries(_ value: (PowerSample) -> Double, color: Color) {
            var path = Path()
            for (index, sample) in samples.enumerated() {
                let p = point(index: index, value: value(sample))
                if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
            }
            context.stroke(path, with: .color(color.opacity(0.9)), style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
            if let lastSample = samples.last {
                let endPoint = point(index: samples.count - 1, value: value(lastSample))
                let dot = CGRect(x: endPoint.x - 2.2, y: endPoint.y - 2.2, width: 4.4, height: 4.4)
                context.fill(Path(ellipseIn: dot), with: .color(color))
            }
        }

        strokeSeries({ $0.adapterPower ?? 0 }, color: FlowTheme.adapter)
        strokeSeries({ $0.systemPower ?? 0 }, color: FlowTheme.system)
        strokeSeries({ abs($0.batteryPower ?? 0) }, color: FlowTheme.charge)

        let startLabel = Text("−\(min(samples.count, 120)) s")
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(FlowTheme.textTertiary)
        context.draw(startLabel, at: CGPoint(x: plot.minX + 18, y: size.height - 5), anchor: .center)
        let nowLabel = Text("now")
            .font(.system(size: 9, weight: .medium))
            .foregroundStyle(FlowTheme.textTertiary)
        context.draw(nowLabel, at: CGPoint(x: plot.maxX - 10, y: size.height - 5), anchor: .center)
    }
}
