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

@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var snapshot = PowerSnapshot()
    @Published private(set) var history: [PowerSample] = []
    @Published var preferredLimit: Int = 85
    @Published var hybridTarget: Double = 5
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
    private let historyLimit = 120

    func startIfNeeded() {
        guard !didStart else { return }
        didStart = true
        controller.start(lidAwakeEnabled: lidAwakeEnabled) { [weak self] snapshot in
            self?.receive(snapshot)
        }
    }

    private func receive(_ snapshot: PowerSnapshot) {
        self.snapshot = snapshot
        if snapshot.mcl.enabled, (80...95).contains(snapshot.mcl.limit) {
            preferredLimit = snapshot.mcl.limit
        }
        if abs(snapshot.hybrid.targetWatts - hybridTarget) > 0.01 {
            hybridTarget = snapshot.hybrid.targetWatts
        }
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

    // MARK: - Controls

    func setMCLEnabled(_ enabled: Bool) {
        controller.applyChargeLimit(enabled: enabled, limit: preferredLimit)
    }

    func setChargeLimit(_ limit: Int) {
        preferredLimit = limit
        controller.applyChargeLimit(enabled: true, limit: limit)
    }

    func setHybridEnabled(_ enabled: Bool) {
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
        controller.setFanPreset(preset)
    }

    func setFanCustomRPM(_ rpm: Double) {
        controller.setFanCustomRPM(rpm)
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
        controller.setAdapterIsolation(enabled)
    }

    func setBatteryIsolation(_ enabled: Bool) {
        controller.setBatteryIsolation(enabled)
    }

    func restoreAutomatic() {
        controller.restoreAutomatic()
    }

    func emergencyReset() {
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
