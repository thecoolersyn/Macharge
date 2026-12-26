import Foundation
import Combine
import Darwin
import MachargeCore

struct DeviceInfo: Equatable {
    var model: String
    var chip: String
    var architecture: String
    var osVersion: String
    var osBuild: String
    var sdk: String

    static func current() -> DeviceInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let build = sysctlString("kern.osversion") ?? ""
        return DeviceInfo(
            model: sysctlString("hw.model") ?? "Mac",
            chip: sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon",
            architecture: sysctlString("hw.machine") ?? "arm64",
            osVersion: "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",
            osBuild: build,
            sdk: "macOS 27 SDK"
        )
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    var summary: String {
        "\(model) · \(chip) · macOS \(osVersion) (\(osBuild))"
    }
}

enum HelperInstallError: Error, LocalizedError {
    case missingResources
    case cancelled
    case failed(String)

    var errorDescription: String? {
        switch self {
        case .missingResources:
            return "Helper resources are missing. Run the bundled MacPowerFlow.app from build/."
        case .cancelled:
            return "Administrator approval was cancelled."
        case .failed(let message):
            return message
        }
    }
}

enum SavedKeys {
    static let selectedTab = "selectedTab"
    static let preferredChargeLimit = "preferredChargeLimit"
    static let hybridTarget = "hybridTargetWatts"
    static let chargeMode = "savedChargeMode"
    static let beforeBatteryIsolation = "savedChargeModeBeforeBatteryIsolation"
    static let beforeAdapterIsolation = "savedChargeModeBeforeAdapterIsolation"
    static let fanPreset = "savedFanPreset"
    static let fanCustomRPM = "savedFanCustomRPM"
}

private enum SavedChargeMode: String {
    case automatic
    case nativeLimit
    case hybrid
    case batteryIsolation
    case adapterIsolation
}

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot = PowerSnapshot()
    @Published private(set) var history: [PowerSample] = []
    @Published var preferredLimit: Int = {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: SavedKeys.preferredChargeLimit) != nil else { return 85 }
        return min(100, max(80, defaults.integer(forKey: SavedKeys.preferredChargeLimit)))
    }() {
        didSet {
            UserDefaults.standard.set(preferredLimit, forKey: SavedKeys.preferredChargeLimit)
        }
    }
    @Published var hybridTarget: Double = {
        let defaults = UserDefaults.standard
        guard defaults.object(forKey: SavedKeys.hybridTarget) != nil else { return 5 }
        return min(5, max(1, defaults.double(forKey: SavedKeys.hybridTarget)))
    }() {
        didSet {
            UserDefaults.standard.set(hybridTarget, forKey: SavedKeys.hybridTarget)
        }
    }
    @Published var fanCustomRPM: Double = UserDefaults.standard.double(forKey: SavedKeys.fanCustomRPM) {
        didSet {
            if fanCustomRPM > 0 {
                UserDefaults.standard.set(fanCustomRPM, forKey: SavedKeys.fanCustomRPM)
            }
        }
    }
    @Published var lidAwakeEnabled: Bool = {
        let defaults = UserDefaults.standard
        if defaults.object(forKey: "lidAwakeEnabled") == nil { return true }
        return defaults.bool(forKey: "lidAwakeEnabled")
    }() {
        didSet {
            UserDefaults.standard.set(lidAwakeEnabled, forKey: "lidAwakeEnabled")
            if didStart {
                controller.setLidAwake(enabled: lidAwakeEnabled)
            }
        }
    }
    @Published var theme: AppTheme = {
        if let raw = UserDefaults.standard.string(forKey: "appTheme"),
           let theme = AppTheme(rawValue: raw) {
            return theme
        }
        return .frosted
    }() {
        didSet {
            UserDefaults.standard.set(theme.rawValue, forKey: "appTheme")
        }
    }
    @Published var minimizeToTray: Bool = UserDefaults.standard.bool(forKey: "minimizeToTray") {
        didSet {
            UserDefaults.standard.set(minimizeToTray, forKey: "minimizeToTray")
            NotificationCenter.default.post(name: .minimizeToTrayChanged, object: nil)
        }
    }
    @Published var launchAtLogin: Bool = LoginItemManager.isEnabled
    @Published var loginItemError: String?
    @Published private(set) var helperBusy = false
    @Published var notice: String?
    let device = DeviceInfo.current()

    private let controller = PowerController()
    private var didStart = false
    private var didRestoreSavedState = false
    private var didRestoreFanPreset = false
    private let historyLimit = 120

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        if savedFanPreset == .auto { didRestoreFanPreset = true }
        controller.start(lidAwakeEnabled: lidAwakeEnabled) { [weak self] snapshot in
            self?.receive(snapshot)
        }
        controller.setHybridTarget(hybridTarget)
    }

    private var savedChargeMode: SavedChargeMode {
        get { SavedChargeMode(rawValue: UserDefaults.standard.string(forKey: SavedKeys.chargeMode) ?? "") ?? .automatic }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: SavedKeys.chargeMode) }
    }

    private var savedFanPreset: FanPreset {
        get { FanPreset(rawValue: UserDefaults.standard.string(forKey: SavedKeys.fanPreset) ?? "") ?? .auto }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: SavedKeys.fanPreset) }
    }

    private func receive(_ snapshot: PowerSnapshot) {
        self.snapshot = snapshot
        if !didRestoreSavedState {
            didRestoreSavedState = true
            restoreSavedChargeMode(with: snapshot)
        }
        if didRestoreSavedState,
           savedChargeMode == .nativeLimit,
           snapshot.mcl.enabled,
           (80...100).contains(snapshot.mcl.limit),
           preferredLimit != snapshot.mcl.limit {
            preferredLimit = snapshot.mcl.limit
        }
        restoreSavedFanPresetIfNeeded(with: snapshot)
        if let last = history.last {
            if snapshot.sample.timestamp.timeIntervalSince(last.timestamp) >= 0.5 {
                history.append(snapshot.sample)
                if history.count > historyLimit {
                    history.removeFirst(history.count - historyLimit)
                }
            }
        } else {
            history.append(snapshot.sample)
        }
    }

    /// Re-applies the saved charge/battery mode once after launch. The controller
    /// still validates conditions (adapter attached, SoC range, helper availability)
    /// and reports any error through the normal banner.
    private func restoreSavedChargeMode(with snapshot: PowerSnapshot) {
        switch savedChargeMode {
        case .automatic:
            break
        case .nativeLimit:
            if !(snapshot.mcl.enabled && snapshot.mcl.limit == preferredLimit) {
                controller.applyChargeLimit(enabled: true, limit: preferredLimit)
            }
        case .hybrid:
            if !snapshot.hybrid.enabled {
                controller.setHybrid(enabled: true, targetWatts: hybridTarget)
            }
        case .batteryIsolation:
            if !snapshot.batteryIsolationActive {
                controller.setBatteryIsolation(true)
            }
        case .adapterIsolation:
            if !snapshot.isolationActive {
                controller.setAdapterIsolation(true)
            }
        }
    }

    private func restoreSavedFanPresetIfNeeded(with snapshot: PowerSnapshot) {
        guard !didRestoreFanPreset else { return }
        let preset = savedFanPreset
        guard preset != .auto else {
            didRestoreFanPreset = true
            return
        }
        guard snapshot.helper.reachable,
              snapshot.helper.fanCapable,
              !snapshot.sample.fans.isEmpty else { return }
        didRestoreFanPreset = true
        if preset == .custom, fanCustomRPM > 0 {
            controller.setFanCustomRPM(fanCustomRPM)
        } else {
            controller.setFanPreset(preset)
        }
    }

    // MARK: - Controls

    func setMCLEnabled(_ enabled: Bool) {
        savedChargeMode = enabled ? .nativeLimit : .automatic
        controller.applyChargeLimit(enabled: enabled, limit: preferredLimit)
    }

    func setChargeLimit(_ limit: Int) {
        preferredLimit = limit
        savedChargeMode = .nativeLimit
        controller.applyChargeLimit(enabled: true, limit: limit)
    }

    func setHybridEnabled(_ enabled: Bool) {
        if enabled {
            // Exclusive mode: switching to hybrid turns off the other active mode.
            if snapshot.isolationActive {
                controller.setAdapterIsolation(false)
            }
            if snapshot.batteryIsolationActive || snapshot.batteryIsolationArmed {
                controller.setBatteryIsolation(false)
            }
            savedChargeMode = .hybrid
        } else if savedChargeMode == .hybrid {
            savedChargeMode = .nativeLimit
        }
        controller.setHybrid(enabled: enabled, targetWatts: hybridTarget)
    }

    func setHybridTarget(_ watts: Double) {
        hybridTarget = min(max(watts, 1), 5)
        controller.setHybridTarget(hybridTarget)
    }

    func setLidAwakeEnabled(_ enabled: Bool) {
        lidAwakeEnabled = enabled
    }

    func setFanPreset(_ preset: FanPreset) {
        savedFanPreset = preset
        didRestoreFanPreset = true
        controller.setFanPreset(preset)
    }

    func setFanCustomRPM(_ rpm: Double) {
        fanCustomRPM = rpm
        savedFanPreset = .custom
        didRestoreFanPreset = true
        controller.setFanCustomRPM(rpm)
    }

    func reassertFanControl() {
        controller.refreshFanHold()
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        do {
            try LoginItemManager.setEnabled(enabled)
            launchAtLogin = LoginItemManager.isEnabled
            loginItemError = nil
        } catch {
            launchAtLogin = LoginItemManager.isEnabled
            loginItemError = error.localizedDescription
        }
    }

    func setAdapterIsolation(_ enabled: Bool) {
        if enabled {
            if savedChargeMode != .adapterIsolation {
                var previous = savedChargeMode
                if previous == .batteryIsolation {
                    let raw = UserDefaults.standard.string(forKey: SavedKeys.beforeBatteryIsolation) ?? ""
                    previous = SavedChargeMode(rawValue: raw) ?? .automatic
                } else if previous == .hybrid {
                    let soc = snapshot.sample.soc
                    if (80...100).contains(soc) {
                        preferredLimit = soc
                    }
                    previous = .nativeLimit
                }
                if previous != .automatic {
                    UserDefaults.standard.set(previous.rawValue, forKey: SavedKeys.beforeAdapterIsolation)
                } else {
                    UserDefaults.standard.removeObject(forKey: SavedKeys.beforeAdapterIsolation)
                }
                savedChargeMode = .adapterIsolation
            }
        } else if savedChargeMode == .adapterIsolation {
            let raw = UserDefaults.standard.string(forKey: SavedKeys.beforeAdapterIsolation) ?? ""
            let previous = SavedChargeMode(rawValue: raw) ?? .automatic
            savedChargeMode = (previous == .adapterIsolation || previous == .batteryIsolation) ? .automatic : previous
            UserDefaults.standard.removeObject(forKey: SavedKeys.beforeAdapterIsolation)
        }
        controller.setAdapterIsolation(enabled)
    }

    func setBatteryIsolation(_ enabled: Bool) {
        if enabled {
            let snap = snapshot
            // Exclusive mode: switching to battery isolation turns off the other active mode.
            if snap.isolationActive {
                controller.setAdapterIsolation(false)
            }
            if snap.hybrid.enabled {
                controller.setHybrid(enabled: false, targetWatts: hybridTarget)
            }
            if savedChargeMode != .batteryIsolation {
                var previous = savedChargeMode
                if previous == .adapterIsolation {
                    if let saved = snap.savedMCL, saved.enabled, (80...100).contains(saved.limit) {
                        preferredLimit = saved.limit
                        previous = .nativeLimit
                    } else {
                        previous = .automatic
                    }
                } else if previous == .hybrid {
                    let soc = snap.sample.soc
                    if (80...100).contains(soc) {
                        preferredLimit = soc
                    }
                    previous = .nativeLimit
                }
                if previous != .automatic {
                    UserDefaults.standard.set(previous.rawValue, forKey: SavedKeys.beforeBatteryIsolation)
                } else {
                    UserDefaults.standard.removeObject(forKey: SavedKeys.beforeBatteryIsolation)
                }
                savedChargeMode = .batteryIsolation
            }
        } else if savedChargeMode == .batteryIsolation {
            let raw = UserDefaults.standard.string(forKey: SavedKeys.beforeBatteryIsolation) ?? ""
            let previous = SavedChargeMode(rawValue: raw) ?? .automatic
            savedChargeMode = (previous == .batteryIsolation || previous == .adapterIsolation) ? .automatic : previous
            UserDefaults.standard.removeObject(forKey: SavedKeys.beforeBatteryIsolation)
        }
        controller.setBatteryIsolation(enabled)
    }

    func restoreAutomatic() {
        savedChargeMode = .automatic
        savedFanPreset = .auto
        didRestoreFanPreset = true
        UserDefaults.standard.removeObject(forKey: SavedKeys.beforeBatteryIsolation)
        UserDefaults.standard.removeObject(forKey: SavedKeys.beforeAdapterIsolation)
        controller.restoreAutomatic()
    }

    func emergencyReset() {
        savedChargeMode = .automatic
        savedFanPreset = .auto
        didRestoreFanPreset = true
        UserDefaults.standard.removeObject(forKey: SavedKeys.beforeBatteryIsolation)
        UserDefaults.standard.removeObject(forKey: SavedKeys.beforeAdapterIsolation)
        controller.emergencyReset()
    }

    func dismissError() {
        controller.dismissError()
        notice = nil
    }

    func shutdown() {
        controller.shutdownSynchronously()
    }

    // MARK: - Helper installation

    func installHelper() {
        runHelperScript(action: "install")
    }

    func uninstallHelper() {
        runHelperScript(action: "uninstall")
    }

    private func runHelperScript(action: String) {
        guard !helperBusy else { return }
        guard let scriptURL = Bundle.main.url(forResource: "helper", withExtension: "sh") else {
            notice = HelperInstallError.missingResources.localizedDescription
            return
        }
        guard action == "uninstall" || Bundle.main.url(forResource: "macharge-helper", withExtension: nil) != nil else {
            notice = HelperInstallError.missingResources.localizedDescription
            return
        }
        let helperPath = Bundle.main.url(forResource: "macharge-helper", withExtension: nil)?.path ?? ""
        helperBusy = true
        notice = nil

        let scriptPath = scriptURL.path
        let actionCopy = action
        let logPath = action == "install" ? "/tmp/macharge-helper-install.log" : "/tmp/macharge-helper-uninstall.log"
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            do {
                try Self.runPrivilegedScript(scriptPath: scriptPath, helperPath: helperPath, action: actionCopy, logPath: logPath)
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.helperBusy = false
                    self.notice = actionCopy == "install" ? "Root helper installed." : "Root helper removed."
                    self.controller.refreshHelperStatus()
                }
            } catch {
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.helperBusy = false
                    self.notice = error.localizedDescription
                }
            }
        }
    }

    private nonisolated static func runPrivilegedScript(scriptPath: String, helperPath: String, action: String, logPath: String) throws {
        let script: String
        if action == "install" {
            script = "do shell script \"/bin/bash \" & quoted form of \(appleScriptString(scriptPath)) & \" install \" & quoted form of \(appleScriptString(helperPath)) & \" >> \(logPath) 2>&1\" with administrator privileges"
        } else {
            script = "do shell script \"/bin/bash \" & quoted form of \(appleScriptString(scriptPath)) & \" uninstall >> \(logPath) 2>&1\" with administrator privileges"
        }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let errorPipe = Pipe()
        let outputPipe = Pipe()
        process.standardError = errorPipe
        process.standardOutput = outputPipe
        try process.run()
        process.waitUntilExit()
        let errorData = errorPipe.fileHandleForReading.readDataToEndOfFile()
        let outputData = outputPipe.fileHandleForReading.readDataToEndOfFile()
        let errorText = String(data: errorData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let outputText = String(data: outputData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard process.terminationStatus == 0 else {
            if errorText.localizedCaseInsensitiveContains("cancel") || errorText.contains("-128") {
                throw HelperInstallError.cancelled
            }
            let log = (try? String(contentsOfFile: logPath, encoding: .utf8))?.suffix(400) ?? ""
            let detail = [errorText, outputText, String(log)].filter { !$0.isEmpty }.joined(separator: " · ")
            throw HelperInstallError.failed(detail.isEmpty ? "Helper script failed" : detail)
        }
    }

    private nonisolated static func appleScriptString(_ value: String) -> String {
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
