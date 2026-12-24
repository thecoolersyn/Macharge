import SwiftUI
import AppKit
import MachargeCore

enum AppTheme: String, CaseIterable, Identifiable {
    case frosted
    case liquid

    var id: String { rawValue }

    var title: String {
        switch self {
        case .frosted: return "Frosted Glass"
        case .liquid: return "Liquid Glass"
        }
    }

    var detail: String {
        switch self {
        case .frosted: return "Dark frosted window with subtle translucent cards."
        case .liquid: return "Native Liquid Glass panels with brighter edge highlights."
        }
    }
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .frosted
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

enum FlowTheme {
    static let backgroundTint = Color(red: 0.045, green: 0.055, blue: 0.075)
    static let cardFill = Color.white.opacity(0.045)
    static let cardFillStrong = Color.white.opacity(0.075)
    static let cardStroke = Color.white.opacity(0.10)
    static let cardStrokeSoft = Color.white.opacity(0.06)

    static let textPrimary = Color.white.opacity(0.93)
    static let textSecondary = Color.white.opacity(0.64)
    static let textTertiary = Color.white.opacity(0.40)

    static let adapter = Color(red: 0.94, green: 0.72, blue: 0.40)
    static let system = Color(red: 0.52, green: 0.78, blue: 0.98)
    static let charge = Color(red: 0.48, green: 0.85, blue: 0.62)
    static let discharge = Color(red: 0.76, green: 0.64, blue: 0.96)
    static let danger = Color(red: 1.00, green: 0.45, blue: 0.45)
    static let warning = Color(red: 1.00, green: 0.79, blue: 0.42)

    static func color(for kind: StatusKind) -> Color {
        switch kind {
        case .ok: return charge
        case .charging: return adapter
        case .drain: return discharge
        case .isolated: return discharge
        case .battery: return discharge
        case .warning: return warning
        case .error: return danger
        }
    }

    static func symbol(for kind: StatusKind) -> String {
        switch kind {
        case .ok: return "checkmark.circle"
        case .charging: return "bolt"
        case .drain: return "arrow.down.circle"
        case .isolated: return "powerplug"
        case .battery: return "battery.50percent"
        case .warning: return "exclamationmark.triangle"
        case .error: return "xmark.octagon"
        }
    }
}

// Native frosted window backing.
struct VisualEffectView: NSViewRepresentable {
    var material: NSVisualEffectView.Material = .hudWindow
    var blendingMode: NSVisualEffectView.BlendingMode = .behindWindow

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        view.isEmphasized = false
        return view
    }

    func updateNSView(_ view: NSVisualEffectView, context: Context) {
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
    }
}

struct FrostedBackground: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        ZStack {
            VisualEffectView(
                material: theme == .liquid ? .underWindowBackground : .hudWindow,
                blendingMode: .behindWindow
            )
            .ignoresSafeArea()
            FlowTheme.backgroundTint
                .opacity(theme == .liquid ? 0.18 : 0.34)
                .ignoresSafeArea()
        }
    }
}

struct WindowConfigurator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        NSView(frame: .zero)
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.isOpaque = false
            window.backgroundColor = .clear
            window.titlebarAppearsTransparent = true
        }
    }
}

struct CardBackground: ViewModifier {
    @Environment(\.appTheme) private var theme
    var radius: CGFloat = 14
    var highlighted: Bool = false

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), theme == .liquid {
            content
                .glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(Color.white.opacity(highlighted ? 0.072 : 0.045))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .strokeBorder(Color.white.opacity(highlighted ? 0.15 : 0.085), lineWidth: 1)
                )
        }
    }
}

extension View {
    func flowCard(radius: CGFloat = 14, highlighted: Bool = false) -> some View {
        modifier(CardBackground(radius: radius, highlighted: highlighted))
    }
}

struct SectionLabel: View {
    let title: String
    var detail: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 7) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(FlowTheme.textPrimary)
            if let detail {
                Text(detail)
                    .font(.system(size: 10.5, weight: .regular))
                    .foregroundStyle(FlowTheme.textTertiary)
            }
            Spacer(minLength: 0)
        }
    }
}

struct PillBadge: View {
    let text: String
    var color: Color = FlowTheme.textSecondary
    var filled: Bool = false

    var body: some View {
        Text(text)
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(filled ? Color.black.opacity(0.82) : color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3.5)
            .background(Capsule().fill(filled ? color.opacity(0.90) : color.opacity(0.12)))
            .overlay(Capsule().strokeBorder(color.opacity(filled ? 0 : 0.26), lineWidth: 0.8))
    }
}

func formatWatts(_ value: Double?, signed: Bool = false) -> String {
    guard let value, value.isFinite else { return "—" }
    if signed {
        return String(format: "%+.2f W", value)
    }
    return String(format: "%.2f W", value)
}

func formatSigned(_ value: Double, digits: Int = 2, unit: String) -> String {
    String(format: "%+.\(digits)f %@", value, unit)
}
