import SwiftUI
import AppKit
import MachargeCore

enum ThermalText {
    static func format(_ celsius: Double?, decimals: Int = 0, fahrenheit: Bool) -> String {
        guard let celsius, celsius.isFinite else { return "—" }
        if fahrenheit {
            return String(format: "%.\(decimals)f°F", celsius * 9.0 / 5.0 + 32.0)
        }
        return String(format: "%.\(decimals)f°C", celsius)
    }

    static func color(_ celsius: Double?) -> Color {
        guard let celsius, celsius.isFinite else { return FlowTheme.textTertiary }
        if celsius >= 88 { return FlowTheme.danger }
        if celsius >= 70 { return FlowTheme.warning }
        return FlowTheme.charge
    }
}

// MARK: - Logic board visualization with live temperatures (universal MacBook layouts)

struct MotherboardThermalView: View {
    let fans: [FanInfo]
    let thermals: ThermalSnapshot
    let useFahrenheit: Bool
    let profile: ThermalBoardProfile

    var body: some View {
        let layout = ThermalBoardLayout.layout(for: profile)
        VStack(alignment: .leading, spacing: 9) {
            HStack {
                SectionLabel(title: "Logic board", detail: "\(profile.modelName) · \(fanDetail)")
                Spacer()
                PillBadge(
                    text: "SoC \(ThermalText.format(thermals.cpuAverageC, decimals: 0, fahrenheit: useFahrenheit))",
                    color: ThermalText.color(thermals.cpuAverageC)
                )
            }
            GeometryReader { geometry in
                let w = geometry.size.width
                let h = geometry.size.height
                ZStack {
                    bottomCase(w: w, h: h)
                    batteryPack(w: w, h: h, layout: layout)
                    logicBoard(w: w, h: h, layout: layout)
                    boardDetails(w: w, h: h, layout: layout)
                    fanAssembly(w: w, h: h, layout: layout)
                    heatsinkAndPipe(w: w, h: h, layout: layout)
                    ports(w: w, h: h, layout: layout)
                    components(w: w, h: h, layout: layout)
                }
            }
            .aspectRatio(layout.aspectRatio, contentMode: .fit)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .flowCard()
    }

    private var fanDetail: String {
        if fans.isEmpty { return "fanless" }
        return fans.count == 1 ? "1 fan" : "\(fans.count) fans"
    }

    // MARK: Bottom case and chassis

    @ViewBuilder
    private func bottomCase(w: CGFloat, h: CGFloat) -> some View {
        let shell = Path(roundedRect: CGRect(x: w * 0.012, y: h * 0.018, width: w * 0.976, height: h * 0.964), cornerRadius: w * 0.022)
        shell.fill(
            LinearGradient(
                colors: [Color(red: 0.24, green: 0.25, blue: 0.27), Color(red: 0.13, green: 0.135, blue: 0.15)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        )
        shell.stroke(Color.white.opacity(0.15), lineWidth: 1)

        let cavity = Path(roundedRect: CGRect(x: w * 0.03, y: h * 0.042, width: w * 0.94, height: h * 0.916), cornerRadius: w * 0.014)
        cavity.fill(Color(red: 0.052, green: 0.055, blue: 0.062))
        cavity.stroke(Color.black.opacity(0.7), lineWidth: 1.5)

        Canvas { context, _ in
            for hingeX in [0.335, 0.595] {
                let rect = CGRect(x: w * hingeX, y: h * 0.036, width: w * 0.07, height: h * 0.026)
                let hinge = Path(roundedRect: rect, cornerRadius: 2.5)
                context.fill(hinge, with: .color(Color(red: 0.56, green: 0.58, blue: 0.61)))
                context.stroke(hinge, with: .color(Color.black.opacity(0.45)), lineWidth: 0.8)
                let slot = Path(roundedRect: rect.insetBy(dx: w * 0.012, dy: h * 0.007), cornerRadius: 1.5)
                context.fill(slot, with: .color(Color.black.opacity(0.45)))
            }
            let copper = Path(roundedRect: CGRect(x: w * 0.425, y: h * 0.043, width: w * 0.15, height: h * 0.013), cornerRadius: 1.5)
            context.fill(copper, with: .color(Color(red: 0.48, green: 0.30, blue: 0.16)))
            context.stroke(copper, with: .color(Color.white.opacity(0.15)), lineWidth: 0.6)
        }

        Canvas { context, _ in
            let posts: [(CGFloat, CGFloat)] = [
                (0.065, 0.085), (0.935, 0.085), (0.062, 0.52), (0.938, 0.52),
                (0.065, 0.94), (0.935, 0.94), (0.35, 0.065), (0.65, 0.065), (0.5, 0.945)
            ]
            for post in posts {
                let rect = CGRect(x: w * post.0 - 4, y: h * post.1 - 4, width: 8, height: 8)
                context.fill(Path(ellipseIn: rect), with: .color(Color.black.opacity(0.55)))
                context.stroke(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.16)), lineWidth: 0.8)
            }
        }
    }

    // MARK: Battery pack

    @ViewBuilder
    private func batteryPack(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        let cells = layout.batteryCells
        let minX = (cells.map(\.x).min() ?? 0.04) - 0.010
        let maxX = (cells.map(\.maxX).max() ?? 0.96) + 0.010
        let minY = (cells.map(\.y).min() ?? 0.60) - 0.012
        let maxY = (cells.map(\.maxY).max() ?? 0.90) + 0.012
        let frame = Path(roundedRect: CGRect(x: w * minX, y: h * minY, width: w * (maxX - minX), height: h * (maxY - minY)), cornerRadius: w * 0.012)
        frame.fill(Color.black.opacity(0.35))
        frame.stroke(Color.white.opacity(0.06), lineWidth: 1)

        Canvas { context, _ in
            for cell in cells {
                let rect = CGRect(x: w * cell.x, y: h * cell.y, width: w * cell.width, height: h * cell.height)
                let path = Path(roundedRect: rect, cornerRadius: w * 0.010)
                context.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 0.115, green: 0.120, blue: 0.130), Color(red: 0.060, green: 0.064, blue: 0.070)]),
                        startPoint: CGPoint(x: rect.minX, y: rect.minY),
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    )
                )
                context.stroke(path, with: .color(Color.white.opacity(0.10)), lineWidth: 1)
                let inner = Path(roundedRect: rect.insetBy(dx: w * 0.008, dy: w * 0.008), cornerRadius: w * 0.006)
                context.stroke(inner, with: .color(Color.white.opacity(0.035)), lineWidth: 0.8)
            }
            if let connector = layout.batteryConnector {
                let rect = CGRect(x: w * connector.x, y: h * connector.y, width: w * connector.width, height: h * connector.height)
                let path = Path(roundedRect: rect, cornerRadius: 2)
                context.fill(path, with: .color(Color(red: 0.50, green: 0.31, blue: 0.16)))
                let bars = max(3, Int(rect.width / (w * 0.017)))
                for index in 0..<bars {
                    let barX = rect.minX + rect.width * CGFloat(index + 1) / CGFloat(bars + 1)
                    let bar = Path(roundedRect: CGRect(x: barX, y: rect.minY + rect.height * 0.18, width: w * 0.005, height: rect.height * 0.64), cornerRadius: 1)
                    context.fill(bar, with: .color(Color(red: 0.78, green: 0.55, blue: 0.30).opacity(0.8)))
                }
            }
        }

        Text("Li-ion battery pack")
            .font(.system(size: 7.5, weight: .semibold))
            .foregroundStyle(FlowTheme.textTertiary)
            .position(x: w * layout.batteryLabelPoint.x, y: h * layout.batteryLabelPoint.y)

        ThermalBadge(
            label: "Battery",
            celsius: thermals.batteryC,
            useFahrenheit: useFahrenheit,
            compact: false
        )
        .position(x: w * layout.batteryBadgePoint.x, y: h * layout.batteryBadgePoint.y)
    }

    // MARK: Logic board and generic PCB detail

    private func boardPath(w: CGFloat, h: CGFloat, points: [BoardPoint]) -> Path {
        Path { path in
            guard let first = points.first else { return }
            path.move(to: CGPoint(x: w * first.x, y: h * first.y))
            for point in points.dropFirst() {
                path.addLine(to: CGPoint(x: w * point.x, y: h * point.y))
            }
            path.closeSubpath()
        }
    }

    private func logicBoard(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        let board = boardPath(w: w, h: h, points: layout.boardPoints)
        return ZStack {
            board.fill(
                LinearGradient(
                    colors: [Color(red: 0.060, green: 0.070, blue: 0.080), Color(red: 0.038, green: 0.045, blue: 0.052)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            board.stroke(Color(red: 0.22, green: 0.50, blue: 0.39).opacity(0.30), lineWidth: 0.9)
        }
    }

    @ViewBuilder
    private func boardDetails(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        Canvas { context, _ in
            let board = boardPath(w: w, h: h, points: layout.boardPoints)
            var detail = context
            detail.clip(to: board)
            let xs = layout.boardPoints.map(\.x)
            let ys = layout.boardPoints.map(\.y)
            guard let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { return }
            let bw = maxX - minX
            let bh = maxY - minY
            func point(_ fx: CGFloat, _ fy: CGFloat) -> CGPoint {
                CGPoint(x: w * (minX + fx * bw), y: h * (minY + fy * bh))
            }

            let traces: [((CGFloat, CGFloat), (CGFloat, CGFloat))] = [
                ((0.06, 0.18), (0.28, 0.18)), ((0.06, 0.36), (0.24, 0.43)),
                ((0.14, 0.56), (0.42, 0.56)), ((0.36, 0.12), (0.62, 0.10)),
                ((0.48, 0.24), (0.68, 0.18)), ((0.60, 0.40), (0.84, 0.34)),
                ((0.68, 0.54), (0.90, 0.46)), ((0.74, 0.14), (0.86, 0.30)),
                ((0.18, 0.76), (0.34, 0.66)), ((0.54, 0.70), (0.78, 0.72)),
                ((0.82, 0.60), (0.92, 0.78)), ((0.44, 0.84), (0.56, 0.74))
            ]
            var tracePath = Path()
            for (a, b) in traces {
                tracePath.move(to: point(a.0, a.1))
                tracePath.addLine(to: point(b.0, b.1))
            }
            detail.stroke(
                tracePath,
                with: .color(Color(red: 0.26, green: 0.56, blue: 0.44).opacity(0.15)),
                style: StrokeStyle(lineWidth: 0.8, lineCap: .round)
            )

            for row in 0..<4 {
                for column in 0..<9 {
                    let fx = 0.07 + CGFloat(column) * 0.103 + CGFloat(row % 2) * 0.028
                    let fy = 0.17 + CGFloat(row) * 0.20
                    let center = point(fx, fy)
                    let rect = CGRect(x: center.x - 1.3, y: center.y - 1.3, width: 2.6, height: 2.6)
                    detail.fill(Path(ellipseIn: rect), with: .color(Color(red: 0.72, green: 0.52, blue: 0.26).opacity(0.48)))
                }
            }

            let chips: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
                (0.07, 0.09, 0.05, 0.06), (0.15, 0.07, 0.04, 0.05), (0.25, 0.10, 0.045, 0.055),
                (0.35, 0.075, 0.04, 0.05), (0.46, 0.08, 0.05, 0.06), (0.57, 0.07, 0.045, 0.055),
                (0.68, 0.09, 0.05, 0.06), (0.79, 0.08, 0.045, 0.06), (0.89, 0.12, 0.035, 0.055),
                (0.07, 0.66, 0.045, 0.06), (0.19, 0.73, 0.04, 0.05), (0.31, 0.68, 0.045, 0.06),
                (0.44, 0.72, 0.04, 0.05), (0.60, 0.68, 0.045, 0.055), (0.73, 0.72, 0.045, 0.055),
                (0.85, 0.66, 0.045, 0.06), (0.88, 0.44, 0.035, 0.05), (0.10, 0.47, 0.04, 0.05)
            ]
            for chip in chips {
                let origin = point(chip.0, chip.1)
                let rect = CGRect(x: origin.x, y: origin.y, width: bw * w * chip.2, height: bh * h * chip.3)
                let path = Path(roundedRect: rect, cornerRadius: 1.5)
                detail.fill(path, with: .color(Color(red: 0.13, green: 0.14, blue: 0.16).opacity(0.85)))
                detail.stroke(path, with: .color(Color.white.opacity(0.13)), lineWidth: 0.6)
            }

            var passives = Path()
            for row in 0..<5 {
                for column in 0..<10 {
                    let origin = point(0.08 + CGFloat(column) * 0.094 + CGFloat(row % 2) * 0.025, 0.30 + CGFloat(row) * 0.115)
                    passives.addRect(CGRect(x: origin.x, y: origin.y, width: w * 0.005, height: h * 0.009))
                }
            }
            detail.fill(passives, with: .color(Color(red: 0.56, green: 0.44, blue: 0.25).opacity(0.45)))
        }
    }

    // MARK: Fans, heat sinks and heat pipes

    @ViewBuilder
    private func fanAssembly(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        if !layout.fanCenters.isEmpty {
            let diameter = w * layout.fanDiameter
            let housingSide = diameter * 1.12
            Canvas { context, _ in
                for center in layout.fanCenters {
                    let cx = w * center.x
                    let cy = h * center.y
                    let rect = CGRect(x: cx - housingSide / 2, y: cy - housingSide / 2, width: housingSide, height: housingSide)
                    let housing = Path(roundedRect: rect, cornerRadius: w * 0.018)
                    context.fill(housing, with: .color(Color(red: 0.075, green: 0.080, blue: 0.090)))
                    context.stroke(housing, with: .color(Color.white.opacity(0.12)), lineWidth: 1)
                    let recess = Path(ellipseIn: CGRect(x: cx - diameter / 2, y: cy - diameter / 2, width: diameter, height: diameter))
                    context.fill(recess, with: .color(Color.black.opacity(0.45)))
                }
            }
            ForEach(Array(layout.fanCenters.enumerated()), id: \.offset) { index, center in
                let fan = index < fans.count ? fans[index] : nil
                SpinningFan(
                    rpm: fan?.currentRPM ?? 0,
                    maxRPM: max(fan?.maxRPM ?? 1, 1),
                    isRunning: fan?.isRunning ?? false
                )
                .frame(width: diameter * 0.96, height: diameter * 0.96)
                .position(x: w * center.x, y: h * center.y)
            }
            ForEach(Array(layout.fanCenters.enumerated()), id: \.offset) { index, center in
                let fan = index < fans.count ? fans[index] : nil
                Text(fan.map { "\(Int($0.currentRPM)) RPM" } ?? "NO FAN")
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(FlowTheme.textPrimary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 2.5)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.10), lineWidth: 0.8))
                    .position(x: w * center.x, y: h * layout.fanLabelY)
            }
        }
    }

    @ViewBuilder
    private func heatsinkAndPipe(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        Canvas { context, _ in
            for pipe in layout.heatPipes {
                var path = Path()
                path.move(to: CGPoint(x: w * pipe.start.x, y: h * pipe.start.y))
                path.addCurve(
                    to: CGPoint(x: w * pipe.end.x, y: h * pipe.end.y),
                    control1: CGPoint(x: w * pipe.control1.x, y: h * pipe.control1.y),
                    control2: CGPoint(x: w * pipe.control2.x, y: h * pipe.control2.y)
                )
                context.stroke(path, with: .color(Color.black.opacity(0.35)), style: StrokeStyle(lineWidth: h * 0.050, lineCap: .round))
                context.stroke(path, with: .color(Color(red: 0.16, green: 0.17, blue: 0.19)), style: StrokeStyle(lineWidth: h * 0.043, lineCap: .round))
                context.stroke(path, with: .color(Color.white.opacity(0.14)), style: StrokeStyle(lineWidth: 1.4, lineCap: .round))
            }
            for fin in layout.finStacks {
                let rect = CGRect(x: w * fin.x, y: h * fin.y, width: w * fin.width, height: h * fin.height)
                let block = Path(roundedRect: rect, cornerRadius: w * 0.008)
                context.fill(
                    block,
                    with: .linearGradient(
                        Gradient(colors: [Color(red: 0.26, green: 0.27, blue: 0.30), Color(red: 0.15, green: 0.16, blue: 0.18)]),
                        startPoint: CGPoint(x: rect.minX, y: rect.minY),
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    )
                )
                context.stroke(block, with: .color(Color.white.opacity(0.18)), lineWidth: 1)
                for index in 1..<8 {
                    let y = rect.minY + rect.height * CGFloat(index) / 8
                    var line = Path()
                    line.move(to: CGPoint(x: rect.minX + w * 0.010, y: y))
                    line.addLine(to: CGPoint(x: rect.maxX - w * 0.010, y: y))
                    context.stroke(line, with: .color(Color.black.opacity(0.35)), lineWidth: 1)
                }
            }
        }
    }

    // MARK: Ports alongside the chassis

    @ViewBuilder
    private func ports(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        Canvas { context, _ in
            let metal = Color(red: 0.56, green: 0.58, blue: 0.62)
            for port in layout.ports {
                let y = h * port.y
                let isLeft = port.side == .left
                switch port.kind {
                case .usbC:
                    let rect = CGRect(x: isLeft ? w * 0.014 : w * 0.956, y: y - h * 0.020, width: w * 0.030, height: h * 0.040)
                    let rim = Path(roundedRect: rect, cornerRadius: 3.5)
                    context.fill(rim, with: .color(metal))
                    context.stroke(rim, with: .color(Color.black.opacity(0.65)), lineWidth: 0.8)
                    let opening = Path(roundedRect: rect.insetBy(dx: w * 0.006, dy: h * 0.008), cornerRadius: 2.5)
                    context.fill(opening, with: .color(Color.black.opacity(0.88)))
                case .magsafe:
                    let rect = CGRect(x: w * 0.014, y: y - h * 0.017, width: w * 0.030, height: h * 0.034)
                    let rim = Path(roundedRect: rect, cornerRadius: 3.5)
                    context.fill(rim, with: .color(metal))
                    context.stroke(rim, with: .color(Color.black.opacity(0.65)), lineWidth: 0.8)
                    let opening = Path(roundedRect: rect.insetBy(dx: w * 0.007, dy: h * 0.008), cornerRadius: 2.5)
                    context.fill(opening, with: .color(Color.black.opacity(0.88)))
                    let dot = CGRect(x: rect.midX - 1, y: rect.midY - 1, width: 2, height: 2)
                    context.fill(Path(ellipseIn: dot), with: .color(Color(red: 0.95, green: 0.65, blue: 0.20)))
                case .hdmi:
                    let rect = CGRect(x: w * 0.946, y: y - h * 0.017, width: w * 0.040, height: h * 0.034)
                    let rim = Path(roundedRect: rect, cornerRadius: 2.5)
                    context.fill(rim, with: .color(metal))
                    context.fill(Path(roundedRect: rect.insetBy(dx: w * 0.006, dy: h * 0.007), cornerRadius: 2), with: .color(Color.black.opacity(0.88)))
                case .sd:
                    let rect = CGRect(x: w * 0.950, y: y - h * 0.020, width: w * 0.036, height: h * 0.040)
                    let rim = Path(roundedRect: rect, cornerRadius: 2.5)
                    context.fill(rim, with: .color(metal))
                    context.fill(Path(roundedRect: rect.insetBy(dx: w * 0.006, dy: h * 0.008), cornerRadius: 2), with: .color(Color.black.opacity(0.88)))
                case .headphone:
                    let cx = isLeft ? w * 0.028 : w * 0.978
                    let radius = w * 0.0075
                    let circle = Path(ellipseIn: CGRect(x: cx - radius, y: y - radius, width: radius * 2, height: radius * 2))
                    context.fill(circle, with: .color(Color.black.opacity(0.88)))
                    context.stroke(circle, with: .color(metal), lineWidth: 1.6)
                }
            }
        }
    }

    // MARK: Components with live temperatures

    @ViewBuilder
    private func components(w: CGFloat, h: CGFloat, layout: ThermalBoardLayout) -> some View {
        Canvas { context, _ in
            for chip in layout.ssdChips {
                let rect = CGRect(x: w * chip.x, y: h * chip.y, width: w * chip.width, height: h * chip.height)
                let path = Path(roundedRect: rect, cornerRadius: w * 0.004)
                context.fill(
                    path,
                    with: .linearGradient(
                        Gradient(colors: [Color(white: 0.78), Color(white: 0.48), Color(white: 0.64)]),
                        startPoint: CGPoint(x: rect.minX, y: rect.minY),
                        endPoint: CGPoint(x: rect.maxX, y: rect.maxY)
                    )
                )
                context.stroke(path, with: .color(Color.white.opacity(0.30)), lineWidth: 0.7)
            }
        }
        ThermalBadge(
            label: "SSD",
            celsius: thermals.ssdC,
            useFahrenheit: useFahrenheit,
            compact: true
        )
        .position(x: w * layout.ssdBadgePoint.x, y: h * layout.ssdBadgePoint.y)

        TempComponentBox(
            title: "Wi-Fi",
            tempC: thermals.wifiC,
            useFahrenheit: useFahrenheit,
            width: w * layout.wifiRect.width,
            height: h * layout.wifiRect.height
        )
        .position(x: w * layout.wifiRect.midX, y: h * layout.wifiRect.midY)

        TempComponentBox(
            title: "PMU",
            tempC: thermals.pmuC,
            useFahrenheit: useFahrenheit,
            width: w * layout.pmuRect.width,
            height: h * layout.pmuRect.height
        )
        .position(x: w * layout.pmuRect.midX, y: h * layout.pmuRect.midY)

        SoCBlock(
            chipLabel: profile.shortChipName,
            thermals: thermals,
            useFahrenheit: useFahrenheit
        )
        .frame(width: w * layout.socRect.width, height: h * layout.socRect.height)
        .position(x: w * layout.socRect.midX, y: h * layout.socRect.midY)

        Text(profile.family == .fanless
             ? "\(profile.modelIdentifier.uppercased()) · FANLESS"
             : "\(profile.shortChipName.uppercased()) · \(profile.modelIdentifier.uppercased())")
            .font(.system(size: 7, weight: .semibold))
            .foregroundStyle(FlowTheme.textTertiary.opacity(0.9))
            .lineLimit(1)
            .position(x: w * layout.footerPoint.x, y: h * layout.footerPoint.y)
    }
}

// MARK: - Board component views

private struct SoCBlock: View {
    let chipLabel: String
    let thermals: ThermalSnapshot
    let useFahrenheit: Bool

    var body: some View {
        VStack(spacing: 1) {
            Text(chipLabel)
                .font(.system(size: chipLabel.count > 5 ? 8 : 9.5, weight: .bold))
                .foregroundStyle(FlowTheme.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            valueRow("CPU", thermals.cpuAverageC)
            valueRow("GPU", thermals.gpuAverageC)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.20, green: 0.21, blue: 0.24), Color(red: 0.11, green: 0.12, blue: 0.14)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.white.opacity(0.24), lineWidth: 1)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(Color.white.opacity(0.07), lineWidth: 0.8)
                .padding(3)
        )
    }

    private func valueRow(_ label: String, _ celsius: Double?) -> some View {
        HStack(spacing: 3) {
            Text(label)
                .font(.system(size: 6.5, weight: .semibold))
                .foregroundStyle(FlowTheme.textTertiary)
            Text(ThermalText.format(celsius, decimals: 0, fahrenheit: useFahrenheit))
                .font(.system(size: 9, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThermalText.color(celsius))
        }
    }
}

private struct TempComponentBox: View {
    let title: String
    let tempC: Double?
    let useFahrenheit: Bool
    let width: CGFloat
    let height: CGFloat

    var body: some View {
        VStack(spacing: 1) {
            Text(title)
                .font(.system(size: 7, weight: .semibold))
                .foregroundStyle(FlowTheme.textSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            Text(ThermalText.format(tempC, decimals: 0, fahrenheit: useFahrenheit))
                .font(.system(size: 9.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThermalText.color(tempC))
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .padding(.horizontal, 2)
        .frame(width: width, height: height)
        .background(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(red: 0.15, green: 0.16, blue: 0.18), Color(red: 0.085, green: 0.09, blue: 0.10)],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
        )
        .overlay(
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.8)
        )
    }
}

private struct ThermalBadge: View {
    let label: String
    let celsius: Double?
    let useFahrenheit: Bool
    var compact: Bool = true

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: compact ? 7.5 : 8.5, weight: .semibold))
                .foregroundStyle(FlowTheme.textSecondary)
            Text(ThermalText.format(celsius, decimals: 0, fahrenheit: useFahrenheit))
                .font(.system(size: compact ? 9 : 10.5, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ThermalText.color(celsius))
        }
        .padding(.horizontal, compact ? 6 : 8)
        .padding(.vertical, compact ? 3 : 4)
        .background(Capsule().fill(Color.black.opacity(compact ? 0.42 : 0.5)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.8))
    }
}

private struct SpinningFan: View {
    let rpm: Double
    let maxRPM: Double
    let isRunning: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isRunning)) { timeline in
            Canvas { context, size in
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let radius = min(size.width, size.height) / 2
                let outerRect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                let outer = Path(ellipseIn: outerRect)
                context.fill(outer, with: .color(Color(red: 0.060, green: 0.065, blue: 0.075)))
                context.stroke(outer, with: .color(Color.white.opacity(0.18)), lineWidth: 1.2)

                let shroudRect = outerRect.insetBy(dx: radius * 0.06, dy: radius * 0.06)
                context.stroke(Path(ellipseIn: shroudRect), with: .color(Color.white.opacity(0.08)), lineWidth: 1)

                let ratio = max(0, min(1, rpm / max(0.0001, maxRPM)))
                let angle = isRunning
                    ? timeline.date.timeIntervalSinceReferenceDate * (0.9 + 5.8 * ratio)
                    : 0
                var bladesContext = context
                bladesContext.translateBy(x: center.x, y: center.y)
                bladesContext.rotate(by: .radians(angle))

                let blades = 33
                let bladeColor = Color(red: 0.32, green: 0.34, blue: 0.38).opacity(isRunning ? 0.95 : 0.58)
                for index in 0..<blades {
                    let theta = Double(index) * 2.0 * .pi / Double(blades)
                    let blade = bladePath(radius: radius * 0.90, theta: theta)
                    bladesContext.fill(blade, with: .color(bladeColor))
                    bladesContext.stroke(blade, with: .color(Color.white.opacity(0.09)), lineWidth: 0.5)
                }

                let hubRect = CGRect(x: center.x - radius * 0.30, y: center.y - radius * 0.30, width: radius * 0.60, height: radius * 0.60)
                let hub = Path(ellipseIn: hubRect)
                context.fill(hub, with: .color(Color(red: 0.24, green: 0.25, blue: 0.28)))
                context.stroke(hub, with: .color(Color.white.opacity(0.25)), lineWidth: 1)
                let hubInnerRect = hubRect.insetBy(dx: radius * 0.08, dy: radius * 0.08)
                let hubInner = Path(ellipseIn: hubInnerRect)
                context.fill(hubInner, with: .color(Color(red: 0.58, green: 0.60, blue: 0.64)))
                context.stroke(hubInner, with: .color(Color.black.opacity(0.25)), lineWidth: 0.8)
                let hubCenterRect = CGRect(x: center.x - radius * 0.07, y: center.y - radius * 0.07, width: radius * 0.14, height: radius * 0.14)
                context.fill(Path(ellipseIn: hubCenterRect), with: .color(Color.black.opacity(0.45)))
            }
        }
    }

    private func bladePath(radius: CGFloat, theta: Double) -> Path {
        let inner = radius * 0.38
        let outer = radius * 0.90
        let width: Double = 0.105
        let sweep: Double = 0.20
        func point(_ r: CGFloat, _ angle: Double) -> CGPoint {
            CGPoint(x: r * CGFloat(cos(angle)), y: r * CGFloat(sin(angle)))
        }
        let p1 = point(inner, theta)
        let p2 = point(outer, theta + sweep)
        let p3 = point(outer, theta + sweep + width)
        let p4 = point(inner, theta + width)
        var path = Path()
        path.move(to: p1)
        path.addQuadCurve(to: p2, control: point(radius * 0.60, theta + 0.05))
        path.addLine(to: p3)
        path.addQuadCurve(to: p4, control: point(radius * 0.64, theta + sweep + width * 0.5))
        path.closeSubpath()
        return path
    }
}
