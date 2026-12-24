import Foundation
import Darwin
import MachargeCore

/// Headless diagnostic used to verify the exact core library on hardware without opening a window.
/// Run: MacPowerFlow --self-test [seconds]
enum SelfTest {
    /// End-to-end controller exercise: requires the root helper to be installed.
    static func runIsolationExercise() -> Int32 {
        let controller = PowerController()
        let native = NativeChargeLimit()
        let original = native.status()
        var latest = PowerSnapshot()
        var updates = 0
        controller.start { snapshot in
            latest = snapshot
            updates += 1
        }

        func pump(_ seconds: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(seconds))
        }

        func line(_ label: String) {
            let sample = latest.sample
            print(String(format: "%@: isolation=%@ mcl=%@/%d helper=reachable:%@ holding:%@ chie=%@ adapter=%.2f W battery=%+.2f W state=%@",
                         label,
                         latest.isolationActive ? "true" : "false",
                         latest.mcl.enabled ? "on" : "off",
                         latest.mcl.limit,
                         latest.helper.reachable ? "true" : "false",
                         latest.helper.holding ? "true" : "false",
                         sample.chieRaw.map { String(format: "0x%02X", $0) } ?? "nil",
                         sample.adapterPower ?? 0,
                         sample.batteryPower ?? 0,
                         sample.state.rawValue))
        }

        print("MacPowerFlow isolation controller exercise")
        print("original MCL: enabled=\(original.enabled) limit=\(original.limit)")
        pump(2.5)
        print("telemetry updates: \(updates)")
        line("baseline")
        guard latest.helper.reachable else {
            print("FAIL: helper is not reachable")
            return 1
        }
        guard original.supported, original.enabled else {
            print("SKIP: this exercise expects an enabled native limit so it can verify disable/restore")
            return 2
        }

        controller.setAdapterIsolation(true)
        pump(7.5)
        line("after HOLD")
        let holdOK = latest.isolationActive && latest.helper.holding && latest.mcl.enabled == false
            && (latest.sample.chieRaw == 0x08) && (latest.sample.adapterPower ?? 99) < 1.0
            && (latest.sample.batteryPower ?? 0) < -0.25
        print("hold check: \(holdOK ? "PASS" : "FAIL")")

        controller.setAdapterIsolation(false)
        pump(4.5)
        line("after RELEASE")
        let releaseOK = !latest.isolationActive && latest.mcl.enabled && latest.mcl.limit == original.limit
            && latest.sample.chieRaw == 0x00 && (latest.sample.adapterPower ?? 0) > 1.0
        print("release/restore check: \(releaseOK ? "PASS" : "FAIL")")

        controller.shutdownSynchronously()
        if original.enabled {
            try? native.setLimit(original.limit)
        }
        let final = native.status()
        print("restored original MCL: enabled=\(final.enabled) limit=\(final.limit)")
        return holdOK && releaseOK ? 0 : 1
    }

    /// Exercises the averaged 1–5 W hybrid charge controller on hardware.
    static func runHybridExercise(targetWatts: Double, seconds: Double) -> Int32 {
        let controller = PowerController()
        let native = NativeChargeLimit()
        let original = native.status()
        var latest = PowerSnapshot()
        controller.start { snapshot in
            latest = snapshot
        }

        func pump(_ interval: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
        }

        print("MacPowerFlow hybrid capped-pulse exercise: target \(targetWatts) W, duration \(Int(seconds)) s")
        print("original MCL: enabled=\(original.enabled) limit=\(original.limit)")
        pump(2.5)
        guard latest.sample.adapterAttachedSMC else {
            print("FAIL: adapter not attached")
            return 1
        }
        print("baseline: soc=\(latest.sample.soc)% mcl=\(latest.mcl.enabled ? "on" : "off")/\(latest.mcl.limit) battery=\(String(format: "%+.2f", latest.sample.batteryPower ?? 0)) W")

        controller.setHybrid(enabled: true, targetWatts: targetWatts)
        pump(1.5)
        print("hybrid enabled=\(latest.hybrid.enabled) phase=\(latest.hybrid.phase.rawValue) error=\(latest.lastError ?? "nil")")
        guard latest.hybrid.enabled else {
            controller.shutdownSynchronously()
            if original.enabled { try? native.setLimit(original.limit) } else { try? native.disable() }
            return 2
        }

        // Warm-up: let the controller settle and establish its first pulse/hold cycle.
        pump(5.0)
        let steps = max(6, Int(seconds))
        let tick = 0.1
        let totalTicks = steps * 10
        let meter = TelemetryReader()
        var totalTime = 0.0
        var weightedEnergy = 0.0
        var chargeTime = 0.0
        var holdTime = 0.0
        var peak = 0.0
        var minimum = 0.0
        var nextPrintAt = 5.0
        for step in 0..<totalTicks {
            pump(tick)
            let battery = meter.readBatteryPowerNow() ?? 0
            weightedEnergy += battery * tick
            totalTime += tick
            peak = max(peak, battery)
            minimum = min(minimum, battery)
            if latest.hybrid.phase == .charging { chargeTime += tick } else { holdTime += tick }
            if totalTime >= nextPrintAt || step == totalTicks - 1 {
                nextPrintAt += 5.0
                print(String(format: "t=%4.1fs phase=%-8@ soc=%d%% limit=%d batt=%+.2f W adapter=%.2f W avg=%.2f W peak=%.2f W pulses=%d",
                             totalTime,
                             latest.hybrid.phase.rawValue as NSString,
                             latest.sample.soc,
                             latest.mcl.limit,
                             battery,
                             latest.sample.adapterPower ?? 0,
                             weightedEnergy / max(0.1, totalTime),
                             peak,
                             latest.hybrid.pulses))
            }
        }
        let average = weightedEnergy / max(0.1, totalTime)
        let maxDeviation = peak - targetWatts
        print(String(format: "RESULT: target=%.2f W measuredAverage=%.2f W min=%.2f max=%.2f maxDeviationFromTarget=%.2f W chargeSeconds=%.1f holdSeconds=%.1f pulses=%d controllerAvg=%@ controllerPeak=%@",
                     targetWatts,
                     average,
                     minimum,
                     peak,
                     maxDeviation,
                     chargeTime,
                     holdTime,
                     latest.hybrid.pulses,
                     latest.hybrid.measuredAverageWatts.map { String(format: "%.2f W", $0) } ?? "nil",
                     latest.hybrid.measuredPeakWatts.map { String(format: "%.2f W", $0) } ?? "nil"))

        controller.setHybrid(enabled: false, targetWatts: targetWatts)
        pump(2.5)
        print("stopped: hybrid=\(latest.hybrid.enabled) phase=\(latest.hybrid.phase.rawValue) mcl=\(latest.mcl.enabled ? "on" : "off")/\(latest.mcl.limit) soc=\(latest.sample.soc)% error=\(latest.lastError ?? "nil")")

        controller.shutdownSynchronously()
        if original.enabled {
            try? native.setLimit(original.limit)
        } else {
            try? native.disable()
        }
        let final = native.status()
        print("restored original MCL: enabled=\(final.enabled) limit=\(final.limit)")
        return abs(average - targetWatts) <= max(0.75, targetWatts * 0.2) && peak <= 15.5 ? 0 : 1
    }

    /// Exercises battery isolation: hold at current SoC on adapter, then restore prior MCL.
    static func runBatteryIsolationExercise() -> Int32 {
        let controller = PowerController()
        let native = NativeChargeLimit()
        let original = native.status()
        var latest = PowerSnapshot()
        controller.start { snapshot in
            latest = snapshot
        }

        func pump(_ interval: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
        }

        print("MacPowerFlow battery isolation exercise")
        print("original MCL: enabled=\(original.enabled) limit=\(original.limit)")
        pump(2.5)
        print(String(format: "baseline: soc=%d%% mcl=%@/%d battery=%+.2f W adapter=%.2f W state=%@",
                     latest.sample.soc,
                     latest.mcl.enabled ? "on" : "off",
                     latest.mcl.limit,
                     latest.sample.batteryPower ?? 0,
                     latest.sample.adapterPower ?? 0,
                     latest.sample.state.rawValue))
        guard latest.sample.adapterAttachedSMC else {
            print("FAIL: adapter not attached")
            controller.shutdownSynchronously()
            return 1
        }

        controller.setBatteryIsolation(true)
        pump(5.0)
        let batteryAfter = latest.sample.batteryPower ?? 0
        let adapterAfter = latest.sample.adapterPower ?? 0
        print(String(format: "after enable: active=%@ mcl=%@/%d soc=%d%% battery=%+.2f W adapter=%.2f W error=%@",
                     latest.batteryIsolationActive ? "true" : "false",
                     latest.mcl.enabled ? "on" : "off",
                     latest.mcl.limit,
                     latest.sample.soc,
                     batteryAfter,
                     adapterAfter,
                     latest.lastError ?? "nil"))
        let holdOK = latest.batteryIsolationActive
            && latest.mcl.enabled
            && latest.mcl.limit == latest.sample.soc
            && batteryAfter > -0.6 && batteryAfter < 0.6
            && adapterAfter > 1.0
        print("isolation check: \(holdOK ? "PASS" : "FAIL")")

        controller.setBatteryIsolation(false)
        pump(3.0)
        let restored = latest.mcl
        let restoreOK: Bool
        if original.enabled {
            restoreOK = restored.enabled && restored.limit == original.limit
        } else {
            restoreOK = !restored.enabled
        }
        print(String(format: "after disable: active=%@ mcl=%@/%d battery=%+.2f W restored=%@ error=%@",
                     latest.batteryIsolationActive ? "true" : "false",
                     restored.enabled ? "on" : "off",
                     restored.limit,
                     latest.sample.batteryPower ?? 0,
                     restoreOK ? "PASS" : "FAIL",
                     latest.lastError ?? "nil"))

        controller.shutdownSynchronously()
        if original.enabled {
            try? native.setLimit(original.limit)
        } else {
            try? native.disable()
        }
        let final = native.status()
        print("restored original MCL: enabled=\(final.enabled) limit=\(final.limit)")
        print("RESULT: \(holdOK && restoreOK ? "PASS" : "FAIL")")
        return holdOK && restoreOK ? 0 : 1
    }

    /// Exercises the lid-closed low-power awake path through the installed root helper.
    static func runLidAwakeExercise() -> Int32 {
        let controller = PowerController()
        var latest = PowerSnapshot()
        controller.start(lidAwakeEnabled: true) { snapshot in
            latest = snapshot
        }

        func pump(_ interval: TimeInterval) {
            RunLoop.current.run(until: Date().addingTimeInterval(interval))
        }

        print("MacPowerFlow lid-awake exercise")
        pump(4.0)
        let enabledState = latest.lidAwake
        print("enabled: enabled=\(enabledState.enabled) active=\(enabledState.active) lidClosed=\(enabledState.lidClosed) sleepDisabled=\(enabledState.sleepDisabled) helperCapable=\(enabledState.helperCapable) helperReachable=\(latest.helper.reachable) sleepHeld=\(latest.helper.sleepHeld) error=\(enabledState.error ?? "nil")")
        controller.setLidAwake(enabled: false)
        pump(3.0)
        let disabledState = latest.lidAwake
        print("disabled: enabled=\(disabledState.enabled) active=\(disabledState.active) lidClosed=\(disabledState.lidClosed) sleepDisabled=\(disabledState.sleepDisabled) helperCapable=\(disabledState.helperCapable) sleepHeld=\(latest.helper.sleepHeld) error=\(disabledState.error ?? "nil")")
        controller.shutdownSynchronously()
        let ok = enabledState.enabled && enabledState.helperCapable && enabledState.active && enabledState.sleepDisabled
        print("RESULT: \(ok ? "PASS" : "FAIL")")
        return ok ? 0 : 1
    }

    static func run() -> Int32 {
        let arguments = CommandLine.arguments
        var seconds = 1
        if let index = arguments.firstIndex(of: "--self-test"), index + 1 < arguments.count, let value = Int(arguments[index + 1]) {
            seconds = max(1, min(value, 30))
        }

        let device = DeviceInfo.current()
        print("MacPowerFlow self-test")
        print("device: \(device.summary) architecture=\(device.architecture)")

        let reader = TelemetryReader()
        let native = NativeChargeLimit()
        let helper = HelperClient()

        for index in 0..<seconds {
            let sample = reader.read()
            let mcl = native.status()
            let helperState = helper.status()
            print("--- sample \(index + 1)/\(seconds) ---")
            print(String(format: "adapter: %.3f W  %.3f V  %.3f A  attachedSMC=%@  contract=%@",
                         sample.adapterPower ?? 0,
                         sample.adapterVoltage ?? 0,
                         sample.adapterCurrent ?? 0,
                         sample.adapterAttachedSMC ? "true" : "false",
                         sample.adapterInfo.contractSummary))
            print(String(format: "battery: %+.3f W  %.3f V  %+.3f A  %.1f C  soc=%d  charging=%@  state=%@",
                         sample.batteryPower ?? 0,
                         sample.batteryVoltage ?? 0,
                         sample.batteryCurrent ?? 0,
                         sample.batteryTemperature ?? 0,
                         sample.soc,
                         sample.isCharging ? "true" : "false",
                         sample.state.rawValue))
            print(String(format: "system(derived): %.3f W   pstr(raw): %.3f W   ncr=0x%08X  extConnected=%@  chie=%@",
                         sample.systemPower ?? 0,
                         sample.pstrRaw ?? 0,
                         sample.notChargingReason,
                         sample.externalConnected ? "true" : "false",
                         sample.chieRaw.map { String(format: "0x%02X", $0) } ?? "nil"))
            print("power source (IOPS): \(sample.publicPowerSource)")
            let presentKeys = sample.smcKeyPresence.filter { $0.value }.keys.sorted().joined(separator: ",")
            let absentKeys = sample.smcKeyPresence.filter { !$0.value }.keys.sorted().joined(separator: ",")
            print("SMC present: \(presentKeys)")
            print("SMC no value: \(absentKeys)")
            if !sample.notes.isEmpty {
                print("notes: \(sample.notes.joined(separator: " | "))")
            }
            print(String(format: "MCL: supported=%@ enabled=%@ limit=%d optimized=%@ available=%@ error=%@",
                         mcl.supported ? "true" : "false",
                         mcl.enabled ? "true" : "false",
                         mcl.limit,
                         mcl.optimizedEnabled ? "true" : "false",
                         mcl.availableLimits.map(String.init).joined(separator: ","),
                         mcl.error ?? "nil"))
            print("helper: installedOnDisk=\(helper.isInstalledOnDisk) reachable=\(helperState.reachable) holding=\(helperState.holding) chie=\(helperState.chieInhibited) acw=\(helperState.acw) lease=\(helperState.remainingLease) error=\(helperState.error ?? "nil")")
            if index + 1 < seconds {
                Thread.sleep(forTimeInterval: 1.0)
            }
        }
        if arguments.contains("--exercise-mcl-same") {
            let current = native.status()
            if current.supported, current.enabled, (80...100).contains(current.limit) {
                do {
                    try native.setLimit(current.limit)
                    let after = native.status()
                    print("MCL write check: re-applied current limit \(current.limit)% -> enabled=\(after.enabled) limit=\(after.limit)")
                } catch {
                    print("MCL write check FAILED: \(error.localizedDescription)")
                    return 1
                }
            } else {
                print("MCL write check skipped: no enabled limit")
            }
        }
        return 0
    }
}
