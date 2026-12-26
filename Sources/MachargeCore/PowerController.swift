import Foundation

/// Owns telemetry, the native charge-limit control, and the optional CHIE adapter lease.
/// All hardware-facing work runs on one serial utility queue; snapshots are delivered on main.
public final class PowerController {
    public static let helperLeaseSeconds = 12
    private static let pingEveryTicks = 2
    // Capped hybrid charge mode: each pulse is a single short native-limit step.
    // On this Mac the smallest reliable charging quantum is ~1 s at ~13 W peak;
    // pulses are spaced by measured energy so the average tracks 1–5 W.
    private static let hybridPulseSeconds = 1.0
    private static let hybridPostPulseSettleTimeoutSeconds = 4.0
    private static let hybridInitialSettleSeconds = 6.0
    private static let hybridInitialSettleThresholdWatts = 0.45
    private static let hybridPostPulseSettleThresholdWatts = 0.45
    private static let hybridWindowSeconds = 45.0
    private static let hybridTargetRange = 1.0...5.0
    private static let lidAwakeLeaseSeconds = 12
    private static let lidAwakeRenewTicks = 2
    private static let fanLeaseSeconds = 12
    private static let fanRenewTicks = 2

    private let queue = DispatchQueue(label: "com.macharge.power-controller", qos: .utility)
    private let telemetry = TelemetryReader()
    private let nativeLimit = NativeChargeLimit()
    private let helper = HelperClient()

    private var timer: DispatchSourceTimer?
    private var snapshotHandler: ((PowerSnapshot) -> Void)?

    private var mcl = MCLState()
    private var helperState = HelperState()
    private var sample = PowerSample()
    private var isolationActive = false
    private var savedMCL: MCLState?
    private var isolationStartedAt: Date?
    private var batteryIsolationActive = false
    private var batteryIsolationArmed = false
    private var lastBatteryIsolationRetryTick = -100
    private var batteryIsolationSavedMCL: MCLState?
    private var batteryIsolationSince: Date?
    private var hybrid = HybridState()
    private var hybridLastPulseStartedAt: Date?
    private var hybridLastPulseEnergyJ: Double?
    private var hybridPulseEnergyJ = 0.0
    private var hybridPulseStartedAt: Date?
    private var hybridSettledAt: Date?
    private var hybridInitialSettle = false
    private var hybridNextPulseAt: Date?
    private var hybridGeneration = 0
    private var hybridWindow: [(Date, Double)] = []
    private var hybridMonitorTimer: DispatchSourceTimer?
    private var monitorLastAt: Date?
    private var monitorLastBattery = 0.0
    private var lidAwakeEnabled = false
    private var lidAwakeHeld = false
    private var lastLidAwakeRenewTick = -100
    private var lidAwake = LidAwakeState()
    private var fanControl = FanControlState()
    private var lastFanRenewTick = -100
    private var lastError: String?
    private var lastAction = "Telemetry online"
    private var tickCount = 0
    private var lastPingTick = -100
    private var didInitialSync = false
    private var didModifyMCL = false
    private var stopped = false

    public init() {}

    // MARK: - Public API

    public func start(lidAwakeEnabled: Bool = false, onSnapshot: @escaping (PowerSnapshot) -> Void) {
        snapshotHandler = onSnapshot
        queue.async { [weak self] in
            self?.lidAwakeEnabled = lidAwakeEnabled
            self?.startOnQueue()
        }
    }

    public func stop() {
        queue.async { [weak self] in
            self?.shutdownOnQueue(publish: false)
        }
    }

    /// Blocks until the safe reset has been written. Used from applicationWillTerminate.
    public func shutdownSynchronously() {
        queue.sync {
            self.shutdownOnQueue(publish: false)
        }
    }

    public func refreshNow() {
        queue.async { [weak self] in
            self?.tick()
        }
    }

    public func dismissError() {
        queue.async { [weak self] in
            guard let self else { return }
            self.lastError = nil
            self.publish()
        }
    }

    public func applyChargeLimit(enabled: Bool, limit: Int) {
        queue.async { [weak self] in
            self?.applyChargeLimitOnQueue(enabled: enabled, limit: limit)
        }
    }

    /// Enables or stops the capped 1–5 W hybrid charge mode.
    public func setHybrid(enabled: Bool, targetWatts: Double) {
        queue.async { [weak self] in
            if enabled {
                self?.startHybridOnQueue(targetWatts: targetWatts)
            } else {
                self?.stopHybridOnQueue(reason: "Hybrid mode stopped; holding at current SoC")
            }
        }
    }

    /// Arms or stops the low-power lid-closed awake mode. While armed and on AC the
    /// helper holds the kernel SleepDisabled switch; it releases on unplug, quit,
    /// lease expiry or when turned off.
    public func setLidAwake(enabled: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            if self.lidAwakeEnabled != enabled {
                self.lidAwakeEnabled = enabled
                self.lastLidAwakeRenewTick = -100
                self.lastAction = enabled
                    ? "Lid-closed low-power awake enabled"
                    : "Lid-closed low-power awake disabled"
            }
            self.handleLidAwakeTickOnQueue()
            self.publish()
        }
    }

    /// Changes the hybrid battery-charge target (clamped to 1–5 W).
    public func setHybridTarget(_ targetWatts: Double) {
        queue.async { [weak self] in
            guard let self else { return }
            let clamped = min(max(targetWatts, Self.hybridTargetRange.lowerBound), Self.hybridTargetRange.upperBound)
            self.hybrid.targetWatts = clamped
            if self.hybrid.enabled {
                self.lastAction = String(format: "Hybrid target changed to %.1f W average to battery", clamped)
                if self.hybrid.phase == .hold {
                    self.scheduleNextHybridPulseOnQueue(now: Date())
                }
            }
            self.publish()
        }
    }

    public func setAdapterIsolation(_ enabled: Bool) {
        queue.async { [weak self] in
            if enabled {
                self?.beginIsolationOnQueue()
            } else {
                self?.endIsolationOnQueue(userInitiated: true)
            }
        }
    }

    /// Holds the adapter-fed Mac with the battery idle (native charge limit at current SoC).
    /// Apps draw from the adapter instead of discharging the battery. When armed, an
    /// unplug ends the active hold but keeps watching; reconnecting the adapter resumes
    /// isolation automatically at ≥80% SoC.
    public func setBatteryIsolation(_ enabled: Bool) {
        queue.async { [weak self] in
            guard let self else { return }
            self.batteryIsolationArmed = enabled
            self.lastBatteryIsolationRetryTick = -100
            if enabled {
                self.beginBatteryIsolationOnQueue()
            } else if self.batteryIsolationActive {
                self.endBatteryIsolationOnQueue(userInitiated: true)
            } else {
                self.lastError = nil
                self.lastAction = "Battery isolation off"
                self.publish()
            }
        }
    }

    /// Applies a fan preset (auto/silent/balanced/full) through the root helper lease.
    public func setFanPreset(_ preset: FanPreset) {
        queue.async { [weak self] in
            self?.applyFanPresetOnQueue(preset, customRPM: nil)
        }
    }

    public func setFanCustomRPM(_ rpm: Double) {
        queue.async { [weak self] in
            self?.applyFanPresetOnQueue(.custom, customRPM: rpm)
        }
    }

    /// Immediately reasserts the active fan target (used after quitting another fan utility).
    public func refreshFanHold() {
        queue.async { [weak self] in
            guard let self, self.fanControl.active, let target = self.fanControl.targetRPM else { return }
            self.sample = self.telemetry.read()
            self.helperState = self.helper.status()
            guard self.helperState.reachable, self.helperState.fanCapable else { return }
            do {
                let held = try self.helper.fanHold(rpm: target, leaseSeconds: Self.fanLeaseSeconds, force: true)
                self.helperState = held
                self.lastFanRenewTick = self.tickCount
                self.fanControl.error = nil
                self.lastAction = String(format: "Fan target %.0f RPM reasserted", target)
            } catch {
                self.fanControl.error = error.localizedDescription
            }
            self.publish()
        }
    }

    public func restoreAutomatic() {
        queue.async { [weak self] in
            self?.restoreAutomaticOnQueue(mode: .userRestore)
        }
    }

    public func emergencyReset() {
        queue.async { [weak self] in
            self?.restoreAutomaticOnQueue(mode: .emergency)
        }
    }

    public func refreshHelperStatus() {
        queue.async { [weak self] in
            guard let self else { return }
            self.helperState = self.helper.status()
            self.publish()
        }
    }

    // MARK: - Queue lifecycle

    private func startOnQueue() {
        guard timer == nil, !stopped else { return }
        tick() // initial read, safe sync, first publish
        let source = DispatchSource.makeTimerSource(queue: queue)
        source.schedule(deadline: .now() + 1.0, repeating: 1.0, leeway: .milliseconds(100))
        source.setEventHandler { [weak self] in
            self?.tick()
        }
        source.resume()
        timer = source
    }

    private func shutdownOnQueue(publish: Bool) {
        if stopped { return }
        stopped = true
        timer?.cancel()
        timer = nil
        // Safe default on quit: reconnect adapter and, if this app changed charge management,
        // return to Apple automatic management. A pre-existing native limit is left untouched.
        if isolationActive {
            _ = try? helper.release()
            isolationActive = false
        }
        if lidAwakeHeld {
            _ = try? helper.sleepRelease()
            lidAwakeHeld = false
        }
        if fanControl.active {
            _ = try? helper.fanAuto()
            fanControl.active = false
            fanControl.preset = .auto
            fanControl.targetRPM = nil
        }
        lidAwake.active = false
        lidAwake.sleepDisabled = false
        hybridGeneration += 1
        stopHybridMonitor()
        hybrid.enabled = false
        hybrid.phase = .off
        hybrid.measuredAverageWatts = nil
        hybrid.measuredPeakWatts = nil
        hybridLastPulseStartedAt = nil
        hybridLastPulseEnergyJ = nil
        hybridPulseEnergyJ = 0
        hybridPulseStartedAt = nil
        hybridSettledAt = nil
        hybridInitialSettle = false
        hybridNextPulseAt = nil
        hybridWindow.removeAll()
        var restoredBatteryLimit = false
        batteryIsolationArmed = false
        if batteryIsolationActive {
            batteryIsolationActive = false
            if let saved = batteryIsolationSavedMCL {
                if saved.enabled, (80...100).contains(saved.limit) {
                    restoredBatteryLimit = (try? nativeLimit.setLimit(saved.limit)) != nil
                } else if !saved.enabled {
                    restoredBatteryLimit = (try? nativeLimit.disable()) != nil
                }
            }
            batteryIsolationSavedMCL = nil
            batteryIsolationSince = nil
        }
        if mcl.supported && didModifyMCL && !restoredBatteryLimit {
            _ = try? nativeLimit.disable()
        }
        mcl = nativeLimit.status()
        if publish { self.publish() }
    }

    private func tick() {
        guard !stopped else { return }
        tickCount += 1
        sample = telemetry.read()

        if !didInitialSync {
            didInitialSync = true
            mcl = nativeLimit.status()
            helperState = helper.status()
            // If a previous app instance died mid-hold, begin from the safe state.
            if helperState.reachable && helperState.holding {
                if let released = try? helper.release() {
                    helperState = released
                    lastAction = "Reconnected adapter from a previous helper lease"
                }
            }
        } else if tickCount % 3 == 0 {
            let refreshed = nativeLimit.status()
            if refreshed != mcl {
                if refreshed.error == nil && mcl.error == nil {
                    // External change (e.g. System Settings). Reflect it faithfully.
                    lastAction = refreshed.enabled
                        ? "Native charge limit changed externally to \(refreshed.limit)%"
                        : "Native charge limit disabled externally"
                    if hybrid.enabled {
                        stopHybridOnQueue(
                            reason: "Native limit changed externally — hybrid stopped",
                            holdAtCurrent: false)
                    }
                }
                mcl = refreshed
            }
        }

        if hybrid.enabled {
            handleHybridTickOnQueue()
        }

        if isolationActive {
            handleIsolationTick()
        } else if tickCount % 5 == 0 {
            helperState = helper.status()
        }

        if batteryIsolationActive {
            handleBatteryIsolationTickOnQueue()
        } else if batteryIsolationArmed,
                  !isolationActive,
                  !hybrid.enabled,
                  sample.adapterAttachedSMC,
                  sample.soc >= 80,
                  tickCount - lastBatteryIsolationRetryTick >= 5 {
            lastBatteryIsolationRetryTick = tickCount
            if mcl.supported {
                beginBatteryIsolationOnQueue()
            }
        }

        handleLidAwakeTickOnQueue()
        handleFanControlTickOnQueue()

        publish()
    }

    // MARK: - Capped hybrid charge mode (native MCL pulses)

    private func startHybridOnQueue(targetWatts: Double) {
        guard !isolationActive else {
            lastError = "Turn off adapter isolation before starting hybrid charge mode."
            publish()
            return
        }
        guard !batteryIsolationActive else {
            lastError = "Turn off battery isolation before starting hybrid charge mode."
            publish()
            return
        }
        batteryIsolationArmed = false
        let clamped = min(max(targetWatts, Self.hybridTargetRange.lowerBound), Self.hybridTargetRange.upperBound)
        sample = telemetry.read()
        mcl = nativeLimit.status()
        guard mcl.supported else {
            lastError = mcl.error ?? "Native Manual Charge Limit is not supported on this Mac."
            publish()
            return
        }
        guard sample.adapterAttachedSMC else {
            lastError = "Connect the AC adapter before starting hybrid charge mode."
            publish()
            return
        }
        guard sample.soc >= 80 else {
            lastError = "Hybrid mode needs at least 80% SoC: PowerUI's charge-limit API cannot hold a lower ceiling. Charge to 80% first."
            publish()
            return
        }
        guard sample.soc <= 98 else {
            lastError = "Hybrid mode stops at 99% SoC. Lower the charge slightly or use native hold."
            publish()
            return
        }

        do {
            // Establish a clean hold at the current SoC before the first capped pulse.
            try nativeLimit.setLimit(sample.soc)
            didModifyMCL = true
            mcl.enabled = true
            mcl.limit = sample.soc
        } catch {
            lastError = "Could not establish the hybrid hold ceiling: \(error.localizedDescription)"
            publish()
            return
        }

        let now = Date()
        hybrid = HybridState(
            enabled: true,
            targetWatts: clamped,
            measuredAverageWatts: nil,
            measuredPeakWatts: nil,
            windowSeconds: Int(Self.hybridWindowSeconds),
            phase: .settling,
            baseSoc: sample.soc,
            pulses: 0,
            note: "Waiting for battery current to settle at \(sample.soc)% before the first capped pulse"
        )
        hybridLastPulseStartedAt = nil
        hybridLastPulseEnergyJ = nil
        hybridPulseEnergyJ = 0
        hybridPulseStartedAt = nil
        hybridSettledAt = now
        hybridInitialSettle = true
        hybridNextPulseAt = nil
        hybridGeneration += 1
        hybridWindow.removeAll(keepingCapacity: true)
        lastError = nil
        lastAction = String(format: "Hybrid started: %.1f W average target using 1 s capped pulses", clamped)
        startHybridMonitor()
        publish()
    }

    private func beginHybridPulseOnQueue() {
        let soc = sample.soc
        guard soc >= 80, soc < 99 else {
            stopHybridOnQueue(
                reason: "Reached the 99% hybrid ceiling; holding at current SoC",
                holdAtCurrent: true,
                phase: .limitReached)
            return
        }
        let ceiling = min(99, soc + 1)
        let openStarted = Date()
        hybridGeneration += 1
        let generation = hybridGeneration
        hybridNextPulseAt = nil
        hybridPulseEnergyJ = 0
        do {
            try nativeLimit.setLimit(ceiling)
            didModifyMCL = true
            mcl.enabled = true
            mcl.limit = ceiling
            hybrid.phase = .charging
            hybrid.baseSoc = soc
            hybrid.pulses += 1
            hybridLastPulseStartedAt = openStarted
            hybridPulseStartedAt = openStarted
            hybridSettledAt = nil
            hybrid.note = "Capped pulse: native limit \(ceiling)% for \(String(format: "%.1f", Self.hybridPulseSeconds)) s"
            lastAction = "Hybrid capped pulse \(hybrid.pulses) started (native limit \(ceiling)%)"
            let elapsed = Date().timeIntervalSince(openStarted)
            let remaining = max(0, Self.hybridPulseSeconds - elapsed)
            queue.asyncAfter(deadline: .now() + remaining) { [weak self] in
                self?.closeHybridPulseOnQueue(generation: generation)
            }
        } catch {
            stopHybridOnQueue(
                reason: "Hybrid charge pulse failed; Apple automatic remains active",
                holdAtCurrent: false,
                error: error.localizedDescription,
                phase: .error)
        }
    }

    private func closeHybridPulseOnQueue(generation: Int) {
        guard hybrid.enabled, hybrid.phase == .charging, generation == hybridGeneration else { return }
        sample = telemetry.read()
        guard sample.adapterAttachedSMC else {
            stopHybridOnQueue(
                reason: "Adapter unplugged — hybrid stopped; holding at \(sample.soc)% on next plug-in",
                holdAtCurrent: true)
            publish()
            return
        }
        guard sample.soc >= 80 else {
            stopHybridOnQueue(
                reason: "Battery dropped below 80% (PowerUI limit floor) — hybrid stopped",
                holdAtCurrent: false,
                error: "SoC is below the 80% native-limit floor.",
                phase: .error)
            publish()
            return
        }
        if sample.soc >= 99 {
            stopHybridOnQueue(
                reason: "Reached the 99% hybrid ceiling; holding at 99%",
                holdAtCurrent: true,
                phase: .limitReached)
            publish()
            return
        }
        let soc = sample.soc
        do {
            try nativeLimit.setLimit(soc)
            didModifyMCL = true
            mcl.enabled = true
            mcl.limit = soc
            hybrid.phase = .settling
            hybrid.baseSoc = soc
            hybridPulseStartedAt = nil
            hybridSettledAt = Date()
            hybrid.note = "Pulse ended; settling at \(soc)%"
            lastAction = "Hybrid pulse ended; settling toward hold at \(soc)%"
            hybridGeneration += 1
        } catch {
            stopHybridOnQueue(
                reason: "Hybrid stop pulse failed — stopped",
                holdAtCurrent: false,
                error: error.localizedDescription,
                phase: .error)
        }
        publish()
    }

    private func completeHybridSettleOnQueue(generation: Int, initial: Bool) {
        guard hybrid.enabled, hybrid.phase == .settling, generation == hybridGeneration else { return }
        let now = Date()
        hybridGeneration += 1
        hybridInitialSettle = false
        hybridSettledAt = nil
        hybrid.baseSoc = sample.soc
        hybrid.phase = .hold
        hybrid.note = "Resting hold at \(sample.soc)%"
        lastAction = "Hybrid resting hold at \(sample.soc)%"
        if initial {
            hybridWindow.removeAll(keepingCapacity: true)
            hybrid.measuredAverageWatts = nil
            hybrid.measuredPeakWatts = nil
            hybridLastPulseEnergyJ = nil
            hybridPulseEnergyJ = 0
        } else {
            hybridLastPulseEnergyJ = max(0, hybridPulseEnergyJ)
        }
        scheduleNextHybridPulseOnQueue(now: now)
    }

    private func scheduleNextHybridPulseOnQueue(now: Date = Date()) {
        guard hybrid.enabled, hybrid.phase == .hold else { return }
        hybridGeneration += 1
        let generation = hybridGeneration
        hybridNextPulseAt = nil
        let target = max(Self.hybridTargetRange.lowerBound, hybrid.targetWatts)
        // Each pulse's measured energy pays for its own interval. A small
        // calibration factor compensates for the settle dead-time after each pulse.
        let controlTarget = target * 1.10
        let energy = hybridLastPulseEnergyJ ?? 14.0
        let period = max(0.5, energy / controlTarget)
        let nextAt = hybridLastPulseStartedAt?.addingTimeInterval(period) ?? now
        let wait = nextAt.timeIntervalSince(now)
        if wait <= 0 {
            beginHybridPulseOnQueue()
            return
        }
        hybridNextPulseAt = nextAt
        queue.asyncAfter(deadline: .now() + wait) { [weak self] in
            guard let self else { return }
            guard self.hybrid.enabled, self.hybrid.phase == .hold, self.hybridGeneration == generation else { return }
            self.beginHybridPulseOnQueue()
            self.publish()
        }
    }

    private func startHybridMonitor() {
        stopHybridMonitor()
        monitorLastAt = nil
        monitorLastBattery = 0
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 0.25, repeating: 0.25, leeway: .milliseconds(25))
        timer.setEventHandler { [weak self] in
            self?.sampleHybridWindowOnQueue()
        }
        timer.resume()
        hybridMonitorTimer = timer
    }

    private func stopHybridMonitor() {
        hybridMonitorTimer?.cancel()
        hybridMonitorTimer = nil
        monitorLastAt = nil
        monitorLastBattery = 0
    }

    private func sampleHybridWindowOnQueue() {
        guard hybrid.enabled else { return }
        let initialSettling = hybrid.phase == .settling && hybridInitialSettle
        guard let battery = telemetry.readBatteryPowerNow() else { return }
        let now = Date()
        if !initialSettling {
            if let lastAt = monitorLastAt {
                let step = now.timeIntervalSince(lastAt)
                if step > 0, step < 2 {
                    let energy = (monitorLastBattery + battery) * 0.5 * step
                    if hybrid.phase == .charging || (hybrid.phase == .settling && !hybridInitialSettle) {
                        hybridPulseEnergyJ += energy
                    }
                }
            }
            monitorLastAt = now
            monitorLastBattery = battery

            hybridWindow.append((now, battery))
            hybridWindow.removeAll { now.timeIntervalSince($0.0) > Self.hybridWindowSeconds }
            if hybridWindow.count >= 2, let first = hybridWindow.first, let last = hybridWindow.last {
                var energy = 0.0
                var elapsed = 0.0
                var peak = max(0.0, first.1)
                var previous = first
                for entry in hybridWindow.dropFirst() {
                    let step = entry.0.timeIntervalSince(previous.0)
                    if step > 0, step < 5 {
                        energy += (entry.1 + previous.1) * 0.5 * step
                        elapsed += step
                    }
                    previous = entry
                    if entry.1 > peak { peak = entry.1 }
                }
                if elapsed >= 3, last.0.timeIntervalSince(first.0) >= 3 {
                    hybrid.measuredAverageWatts = energy / elapsed
                }
                hybrid.measuredPeakWatts = peak
            }
        } else {
            monitorLastAt = now
            monitorLastBattery = battery
        }

        // Complete the post-pulse settle as soon as the current has decayed, or on timeout.
        if hybrid.phase == .settling, !hybridInitialSettle {
            let settledFor = hybridSettledAt.map { now.timeIntervalSince($0) } ?? 0
            if battery <= Self.hybridPostPulseSettleThresholdWatts || settledFor >= Self.hybridPostPulseSettleTimeoutSeconds {
                completeHybridSettleOnQueue(generation: hybridGeneration, initial: false)
            }
        }
    }

    private func stopHybridOnQueue(
        reason: String?,
        holdAtCurrent: Bool = true,
        error: String? = nil,
        phase: HybridPhase? = nil
    ) {
        guard hybrid.enabled || phase != nil else { return }
        hybridGeneration += 1
        stopHybridMonitor()
        var holdError: String?
        if hybrid.enabled {
            sample = telemetry.read()
        }
        if holdAtCurrent, mcl.supported, sample.adapterAttachedSMC, (80...99).contains(sample.soc) {
            if !(mcl.enabled && mcl.limit == sample.soc) {
                do {
                    try nativeLimit.setLimit(sample.soc)
                    didModifyMCL = true
                    mcl.enabled = true
                    mcl.limit = sample.soc
                } catch {
                    holdError = error.localizedDescription
                }
            }
        }
        hybrid.enabled = false
        hybrid.phase = phase ?? (error != nil ? .error : .off)
        hybrid.measuredAverageWatts = nil
        hybrid.measuredPeakWatts = nil
        hybrid.baseSoc = sample.soc
        hybrid.note = reason
        hybridLastPulseStartedAt = nil
        hybridLastPulseEnergyJ = nil
        hybridPulseEnergyJ = 0
        hybridPulseStartedAt = nil
        hybridSettledAt = nil
        hybridInitialSettle = false
        hybridNextPulseAt = nil
        hybridWindow.removeAll(keepingCapacity: true)

        if let error {
            lastError = [error, holdError.map { "hold ceiling: \($0)" }].compactMap { $0 }.joined(separator: " · ")
            lastAction = reason ?? "Hybrid stopped on error"
        } else if let holdError {
            lastError = "Hybrid stopped, but holding at \(sample.soc)% failed: \(holdError)"
            lastAction = reason ?? "Hybrid stopped"
        } else {
            if reason != nil { lastError = nil }
            lastAction = reason ?? "Hybrid stopped"
        }
    }

    private func handleHybridTickOnQueue() {
        guard hybrid.enabled else { return }
        let now = Date()

        // Unplug is a safe stop. Keep a native hold at the current SoC for the next plug-in.
        if !sample.adapterAttachedSMC {
            stopHybridOnQueue(
                reason: "Adapter unplugged — hybrid stopped; holding at \(sample.soc)% on next plug-in",
                holdAtCurrent: true)
            return
        }
        guard mcl.supported else {
            stopHybridOnQueue(
                reason: "PowerUI became unavailable — hybrid stopped",
                holdAtCurrent: false,
                error: mcl.error ?? "Native Manual Charge Limit unavailable",
                phase: .error)
            return
        }
        if sample.soc < 80 {
            stopHybridOnQueue(
                reason: "Battery dropped below 80% (PowerUI limit floor) — hybrid stopped",
                holdAtCurrent: false,
                error: "SoC is below the 80% native-limit floor.",
                phase: .error)
            return
        }
        if sample.soc >= 99 {
            stopHybridOnQueue(
                reason: "Reached the 99% hybrid ceiling; holding at 99%",
                holdAtCurrent: true,
                phase: .limitReached)
            return
        }

        let battery = sample.batteryPower ?? 0
        hybrid.baseSoc = sample.soc

        switch hybrid.phase {
        case .hold:
            // Keep the ceiling at the current displayed SoC so a gauge step never causes a drain.
            if mcl.limit != sample.soc, (80...99).contains(sample.soc) {
                do {
                    try nativeLimit.setLimit(sample.soc)
                    didModifyMCL = true
                    mcl.enabled = true
                    mcl.limit = sample.soc
                } catch {
                    stopHybridOnQueue(
                        reason: "Hybrid hold ceiling failed — stopped",
                        holdAtCurrent: false,
                        error: error.localizedDescription,
                        phase: .error)
                    return
                }
            }
            if hybridNextPulseAt == nil || (hybridNextPulseAt ?? .distantFuture) <= now {
                scheduleNextHybridPulseOnQueue(now: now)
            }

        case .charging:
            let pulseElapsed = hybridPulseStartedAt.map { now.timeIntervalSince($0) } ?? 0
            if pulseElapsed >= Self.hybridPulseSeconds + 1.5 {
                closeHybridPulseOnQueue(generation: hybridGeneration)
            }

        case .settling:
            let settledFor = hybridSettledAt.map { now.timeIntervalSince($0) } ?? 0
            if hybridInitialSettle {
                if battery <= Self.hybridInitialSettleThresholdWatts || settledFor >= Self.hybridInitialSettleSeconds {
                    completeHybridSettleOnQueue(generation: hybridGeneration, initial: true)
                }
            } else if battery <= Self.hybridPostPulseSettleThresholdWatts || settledFor >= Self.hybridPostPulseSettleTimeoutSeconds {
                completeHybridSettleOnQueue(generation: hybridGeneration, initial: false)
            }

        case .off, .limitReached, .error:
            break
        }
    }

    // MARK: - Battery isolation (run on adapter, battery idle)

    private func beginBatteryIsolationOnQueue() {
        guard !batteryIsolationActive else { return }
        guard !isolationActive else {
            lastError = "Turn off adapter isolation before enabling battery isolation."
            publish()
            return
        }
        guard !hybrid.enabled else {
            lastError = "Stop hybrid charge mode before enabling battery isolation."
            publish()
            return
        }
        sample = telemetry.read()
        mcl = nativeLimit.status()
        guard mcl.supported else {
            lastError = mcl.error ?? "Native Manual Charge Limit is not supported on this Mac."
            publish()
            return
        }
        guard sample.adapterAttachedSMC else {
            lastAction = "Battery isolation armed — waiting for adapter"
            lastError = nil
            publish()
            return
        }
        guard sample.soc >= 80 else {
            lastAction = "Battery isolation armed — waiting for SoC ≥ 80%"
            lastError = nil
            publish()
            return
        }
        let previous = mcl
        let hold = min(100, max(80, sample.soc))
        do {
            try nativeLimit.setLimit(hold)
            didModifyMCL = true
            batteryIsolationSavedMCL = previous
            batteryIsolationActive = true
            batteryIsolationSince = Date()
            mcl = nativeLimit.status()
            sample = telemetry.read()
            lastError = nil
            lastAction = "Battery isolated: adapter powers the Mac; native hold at \(hold)%"
        } catch {
            lastError = "Could not isolate the battery: \(error.localizedDescription)"
            lastAction = "Battery isolation failed; showing actual PowerUI state"
            mcl = nativeLimit.status()
        }
        publish()
    }

    private func endBatteryIsolationOnQueue(
        userInitiated: Bool,
        reason: String? = nil,
        restoreSavedLimit: Bool = true,
        error: String? = nil
    ) {
        guard batteryIsolationActive else { return }
        batteryIsolationActive = false
        if userInitiated {
            batteryIsolationArmed = false
        }
        let saved = batteryIsolationSavedMCL
        batteryIsolationSavedMCL = nil
        batteryIsolationSince = nil
        var errorText = error
        if restoreSavedLimit, let saved {
            do {
                if saved.enabled {
                    try nativeLimit.setLimit(saved.limit)
                    lastAction = reason.map { "\($0); restored \(saved.limit)% native limit" }
                        ?? "Battery isolation ended; restored \(saved.limit)% native limit"
                } else {
                    try nativeLimit.disable()
                    lastAction = reason.map { "\($0); restored Apple automatic" }
                        ?? "Battery isolation ended; restored Apple automatic"
                }
            } catch {
                errorText = [errorText, "Restoring previous charge limit failed: \(error.localizedDescription)"]
                    .compactMap { $0 }.joined(separator: " · ")
                lastAction = "Battery isolation ended; restoring previous limit failed"
            }
        } else {
            lastAction = reason ?? "Battery isolation ended"
        }
        if let errorText {
            lastError = errorText
        } else if userInitiated || reason != nil {
            lastError = nil
        }
        mcl = nativeLimit.status()
        sample = telemetry.read()
        publish()
    }

    private func handleBatteryIsolationTickOnQueue() {        guard batteryIsolationActive, !stopped else { return }
        if !sample.adapterAttachedSMC {
            lastBatteryIsolationRetryTick = -100
            endBatteryIsolationOnQueue(
                userInitiated: false,
                reason: "Adapter unplugged — battery isolation paused; watching for adapter",
                restoreSavedLimit: true)
            return
        }
        guard mcl.supported else {
            batteryIsolationArmed = false
            endBatteryIsolationOnQueue(
                userInitiated: false,
                reason: "PowerUI became unavailable — battery isolation ended",
                restoreSavedLimit: false,
                error: mcl.error ?? "Native Manual Charge Limit unavailable")
            return
        }
        if sample.soc < 80 {
            endBatteryIsolationOnQueue(
                userInitiated: false,
                reason: "Battery dropped below 80% (PowerUI limit floor) — battery isolation ended",
                restoreSavedLimit: true)
            return
        }
        // Keep the hold ceiling at the current displayed SoC so gauge steps never open the battery.
        let desired = min(100, max(80, sample.soc))
        if mcl.limit != desired || (desired < 100 && !mcl.enabled) {
            do {
                try nativeLimit.setLimit(desired)
                didModifyMCL = true
                mcl = nativeLimit.status()
                lastAction = "Battery isolation hold moved to \(desired)%"
            } catch {
                batteryIsolationArmed = false
                endBatteryIsolationOnQueue(
                    userInitiated: false,
                    reason: "Battery isolation hold update failed — ended",
                    restoreSavedLimit: false,
                    error: error.localizedDescription)
                return
            }
        }
    }

    // MARK: - Fan control (root helper lease over SMC fan keys)

    private func applyFanPresetOnQueue(_ preset: FanPreset, customRPM: Double?) {
        if preset == .auto {
            restoreFanAutoOnQueue(reason: "Fans set to automatic")
            return
        }
        sample = telemetry.read()
        helperState = helper.status()
        guard !sample.fans.isEmpty, let primary = sample.fans.first else {
            fanControl = FanControlState(active: false, preset: .auto, targetRPM: nil, error: "No fans detected on this Mac.")
            lastAction = "Fan control unavailable: no fans detected"
            publish()
            return
        }
        guard helperState.reachable else {
            fanControl = FanControlState(active: false, preset: .auto, targetRPM: nil, error: "Fan control needs the optional root helper. Install or update it first.")
            lastAction = "Fan control needs the root helper"
            publish()
            return
        }
        guard helperState.fanCapable else {
            fanControl = FanControlState(active: false, preset: .auto, targetRPM: nil, error: "Root helper needs an update for fan control. Click Update Helper…")
            lastAction = "Root helper update needed for fan control"
            publish()
            return
        }
        let minimum = primary.minRPM
        let maximum = max(primary.maxRPM, minimum)
        let target: Double
        switch preset {
        case .silent:
            target = minimum
        case .balanced:
            target = minimum + (maximum - minimum) * 0.5
        case .full:
            target = maximum
        case .custom:
            target = min(max(customRPM ?? primary.currentRPM, minimum), maximum)
        case .auto:
            target = primary.currentRPM
        }
        do {
            let held = try helper.fanHold(rpm: target, leaseSeconds: Self.fanLeaseSeconds, force: true)
            helperState = held
            fanControl = FanControlState(active: true, preset: preset, targetRPM: target, error: nil)
            lastFanRenewTick = tickCount
            lastAction = String(format: "Fan preset %@: target %.0f RPM", preset.title, target)
        } catch {
            _ = try? helper.fanAuto()
            helperState = helper.status()
            fanControl = FanControlState(active: false, preset: .auto, targetRPM: nil, error: error.localizedDescription)
            lastAction = "Fan speed change failed; automatic fans"
        }
        publish()
    }

    private func restoreFanAutoOnQueue(reason: String?) {
        if helperState.reachable {
            do {
                helperState = try helper.fanAuto()
            } catch {
                fanControl.error = error.localizedDescription
            }
        }
        let errorText = fanControl.error
        fanControl = FanControlState(active: false, preset: .auto, targetRPM: nil, error: errorText)
        lastFanRenewTick = -100
        if let reason { lastAction = reason }
        publish()
    }

    private func handleFanControlTickOnQueue() {
        guard fanControl.active, let target = fanControl.targetRPM else { return }
        if let fan = sample.fans.first {
            let matches = fan.mode == 1 && abs(fan.targetRPM - target) <= 25
            if !matches {
                fanControl.error = "SMC reports target \(Int(fan.targetRPM)) RPM / \(fan.mode == 1 ? "manual" : "auto") mode; another fan utility may be overriding."
            } else if fanControl.error?.hasPrefix("SMC reports target") == true {
                fanControl.error = nil
            }
        }
        if tickCount - lastFanRenewTick >= Self.fanRenewTicks {
            do {
                let held = try helper.fanHold(rpm: target, leaseSeconds: Self.fanLeaseSeconds)
                helperState = held
                lastFanRenewTick = tickCount
                if fanControl.error?.hasPrefix("SMC reports target") != true {
                    fanControl.error = nil
                }
            } catch {
                _ = try? helper.fanAuto()
                helperState = helper.status()
                fanControl = FanControlState(active: false, preset: .auto, targetRPM: nil, error: error.localizedDescription)
                lastAction = "Fan lease renewal failed; automatic fans restored"
            }
        }
    }

    // MARK: - Lid-closed low-power awake (SleepDisabled through the root helper)

    private func handleLidAwakeTickOnQueue() {
        let flags = telemetry.readSystemLidState()
        var errorText: String?
        let helperKnown = helperState
        let currentlyCapable = helperKnown.reachable && helperKnown.sleepCapable

        if lidAwakeEnabled && sample.adapterAttachedSMC {
            if !helperKnown.reachable {
                errorText = helperKnown.installed
                    ? "Root helper is installed but not answering."
                    : "Install the root helper to keep the Mac awake with the lid closed."
            } else if !currentlyCapable {
                errorText = "Root helper needs an update for lid-closed awake. Click Update Helper…"
            } else if !lidAwakeHeld || tickCount - lastLidAwakeRenewTick >= Self.lidAwakeRenewTicks {
                do {
                    let held = try helper.sleepHold(leaseSeconds: Self.lidAwakeLeaseSeconds)
                    helperState = held
                    lidAwakeHeld = true
                    lastLidAwakeRenewTick = tickCount
                } catch {
                    errorText = error.localizedDescription
                    lidAwakeHeld = false
                    helperState = helper.status()
                }
            }
        } else if lidAwakeHeld {
            do {
                let released = try helper.sleepRelease()
                helperState = released
            } catch {
                errorText = "SleepDisabled release failed; lease expires within \(Self.lidAwakeLeaseSeconds) s."
            }
            lidAwakeHeld = false
            lastLidAwakeRenewTick = -100
        }

        if let existingError = helperState.error, errorText == nil, lidAwakeHeld || lidAwakeEnabled {
            errorText = existingError
        }
        let sleepDisabledNow = flags.sleepDisabled
        let capableNow = helperState.reachable && helperState.sleepCapable
        lidAwake = LidAwakeState(
            enabled: lidAwakeEnabled,
            active: lidAwakeHeld && sleepDisabledNow,
            lidClosed: flags.lidClosed,
            sleepDisabled: sleepDisabledNow,
            helperCapable: capableNow,
            error: errorText
        )
    }

    // MARK: - Telemetry-driven safety checks

    private func handleIsolationTick() {
        // Physical unplug: the adapter switch is meaningless and must be cleared.
        if !sample.adapterAttachedSMC {
            endIsolationOnQueue(
                userInitiated: false,
                reason: "Adapter unplugged",
                restoreSavedLimit: true)
            return
        }

        // Lease renewal. The helper itself reconnects the adapter if these stop arriving.
        if tickCount - lastPingTick >= Self.pingEveryTicks {
            lastPingTick = tickCount
            do {
                let renewed = try helper.ping(leaseSeconds: Self.helperLeaseSeconds)
                helperState = renewed
                if !renewed.holding || !renewed.chieInhibited {
                    failIsolation("Helper reported the adapter hold is no longer active")
                    return
                }
            } catch {
                failIsolation("Helper lease renewal failed: \(error.localizedDescription)")
                return
            }
        }

        // Verify CHIE readback and that the cut actually took effect.
        if sample.chieRaw != 0x08 {
            failIsolation("CHIE readback is \(sample.chieRaw.map { String(format: "0x%02X", $0) } ?? "unavailable"), expected 0x08")
            return
        }
        if let started = isolationStartedAt, sample.timestamp.timeIntervalSince(started) > 6 {
            if let battery = sample.batteryPower, battery > -0.2, (sample.adapterPower ?? 0) > 1.0 {
                failIsolation("Adapter cut did not take effect (battery is not discharging); restored safe defaults")
            }
        }
    }

    private func failIsolation(_ message: String) {
        // Error path: safest state is adapter connected + Apple automatic charge management.
        _ = try? helper.release()
        helperState = helper.status()
        _ = try? nativeLimit.disable()
        mcl = nativeLimit.status()
        isolationActive = false
        isolationStartedAt = nil
        savedMCL = nil
        didModifyMCL = true
        lastError = message
        lastAction = "Safe reset: adapter reconnected, Apple automatic restored"
    }

    // MARK: - Native charge limit

    private func applyChargeLimitOnQueue(enabled: Bool, limit: Int) {
        guard !isolationActive else {
            lastError = "Turn off adapter isolation before changing the native charge limit."
            publish()
            return
        }
        guard mcl.supported else {
            lastError = mcl.error ?? "Native Manual Charge Limit is not supported on this Mac."
            publish()
            return
        }
        batteryIsolationArmed = false
        if batteryIsolationActive {
            endBatteryIsolationOnQueue(
                userInitiated: false,
                reason: "Battery isolation ended for manual charge-limit change",
                restoreSavedLimit: false)
            sample = telemetry.read()
            mcl = nativeLimit.status()
        }
        if hybrid.enabled {
            stopHybridOnQueue(reason: "Hybrid stopped for manual charge-limit change", holdAtCurrent: false)
        }
        do {
            if enabled {
                guard (80...100).contains(limit) else {
                    throw ChargeLimitError.rejected("Native charge limit accepts 80–100%.")
                }
                try nativeLimit.setLimit(limit)
                didModifyMCL = true
                lastAction = "Native charge limit set to \(limit)%"
            } else {
                try nativeLimit.disable()
                didModifyMCL = true
                lastAction = "Apple automatic charge management restored"
            }
            lastError = nil
        } catch {
            lastError = error.localizedDescription
            lastAction = "Charge-limit change failed; showing actual PowerUI state"
        }
        mcl = nativeLimit.status()
        sample = telemetry.read()
        publish()
    }

    // MARK: - Adapter isolation (CHIE)

    private func beginIsolationOnQueue() {
        guard !isolationActive else { return }
        batteryIsolationArmed = false
        if batteryIsolationActive {
            endBatteryIsolationOnQueue(
                userInitiated: false,
                reason: "Battery isolation ended for adapter isolation",
                restoreSavedLimit: true)
            sample = telemetry.read()
        }
        if hybrid.enabled {
            stopHybridOnQueue(reason: "Hybrid stopped for adapter isolation", holdAtCurrent: true)
            sample = telemetry.read()
        }
        helperState = helper.status()
        guard helperState.reachable else {
            lastError = "Adapter isolation needs the optional root helper. Install it first (one administrator prompt)."
            publish()
            return
        }
        let previousMCL = nativeLimit.status()
        guard previousMCL.supported else {
            lastError = previousMCL.error ?? "Native charge limit is unavailable, so adapter isolation cannot be coordinated safely."
            publish()
            return
        }

        // CHIE is ignored by firmware while a native Manual Charge Limit is active.
        if previousMCL.enabled {
            do {
                try nativeLimit.disable()
                didModifyMCL = true
            } catch {
                lastError = "Could not disable the native limit before cutting adapter power: \(error.localizedDescription)"
                mcl = nativeLimit.status()
                publish()
                return
            }
        }

        do {
            let held = try helper.hold(leaseSeconds: Self.helperLeaseSeconds)
            helperState = held
            savedMCL = previousMCL
            isolationActive = true
            isolationStartedAt = Date()
            lastPingTick = tickCount
            mcl = nativeLimit.status()
            lastError = nil
            lastAction = "Adapter isolated through CHIE; running on battery"
        } catch {
            // Failure after disabling MCL: put the previous MCL policy back.
            if previousMCL.enabled, (try? nativeLimit.setLimit(previousMCL.limit)) == nil {
                lastError = "Adapter hold failed and restoring \(previousMCL.limit)% failed. Apple automatic remains active."
            } else {
                lastError = "Adapter hold failed: \(error.localizedDescription)"
            }
            mcl = nativeLimit.status()
            helperState = helper.status()
        }
        sample = telemetry.read()
        publish()
    }

    private func endIsolationOnQueue(userInitiated: Bool, reason: String? = nil, restoreSavedLimit: Bool = true) {
        guard isolationActive else { return }
        let saved = savedMCL
        var errorText: String?
        do {
            let released = try helper.release()
            helperState = released
        } catch {
            errorText = "Helper release failed: \(error.localizedDescription). Its lease expires within \(Self.helperLeaseSeconds) s."
        }
        isolationActive = false
        isolationStartedAt = nil
        savedMCL = nil
        lastPingTick = -100

        if restoreSavedLimit, let saved, saved.enabled {
            do {
                try nativeLimit.setLimit(saved.limit)
                lastAction = reason.map { "\($0): adapter reconnected; restored \(saved.limit)% native limit" }
                    ?? "Adapter reconnected; restored \(saved.limit)% native limit"
            } catch {
                errorText = [errorText, "Restoring \(saved.limit)% failed: \(error.localizedDescription)"]
                    .compactMap { $0 }.joined(separator: " ")
                lastAction = "Adapter reconnect attempted; native limit restore failed"
            }
        } else if restoreSavedLimit {
            lastAction = reason.map { "\($0): adapter reconnected; Apple automatic unchanged" }
                ?? "Adapter reconnected; Apple automatic unchanged"
        } else if userInitiated {
            lastAction = "Adapter hold ended"
        }
        if let errorText {
            lastError = errorText
        } else if userInitiated || reason != nil {
            lastError = nil
        }
        mcl = nativeLimit.status()
        sample = telemetry.read()
        publish()
    }

    private func restoreAutomaticOnQueue(mode: RestoreMode) {
        var errors: [String] = []
        if fanControl.active {
            restoreFanAutoOnQueue(reason: "Fans restored for Apple automatic reset")
        }
        batteryIsolationArmed = false
        if batteryIsolationActive {
            endBatteryIsolationOnQueue(
                userInitiated: false,
                reason: "Battery isolation ended for Apple automatic restore",
                restoreSavedLimit: false)
        }
        if hybrid.enabled {
            stopHybridOnQueue(reason: "Hybrid stopped for Apple automatic restore", holdAtCurrent: false)
        }
        if isolationActive {
            do {
                helperState = try helper.release()
            } catch {
                errors.append("Helper release: \(error.localizedDescription)")
            }
            isolationActive = false
            isolationStartedAt = nil
            savedMCL = nil
            lastPingTick = -100
        }
        if mcl.supported {
            do {
                try nativeLimit.disable()
                didModifyMCL = true
            } catch {
                errors.append("PowerUI disable: \(error.localizedDescription)")
            }
        }
        mcl = nativeLimit.status()
        helperState = helper.status()
        sample = telemetry.read()
        if errors.isEmpty {
            lastError = nil
            lastAction = mode == .emergency
                ? "Emergency reset: adapter reconnected, Apple automatic restored"
                : "Apple automatic power management restored"
        } else {
            lastError = errors.joined(separator: " · ")
            lastAction = "Restore completed with errors"
        }
        publish()
    }

    private enum RestoreMode {
        case userRestore
        case emergency
    }

    // MARK: - Status and publishing

    private func makeStatus() -> DisplayStatus {
        let adapter = sample.adapterPower ?? 0
        let battery = sample.batteryPower ?? 0
        let batteryText = String(format: "%+.2f W", battery)
        let adapterText = String(format: "%.2f W", adapter)

        if isolationActive {
            return DisplayStatus(
                headline: "Adapter isolated — system on battery",
                detail: "CHIE = 0x08; adapter input \(adapterText). Battery \(batteryText). Lease \(Self.helperLeaseSeconds) s, renewed every 2 s.",
                kind: .isolated)
        }

        if batteryIsolationActive {
            if battery > 0.8 {
                return DisplayStatus(
                    headline: "Battery isolated — macOS calibration override active",
                    detail: "Battery \(batteryText); adapter \(adapterText). macOS is charging to 100% for battery calibration and is temporarily ignoring Manual Charge Limit. Unplug and reconnect the adapter to clear the override; isolation resumes automatically.",
                    kind: .warning)
            }
            let holdText = "\(mcl.limit)%"
            let detail: String
            if battery < -0.5 {
                detail = "Battery \(batteryText), adapter \(adapterText). Battery is contributing (system load above adapter capability or settling); native hold at \(holdText)."
            } else {
                detail = "Battery \(batteryText); adapter \(adapterText). Apps draw from the adapter; native Manual Charge Limit holds the battery at \(holdText)."
            }
            return DisplayStatus(
                headline: "Battery isolated — running on adapter",
                detail: detail,
                kind: battery < -0.5 ? .warning : .ok)
        }

        if batteryIsolationArmed {
            let detail = sample.adapterAttachedSMC
                ? "Adapter connected; waiting for SoC ≥ 80%, then battery isolation resumes automatically."
                : "Adapter unplugged. Reconnect the power adapter; battery isolation resumes automatically at ≥80% SoC."
            return DisplayStatus(
                headline: "Battery isolation armed — waiting for adapter",
                detail: detail,
                kind: .ok)
        }

        if hybrid.enabled {
            let averageText = hybrid.measuredAverageWatts.map { String(format: "%.2f W", $0) } ?? "collecting…"
            let peakText = hybrid.measuredPeakWatts.map { String(format: "%.2f W", $0) } ?? "—"
            let phaseText: String
            switch hybrid.phase {
            case .charging: phaseText = "capped charge pulse"
            case .settling: phaseText = "pulse settling"
            case .hold: phaseText = "resting hold"
            default: phaseText = hybrid.phase.title.lowercased()
            }
            return DisplayStatus(
                headline: String(format: "Hybrid capped — %.1f W average target", hybrid.targetWatts),
                detail: "Phase: \(phaseText). Battery \(self.sample.batteryPower.map { String(format: "%+.2f W", $0) } ?? "—"), \(hybrid.windowSeconds) s average \(averageText), peak \(peakText). Adapter \(adapterText). Short 1 s native-limit pulses are spaced to average 1–5 W; the adapter supplies system load plus that average.",
                kind: .charging)
        }

        if mcl.enabled,
           sample.adapterAttachedSMC,
           sample.soc >= mcl.limit,
           battery > 0.8 {
            return DisplayStatus(
                headline: "Charging above native limit — macOS calibration override",
                detail: "MCL is set to \(mcl.limit)%, but macOS is charging to 100% for battery calibration and temporarily ignoring charge limits. The limit resumes after calibration.",
                kind: .warning)
        }

        switch sample.state {
        case .onBattery:
            return DisplayStatus(
                headline: "On battery — adapter unplugged",
                detail: "Battery supplies the whole system (\(batteryText)). Apple power management applies.",
                kind: .battery)
        case .adapterIsolated:
            return DisplayStatus(
                headline: "Adapter input inhibited (SMC CHIE)",
                detail: "CHIE = \(sample.chieRaw.map { String(format: "0x%02X", $0) } ?? "?"); adapter \(adapterText), battery \(batteryText).",
                kind: .isolated)
        case .firmwareDrain:
            return DisplayStatus(
                headline: "Firmware drain to limit",
                detail: "AC is attached, but macOS cut adapter input to \(adapterText). Battery supplies the system (\(batteryText)) until the limit is reached.",
                kind: .drain)
        case .charging:
            return DisplayStatus(
                headline: "Charging — Apple controls current",
                detail: "Battery \(batteryText). Adapter supplies \(adapterText) total. Charge current is firmware-selected, not user-set.",
                kind: .charging)
        case .acIdle:
            if mcl.enabled && sample.soc >= mcl.limit && (sample.isHoldingAtChargeLimit || battery > -0.3) {
                return DisplayStatus(
                    headline: "AC pass-through — holding at \(mcl.limit)%",
                    detail: "Battery \(batteryText); adapter supplies the system (\(adapterText)). Native Manual Charge Limit is active.",
                    kind: .ok)
            }
            if sample.fullyCharged || sample.soc >= 100 {
                return DisplayStatus(
                    headline: "AC pass-through — battery full",
                    detail: "Battery \(batteryText); adapter supplies \(adapterText).",
                    kind: .ok)
            }
            if mcl.enabled {
                return DisplayStatus(
                    headline: "Native limit active at \(mcl.limit)%",
                    detail: "Battery \(batteryText); adapter \(adapterText). \(sample.soc >= mcl.limit ? "Waiting for the hold state." : "Charging is gated by Apple.")",
                    kind: sample.soc >= mcl.limit ? .ok : .charging)
            }
            return DisplayStatus(
                headline: "AC attached — battery idle",
                detail: "Battery \(batteryText); adapter \(adapterText). Apple automatic behavior.",
                kind: .ok)
        case .unknown:
            if sample.notes.contains(where: { $0.contains("AppleSMC user client unavailable") }) {
                return DisplayStatus(
                    headline: "Power telemetry unavailable",
                    detail: "AppleSMC could not be opened. Power-flow control is disabled until telemetry returns.",
                    kind: .warning)
            }
            return DisplayStatus(
                headline: "Reading power path…",
                detail: "Adapter \(adapterText), battery \(batteryText).",
                kind: .warning)
        }
    }

    private func publish() {
        let snapshot = PowerSnapshot(
            sample: sample,
            mcl: mcl,
            helper: helperState,
            isolationActive: isolationActive,
            batteryIsolationActive: batteryIsolationActive,
            batteryIsolationArmed: batteryIsolationArmed,
            savedMCL: savedMCL,
            hybrid: hybrid,
            lidAwake: lidAwake,
            fanControl: fanControl,
            status: makeStatus(),
            lastError: lastError,
            lastAction: lastAction
        )
        let handler = snapshotHandler
        DispatchQueue.main.async {
            handler?(snapshot)
        }
    }
}
