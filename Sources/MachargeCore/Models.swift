import Foundation

// MARK: - Power state

public enum PowerState: String, Codable, Sendable {
    case onBattery
    case adapterIsolated
    case charging
    case firmwareDrain
    case acIdle
    case unknown

    public var title: String {
        switch self {
        case .onBattery: return "On battery"
        case .adapterIsolated: return "Adapter isolated"
        case .charging: return "Charging"
        case .firmwareDrain: return "Battery drain on AC"
        case .acIdle: return "AC attached — battery idle"
        case .unknown: return "Unknown"
        }
    }
}

public enum StatusKind: String, Codable, Sendable {
    case ok
    case charging
    case drain
    case isolated
    case battery
    case warning
    case error
}

public struct DisplayStatus: Equatable, Sendable {
    public var headline: String
    public var detail: String
    public var kind: StatusKind

    public init(headline: String, detail: String, kind: StatusKind) {
        self.headline = headline
        self.detail = detail
        self.kind = kind
    }
}

// MARK: - Adapter contract (public IOPowerSources)

public struct AdapterProfile: Identifiable, Equatable, Sendable {
    public var id: Int
    public var index: Int
    public var maxVoltage: Double
    public var maxCurrent: Double
    public var maxPower: Double { maxVoltage * maxCurrent }

    public init(index: Int, maxVoltage: Double, maxCurrent: Double) {
        self.id = index
        self.index = index
        self.maxVoltage = maxVoltage
        self.maxCurrent = maxCurrent
    }
}

public struct AdapterInfo: Equatable, Sendable {
    public var watts: Int?
    public var voltage: Double?
    public var current: Double?
    public var adapterID: Int?
    public var familyCode: Int?
    public var powerTier: Int?
    public var profiles: [AdapterProfile]

    public init(
        watts: Int? = nil,
        voltage: Double? = nil,
        current: Double? = nil,
        adapterID: Int? = nil,
        familyCode: Int? = nil,
        powerTier: Int? = nil,
        profiles: [AdapterProfile] = []
    ) {
        self.watts = watts
        self.voltage = voltage
        self.current = current
        self.adapterID = adapterID
        self.familyCode = familyCode
        self.powerTier = powerTier
        self.profiles = profiles
    }

    public var contractSummary: String {
        if let watts {
            return "\(watts) W USB-C PD contract"
        }
        if let voltage, let current {
            return String(format: "%.1f V · %.2f A contract", voltage, current)
        }
        return "No adapter contract"
    }
}

// MARK: - Native charge limit (private PowerUI)

public struct MCLState: Equatable, Sendable {
    public var supported: Bool
    public var enabled: Bool
    public var limit: Int
    public var optimizedEnabled: Bool
    public var availableLimits: [Int]
    public var error: String?

    public init(
        supported: Bool = false,
        enabled: Bool = false,
        limit: Int = 100,
        optimizedEnabled: Bool = false,
        availableLimits: [Int] = [80, 85, 90, 95, 100],
        error: String? = nil
    ) {
        self.supported = supported
        self.enabled = enabled
        self.limit = limit
        self.optimizedEnabled = optimizedEnabled
        self.availableLimits = availableLimits
        self.error = error
    }
}

// MARK: - Root helper (SMC CHIE)

public struct HelperState: Equatable, Sendable {
    public var reachable: Bool
    public var installed: Bool
    public var holding: Bool
    public var chieInhibited: Bool
    public var acw: Int
    public var remainingLease: Int
    public var sleepDisabled: Bool?
    public var sleepCapable: Bool
    public var sleepHeld: Bool
    public var fanCapable: Bool
    public var fanHeld: Bool
    public var fanTargetRPM: Double?
    public var error: String?

    public init(
        reachable: Bool = false,
        installed: Bool = false,
        holding: Bool = false,
        chieInhibited: Bool = false,
        acw: Int = 0,
        remainingLease: Int = 0,
        sleepDisabled: Bool? = nil,
        sleepCapable: Bool = false,
        sleepHeld: Bool = false,
        fanCapable: Bool = false,
        fanHeld: Bool = false,
        fanTargetRPM: Double? = nil,
        error: String? = nil
    ) {
        self.reachable = reachable
        self.installed = installed
        self.holding = holding
        self.chieInhibited = chieInhibited
        self.acw = acw
        self.remainingLease = remainingLease
        self.sleepDisabled = sleepDisabled
        self.sleepCapable = sleepCapable
        self.sleepHeld = sleepHeld
        self.fanCapable = fanCapable
        self.fanHeld = fanHeld
        self.fanTargetRPM = fanTargetRPM
        self.error = error
    }
}

// MARK: - Fans

public struct FanInfo: Equatable, Sendable, Identifiable {
    public var id: Int
    public var currentRPM: Double
    public var targetRPM: Double
    public var minRPM: Double
    public var maxRPM: Double
    /// 0 = automatic, 1 = manual target (as exposed by the SMC fan mode key).
    public var mode: Int
    public var isRunning: Bool { currentRPM > 30 }

    public init(
        id: Int,
        currentRPM: Double,
        targetRPM: Double,
        minRPM: Double,
        maxRPM: Double,
        mode: Int
    ) {
        self.id = id
        self.currentRPM = currentRPM
        self.targetRPM = targetRPM
        self.minRPM = minRPM
        self.maxRPM = maxRPM
        self.mode = mode
    }
}

public enum FanPreset: String, Codable, Sendable, CaseIterable {
    case auto
    case silent
    case balanced
    case full
    case custom

    public var title: String {
        switch self {
        case .auto: return "Auto"
        case .silent: return "Silent"
        case .balanced: return "Balanced"
        case .full: return "Full"
        case .custom: return "Custom"
        }
    }
}

public struct FanControlState: Equatable, Sendable {
    public var active: Bool
    public var preset: FanPreset
    public var targetRPM: Double?
    public var error: String?

    public init(
        active: Bool = false,
        preset: FanPreset = .auto,
        targetRPM: Double? = nil,
        error: String? = nil
    ) {
        self.active = active
        self.preset = preset
        self.targetRPM = targetRPM
        self.error = error
    }
}

// MARK: - Thermals

public struct ThermalSnapshot: Equatable, Sendable {
    public var cpuAverageC: Double?
    public var cpuMaxC: Double?
    public var gpuAverageC: Double?
    public var gpuMaxC: Double?
    public var ssdC: Double?
    public var batteryC: Double?
    public var wifiC: Double?
    public var pmuC: Double?
    public var cpuReadings: [Double]
    public var gpuReadings: [Double]

    public init(
        cpuAverageC: Double? = nil,
        cpuMaxC: Double? = nil,
        gpuAverageC: Double? = nil,
        gpuMaxC: Double? = nil,
        ssdC: Double? = nil,
        batteryC: Double? = nil,
        wifiC: Double? = nil,
        pmuC: Double? = nil,
        cpuReadings: [Double] = [],
        gpuReadings: [Double] = []
    ) {
        self.cpuAverageC = cpuAverageC
        self.cpuMaxC = cpuMaxC
        self.gpuAverageC = gpuAverageC
        self.gpuMaxC = gpuMaxC
        self.ssdC = ssdC
        self.batteryC = batteryC
        self.wifiC = wifiC
        self.pmuC = pmuC
        self.cpuReadings = cpuReadings
        self.gpuReadings = gpuReadings
    }
}

// MARK: - Telemetry

public struct PowerSample: Equatable, Sendable {
    public var timestamp: Date
    public var adapterVoltage: Double?
    public var adapterCurrent: Double?
    /// DC power entering the Mac from the USB-C adapter, measured by SMC PDTR / VD0R*ID0R.
    public var adapterPower: Double?
    public var batteryVoltage: Double?
    /// Positive while charging, negative while discharging.
    public var batteryCurrent: Double?
    /// Net power into the battery. Positive = charging, negative = discharging.
    public var batteryPower: Double?
    /// Derived: max(0, adapterPower - batteryPower). Not a direct SMC field.
    public var systemPower: Double?
    /// Raw PSTR. On this machine it is the previous sample's adapter-minus-battery value.
    public var pstrRaw: Double?
    public var batteryTemperature: Double?
    /// Present/absent state of the SMC keys relevant to charge and adapter control.
    public var smcKeyPresence: [String: Bool]
    public var soc: Int
    public var isCharging: Bool
    public var externalConnected: Bool
    public var fullyCharged: Bool
    public var adapterAttachedSMC: Bool
    public var chieRaw: UInt8?
    public var notChargingReason: UInt32
    public var cycleCount: Int
    public var designCapacity: Int
    public var nominalCapacity: Int
    public var fullChargeCapacity: Int
    public var publicPowerSource: String
    public var adapterInfo: AdapterInfo
    public var fans: [FanInfo]
    public var thermals: ThermalSnapshot
    public var state: PowerState
    public var notes: [String]

    public init(
        timestamp: Date = Date(),
        adapterVoltage: Double? = nil,
        adapterCurrent: Double? = nil,
        adapterPower: Double? = nil,
        batteryVoltage: Double? = nil,
        batteryCurrent: Double? = nil,
        batteryPower: Double? = nil,
        systemPower: Double? = nil,
        pstrRaw: Double? = nil,
        batteryTemperature: Double? = nil,
        smcKeyPresence: [String: Bool] = [:],
        soc: Int = 0,
        isCharging: Bool = false,
        externalConnected: Bool = false,
        fullyCharged: Bool = false,
        adapterAttachedSMC: Bool = false,
        chieRaw: UInt8? = nil,
        notChargingReason: UInt32 = 0,
        cycleCount: Int = 0,
        designCapacity: Int = 0,
        nominalCapacity: Int = 0,
        fullChargeCapacity: Int = 0,
        publicPowerSource: String = "Unknown",
        adapterInfo: AdapterInfo = AdapterInfo(),
        fans: [FanInfo] = [],
        thermals: ThermalSnapshot = ThermalSnapshot(),
        state: PowerState = .unknown,
        notes: [String] = []
    ) {
        self.timestamp = timestamp
        self.adapterVoltage = adapterVoltage
        self.adapterCurrent = adapterCurrent
        self.adapterPower = adapterPower
        self.batteryVoltage = batteryVoltage
        self.batteryCurrent = batteryCurrent
        self.batteryPower = batteryPower
        self.systemPower = systemPower
        self.pstrRaw = pstrRaw
        self.batteryTemperature = batteryTemperature
        self.smcKeyPresence = smcKeyPresence
        self.soc = soc
        self.isCharging = isCharging
        self.externalConnected = externalConnected
        self.fullyCharged = fullyCharged
        self.adapterAttachedSMC = adapterAttachedSMC
        self.chieRaw = chieRaw
        self.notChargingReason = notChargingReason
        self.cycleCount = cycleCount
        self.designCapacity = designCapacity
        self.nominalCapacity = nominalCapacity
        self.fullChargeCapacity = fullChargeCapacity
        self.publicPowerSource = publicPowerSource
        self.adapterInfo = adapterInfo
        self.fans = fans
        self.thermals = thermals
        self.state = state
        self.notes = notes
    }

    public var batteryHealthPercent: Double? {
        guard designCapacity > 0, nominalCapacity > 0 else { return nil }
        return Double(nominalCapacity) / Double(designCapacity) * 100.0
    }

    public var isHoldingAtChargeLimit: Bool {
        notChargingReason & 0x0100_0000 != 0
    }

    public var isDrainingToChargeLimit: Bool {
        notChargingReason & 0x0000_1000 != 0 || state == .firmwareDrain
    }
}

// MARK: - Capped hybrid charge mode

public enum HybridPhase: String, Codable, Sendable {
    case off
    case hold
    case charging
    case settling
    case limitReached
    case error

    public var title: String {
        switch self {
        case .off: return "Off"
        case .hold: return "Resting (hold)"
        case .charging: return "Charge pulse"
        case .settling: return "Pulse settling"
        case .limitReached: return "SoC ceiling reached"
        case .error: return "Stopped on error"
        }
    }
}

/// State of the capped 1–5 W hybrid charge mode. Each pulse is one short native
/// Manual Charge Limit step (~1 s, ~13 W peak on this Mac), spaced out so the
/// delivered energy averages 1–5 W. It is not a continuous current setpoint.
public struct HybridState: Equatable, Sendable {
    public var enabled: Bool
    public var targetWatts: Double
    public var measuredAverageWatts: Double?
    public var measuredPeakWatts: Double?
    public var windowSeconds: Int
    public var phase: HybridPhase
    public var baseSoc: Int
    public var pulses: Int
    public var note: String?

    public init(
        enabled: Bool = false,
        targetWatts: Double = 5,
        measuredAverageWatts: Double? = nil,
        measuredPeakWatts: Double? = nil,
        windowSeconds: Int = 45,
        phase: HybridPhase = .off,
        baseSoc: Int = 0,
        pulses: Int = 0,
        note: String? = nil
    ) {
        self.enabled = enabled
        self.targetWatts = targetWatts
        self.measuredAverageWatts = measuredAverageWatts
        self.measuredPeakWatts = measuredPeakWatts
        self.windowSeconds = windowSeconds
        self.phase = phase
        self.baseSoc = baseSoc
        self.pulses = pulses
        self.note = note
    }
}

// MARK: - Lid-closed low-power awake

/// Low-power awake mode for a closed lid. Plain caffeinate assertions do not
/// override lid-close sleep, so this uses the kernel SleepDisabled switch held
/// through the root helper with a lease. The display stays off.
public struct LidAwakeState: Equatable, Sendable {
    public var enabled: Bool
    public var active: Bool
    public var lidClosed: Bool
    public var sleepDisabled: Bool
    public var helperCapable: Bool
    public var error: String?

    public init(
        enabled: Bool = false,
        active: Bool = false,
        lidClosed: Bool = false,
        sleepDisabled: Bool = false,
        helperCapable: Bool = false,
        error: String? = nil
    ) {
        self.enabled = enabled
        self.active = active
        self.lidClosed = lidClosed
        self.sleepDisabled = sleepDisabled
        self.helperCapable = helperCapable
        self.error = error
    }
}

// MARK: - Combined snapshot

public struct PowerSnapshot: Equatable, Sendable {
    public var sample: PowerSample
    public var mcl: MCLState
    public var helper: HelperState
    public var isolationActive: Bool
    public var batteryIsolationActive: Bool
    public var batteryIsolationArmed: Bool
    public var savedMCL: MCLState?
    public var hybrid: HybridState
    public var lidAwake: LidAwakeState
    public var fanControl: FanControlState
    public var status: DisplayStatus
    public var lastError: String?
    public var lastAction: String

    public init(
        sample: PowerSample = PowerSample(),
        mcl: MCLState = MCLState(),
        helper: HelperState = HelperState(),
        isolationActive: Bool = false,
        batteryIsolationActive: Bool = false,
        batteryIsolationArmed: Bool = false,
        savedMCL: MCLState? = nil,
        hybrid: HybridState = HybridState(),
        lidAwake: LidAwakeState = LidAwakeState(),
        fanControl: FanControlState = FanControlState(),
        status: DisplayStatus = DisplayStatus(headline: "Starting", detail: "Reading power telemetry…", kind: .ok),
        lastError: String? = nil,
        lastAction: String = ""
    ) {
        self.sample = sample
        self.mcl = mcl
        self.helper = helper
        self.isolationActive = isolationActive
        self.batteryIsolationActive = batteryIsolationActive
        self.batteryIsolationArmed = batteryIsolationArmed
        self.savedMCL = savedMCL
        self.hybrid = hybrid
        self.lidAwake = lidAwake
        self.fanControl = fanControl
        self.status = status
        self.lastError = lastError
        self.lastAction = lastAction
    }
}

// MARK: - Pure power model

public enum PowerMath {
    /// Battery power in watts. Positive = charging, negative = discharging.
    public static func batteryPower(voltage: Double?, current: Double?, smcB0AP: Double?) -> Double? {
        if let smcB0AP, smcB0AP.isFinite {
            return smcB0AP
        }
        guard let voltage, let current, voltage > 0 else { return nil }
        return voltage * current
    }

    /// System power by energy conservation: P_system = P_adapter - P_battery.
    /// P_adapter is DC input at the Mac (not wall-plug power).
    public static func systemPower(adapterPower: Double?, batteryPower: Double?) -> Double? {
        guard let adapterPower, let batteryPower else { return nil }
        let input = max(0, adapterPower)
        return max(0, input - batteryPower)
    }

    public static func classify(
        adapterAttached: Bool,
        externalConnected: Bool,
        chieRaw: UInt8?,
        adapterPower: Double?,
        batteryPower: Double?,
        isCharging: Bool
    ) -> PowerState {
        let battery = batteryPower ?? 0
        let adapter = adapterPower ?? 0
        if !adapterAttached && !externalConnected {
            return .onBattery
        }
        if let chieRaw, chieRaw != 0 {
            return .adapterIsolated
        }
        if battery > 0.30 || (isCharging && battery > 0.05) {
            return .charging
        }
        if battery < -0.30 && adapter < 1.0 {
            return .firmwareDrain
        }
        if adapter > 0.5 || battery < -0.30 {
            return .acIdle
        }
        return .unknown
    }
}
