import Foundation
import CoreGraphics
import MachargeCore

struct BoardPoint: Equatable {
    var x: CGFloat
    var y: CGFloat
    var cgPoint: CGPoint { CGPoint(x: x, y: y) }

    init(_ x: CGFloat, _ y: CGFloat) {
        self.x = x
        self.y = y
    }
}

struct BoardRect: Equatable {
    var x: CGFloat
    var y: CGFloat
    var width: CGFloat
    var height: CGFloat

    var minX: CGFloat { x }
    var maxX: CGFloat { x + width }
    var midX: CGFloat { x + width / 2 }
    var minY: CGFloat { y }
    var maxY: CGFloat { y + height }
    var midY: CGFloat { y + height / 2 }

    init(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }
}

struct HeatPipeCurve: Equatable {
    var start: BoardPoint
    var control1: BoardPoint
    var control2: BoardPoint
    var end: BoardPoint
}

enum BoardPortKind: Equatable {
    case usbC
    case headphone
    case magsafe
    case hdmi
    case sd
}

enum BoardPortSide: Equatable {
    case left
    case right
}

struct BoardPort: Equatable {
    var kind: BoardPortKind
    var side: BoardPortSide
    var y: CGFloat
}

/// Normalized geometry for one logic-board layout family. All coordinates are
/// fractions of the board view's width (x) and height (y); renderers multiply by
/// the live GeometryReader size. Layouts are family templates based on public
/// iFixit teardown photographs and adjust labels/sensors dynamically.
struct ThermalBoardLayout {
    let aspectRatio: CGFloat
    let boardPoints: [BoardPoint]
    let batteryCells: [BoardRect]
    let batteryConnector: BoardRect?
    let batteryBadgePoint: BoardPoint
    let batteryLabelPoint: BoardPoint
    let fanCenters: [BoardPoint]
    let fanDiameter: CGFloat
    let fanLabelY: CGFloat
    let finStacks: [BoardRect]
    let heatPipes: [HeatPipeCurve]
    let socRect: BoardRect
    let ssdChips: [BoardRect]
    let ssdBadgePoint: BoardPoint
    let wifiRect: BoardRect
    let pmuRect: BoardRect
    let footerPoint: BoardPoint
    let ports: [BoardPort]

    static func layout(for profile: ThermalBoardProfile) -> ThermalBoardLayout {
        switch profile.family {
        case .singleFanPro13:
            return singleFanProLayout()
        case .dualFanCompact13, .dualFan15, .dualFan14, .dualFan16:
            let appleSilicon = profile.shortChipName.range(of: "^M[0-9]", options: .regularExpression) != nil
            return dualFanLayout(family: profile.family, appleSilicon: appleSilicon)
        case .singleFanAir:
            return singleFanAirLayout()
        case .fanless:
            return fanlessLayout()
        }
    }

    // MARK: 13-inch single-fan Pro (M1/M2 and 2018–2020 two-port Intel)

    private static func singleFanProLayout() -> ThermalBoardLayout {
        ThermalBoardLayout(
            aspectRatio: 1.432,
            boardPoints: [
                BoardPoint(0.305, 0.105), BoardPoint(0.935, 0.105), BoardPoint(0.952, 0.128),
                BoardPoint(0.952, 0.515), BoardPoint(0.928, 0.545), BoardPoint(0.700, 0.545),
                BoardPoint(0.674, 0.560), BoardPoint(0.333, 0.560), BoardPoint(0.305, 0.532)
            ],
            batteryCells: [
                BoardRect(0.045, 0.603, 0.292, 0.300),
                BoardRect(0.343, 0.603, 0.152, 0.300),
                BoardRect(0.505, 0.603, 0.152, 0.300),
                BoardRect(0.667, 0.603, 0.288, 0.300)
            ],
            batteryConnector: BoardRect(0.435, 0.922, 0.130, 0.016),
            batteryBadgePoint: BoardPoint(0.505, 0.665),
            batteryLabelPoint: BoardPoint(0.190, 0.885),
            fanCenters: [BoardPoint(0.185, 0.345)],
            fanDiameter: 0.205,
            fanLabelY: 0.535,
            finStacks: [BoardRect(0.062, 0.100, 0.236, 0.095)],
            heatPipes: [
                HeatPipeCurve(
                    start: BoardPoint(0.635, 0.370),
                    control1: BoardPoint(0.545, 0.385),
                    control2: BoardPoint(0.430, 0.255),
                    end: BoardPoint(0.305, 0.185)
                )
            ],
            socRect: BoardRect(0.617, 0.255, 0.170, 0.180),
            ssdChips: [BoardRect(0.432, 0.202, 0.044, 0.050), BoardRect(0.488, 0.202, 0.044, 0.050)],
            ssdBadgePoint: BoardPoint(0.482, 0.162),
            wifiRect: BoardRect(0.821, 0.153, 0.082, 0.078),
            pmuRect: BoardRect(0.562, 0.140, 0.066, 0.070),
            footerPoint: BoardPoint(0.455, 0.582),
            ports: [
                BoardPort(kind: .usbC, side: .left, y: 0.215),
                BoardPort(kind: .usbC, side: .left, y: 0.325),
                BoardPort(kind: .headphone, side: .right, y: 0.235)
            ]
        )
    }

    // MARK: Dual-fan Pro layouts (13-inch compact, 15-inch, 14-inch, 16-inch)

    private static func dualFanLayout(family: ThermalBoardFamily, appleSilicon: Bool) -> ThermalBoardLayout {
        let isCompact = family == .dualFanCompact13
        let diameter: CGFloat
        switch family {
        case .dualFanCompact13: diameter = 0.125
        case .dualFan15: diameter = 0.155
        case .dualFan14: diameter = 0.170
        default: diameter = 0.185
        }
        let finWidth: CGFloat = isCompact ? 0.185 : 0.210
        let finStacks = [
            BoardRect(0.055, 0.098, finWidth, 0.085),
            BoardRect(1.0 - 0.055 - finWidth, 0.098, finWidth, 0.085)
        ]
        let soc = BoardRect(0.430, 0.275, 0.140, 0.170)
        let leftEnd = BoardPoint(finStacks[0].maxX, finStacks[0].midY)
        let rightEnd = BoardPoint(finStacks[1].minX, finStacks[1].midY)
        let pipes = [
            HeatPipeCurve(
                start: BoardPoint(soc.minX, soc.midY),
                control1: BoardPoint(soc.minX - 0.075, soc.midY + 0.01),
                control2: BoardPoint(leftEnd.x + 0.045, leftEnd.y + 0.060),
                end: leftEnd
            ),
            HeatPipeCurve(
                start: BoardPoint(soc.maxX, soc.midY),
                control1: BoardPoint(soc.maxX + 0.075, soc.midY + 0.01),
                control2: BoardPoint(rightEnd.x - 0.045, rightEnd.y + 0.060),
                end: rightEnd
            )
        ]
        let batteryCells = makeCells(count: isCompact ? 4 : 6, x0: 0.040, x1: 0.960, y: 0.625, height: 0.285, gap: 0.008)
        let ports: [BoardPort]
        if isCompact {
            ports = [
                BoardPort(kind: .usbC, side: .left, y: 0.220), BoardPort(kind: .usbC, side: .left, y: 0.330),
                BoardPort(kind: .usbC, side: .right, y: 0.220), BoardPort(kind: .usbC, side: .right, y: 0.330),
                BoardPort(kind: .headphone, side: .right, y: 0.440)
            ]
        } else if appleSilicon {
            ports = [
                BoardPort(kind: .magsafe, side: .left, y: 0.165),
                BoardPort(kind: .usbC, side: .left, y: 0.255), BoardPort(kind: .usbC, side: .left, y: 0.345),
                BoardPort(kind: .headphone, side: .left, y: 0.435),
                BoardPort(kind: .hdmi, side: .right, y: 0.215),
                BoardPort(kind: .sd, side: .right, y: 0.305),
                BoardPort(kind: .usbC, side: .right, y: 0.395)
            ]
        } else {
            ports = [
                BoardPort(kind: .usbC, side: .left, y: 0.215), BoardPort(kind: .usbC, side: .left, y: 0.325),
                BoardPort(kind: .usbC, side: .right, y: 0.215), BoardPort(kind: .usbC, side: .right, y: 0.325),
                BoardPort(kind: .headphone, side: .right, y: 0.430)
            ]
        }
        return ThermalBoardLayout(
            aspectRatio: 1.420,
            boardPoints: [
                BoardPoint(0.050, 0.098), BoardPoint(0.950, 0.098),
                BoardPoint(0.950, 0.585), BoardPoint(0.050, 0.585)
            ],
            batteryCells: batteryCells,
            batteryConnector: BoardRect(0.440, 0.922, 0.120, 0.016),
            batteryBadgePoint: BoardPoint(0.500, 0.690),
            batteryLabelPoint: BoardPoint(0.180, 0.885),
            fanCenters: [BoardPoint(0.160, 0.335), BoardPoint(0.840, 0.335)],
            fanDiameter: diameter,
            fanLabelY: 0.545,
            finStacks: finStacks,
            heatPipes: pipes,
            socRect: soc,
            ssdChips: [BoardRect(0.4575, 0.195, 0.040, 0.045), BoardRect(0.5025, 0.195, 0.040, 0.045)],
            ssdBadgePoint: BoardPoint(0.500, 0.158),
            wifiRect: BoardRect(0.575, 0.128, 0.065, 0.058),
            pmuRect: BoardRect(0.365, 0.128, 0.060, 0.058),
            footerPoint: BoardPoint(0.500, 0.605),
            ports: ports
        )
    }

    // MARK: 13-inch MacBook Air (2018–2020 Intel, single fan)

    private static func singleFanAirLayout() -> ThermalBoardLayout {
        let batteryCells = [
            BoardRect(0.045, 0.445, 0.258, 0.455),
            BoardRect(0.315, 0.445, 0.166, 0.455),
            BoardRect(0.493, 0.445, 0.166, 0.455),
            BoardRect(0.671, 0.445, 0.284, 0.455)
        ]
        let soc = BoardRect(0.500, 0.190, 0.130, 0.140)
        return ThermalBoardLayout(
            aspectRatio: 1.430,
            boardPoints: [
                BoardPoint(0.290, 0.105), BoardPoint(0.940, 0.105),
                BoardPoint(0.940, 0.405), BoardPoint(0.290, 0.405)
            ],
            batteryCells: batteryCells,
            batteryConnector: BoardRect(0.435, 0.922, 0.130, 0.016),
            batteryBadgePoint: BoardPoint(0.500, 0.492),
            batteryLabelPoint: BoardPoint(0.190, 0.885),
            fanCenters: [BoardPoint(0.160, 0.245)],
            fanDiameter: 0.150,
            fanLabelY: 0.420,
            finStacks: [BoardRect(0.055, 0.095, 0.200, 0.075)],
            heatPipes: [
                HeatPipeCurve(
                    start: BoardPoint(soc.minX, soc.midY),
                    control1: BoardPoint(0.420, 0.250),
                    control2: BoardPoint(0.330, 0.170),
                    end: BoardPoint(0.255, 0.135)
                )
            ],
            socRect: soc,
            ssdChips: [BoardRect(0.700, 0.180, 0.036, 0.042), BoardRect(0.742, 0.180, 0.036, 0.042)],
            ssdBadgePoint: BoardPoint(0.721, 0.145),
            wifiRect: BoardRect(0.855, 0.140, 0.065, 0.060),
            pmuRect: BoardRect(0.405, 0.145, 0.060, 0.055),
            footerPoint: BoardPoint(0.600, 0.390),
            ports: [
                BoardPort(kind: .usbC, side: .left, y: 0.215),
                BoardPort(kind: .usbC, side: .left, y: 0.325),
                BoardPort(kind: .headphone, side: .right, y: 0.235)
            ]
        )
    }

    // MARK: Fanless layouts (MacBook Air M1+ and 12-inch MacBook)

    private static func fanlessLayout() -> ThermalBoardLayout {
        let batteryCells = [
            BoardRect(0.045, 0.450, 0.258, 0.450),
            BoardRect(0.315, 0.450, 0.166, 0.450),
            BoardRect(0.493, 0.450, 0.166, 0.450),
            BoardRect(0.671, 0.450, 0.284, 0.450)
        ]
        let soc = BoardRect(0.435, 0.200, 0.130, 0.150)
        return ThermalBoardLayout(
            aspectRatio: 1.430,
            boardPoints: [
                BoardPoint(0.060, 0.105), BoardPoint(0.940, 0.105),
                BoardPoint(0.940, 0.415), BoardPoint(0.060, 0.415)
            ],
            batteryCells: batteryCells,
            batteryConnector: BoardRect(0.435, 0.922, 0.130, 0.016),
            batteryBadgePoint: BoardPoint(0.500, 0.497),
            batteryLabelPoint: BoardPoint(0.190, 0.885),
            fanCenters: [],
            fanDiameter: 0,
            fanLabelY: 0,
            finStacks: [],
            heatPipes: [],
            socRect: soc,
            ssdChips: [BoardRect(0.635, 0.180, 0.036, 0.042), BoardRect(0.677, 0.180, 0.036, 0.042)],
            ssdBadgePoint: BoardPoint(0.656, 0.145),
            wifiRect: BoardRect(0.855, 0.140, 0.065, 0.060),
            pmuRect: BoardRect(0.320, 0.145, 0.060, 0.055),
            footerPoint: BoardPoint(0.500, 0.430),
            ports: [
                BoardPort(kind: .usbC, side: .left, y: 0.215),
                BoardPort(kind: .usbC, side: .left, y: 0.325),
                BoardPort(kind: .headphone, side: .right, y: 0.235)
            ]
        )
    }

    private static func makeCells(
        count: Int,
        x0: CGFloat,
        x1: CGFloat,
        y: CGFloat,
        height: CGFloat,
        gap: CGFloat
    ) -> [BoardRect] {
        guard count > 0 else { return [] }
        let totalGap = gap * CGFloat(count - 1)
        let width = (x1 - x0 - totalGap) / CGFloat(count)
        return (0..<count).map { index in
            BoardRect(x0 + CGFloat(index) * (width + gap), y, width, height)
        }
    }
}
