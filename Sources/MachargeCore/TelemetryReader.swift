import Foundation
import IOKit
import IOKit.ps
import CSMC

/// One decoded SMC value.
public struct SMCKeyValue: Equatable, Sendable {
    public let type: String
    public let bytes: [UInt8]
    public let dataSize: UInt32
    public let dataAttributes: UInt8

    public var float: Double? {
        guard type == "flt ", bytes.count >= 4 else { return nil }
        let bits = UInt32(bytes[0])
            | (UInt32(bytes[1]) << 8)
            | (UInt32(bytes[2]) << 16)
            | (UInt32(bytes[3]) << 24)
        return Double(Float(bitPattern: bits))
    }

    public func signed(byteCount: Int) -> Int64? {
        guard bytes.count >= byteCount else { return nil }
        var raw: UInt64 = 0
        for index in 0..<byteCount {
            raw |= UInt64(bytes[index]) << (8 * UInt64(index))
        }
        switch byteCount {
        case 1: return Int64(Int8(bitPattern: UInt8(truncatingIfNeeded: raw)))
        case 2: return Int64(Int16(bitPattern: UInt16(truncatingIfNeeded: raw)))
        case 4: return Int64(Int32(bitPattern: UInt32(truncatingIfNeeded: raw)))
        default: return nil
        }
    }

    public func unsigned(byteCount: Int) -> UInt64? {
        guard bytes.count >= byteCount else { return nil }
        var raw: UInt64 = 0
        for index in 0..<byteCount {
            raw |= UInt64(bytes[index]) << (8 * UInt64(index))
        }
        return raw
    }

    public var uint8: UInt8? {
        guard bytes.count >= 1 else { return nil }
        return bytes[0]
    }
}

/// Thin wrapper over the AppleSMC user client C shim.
public final class SMCConnection {
    private var connection: UInt32 = 0

    public init() {
        connection = csmc_open()
    }

    deinit {
        if connection != 0 {
            csmc_close(connection)
        }
    }

    public var isOpen: Bool { connection != 0 }

    /// Re-attempts opening the user client if it was unavailable.
    public func reopenIfNeeded() -> Bool {
        if connection == 0 {
            connection = csmc_open()
        }
        return connection != 0
    }

    public func read(_ key: String) -> SMCKeyValue? {
        guard connection != 0, key.utf8.count == 4 else { return nil }
        var value = CSMCValue()
        let status = key.withCString { pointer in
            csmc_read(connection, pointer, &value)
        }
        guard status == 0, value.present != 0 else { return nil }
        let size = Int(min(value.dataSize, 32))
        let bytes = withUnsafeBytes(of: value.bytes) { raw in
            Array(raw.prefix(size))
        }
        let typeBytes: [UInt8] = [
            UInt8((value.dataType >> 24) & 0xff),
            UInt8((value.dataType >> 16) & 0xff),
            UInt8((value.dataType >> 8) & 0xff),
            UInt8(value.dataType & 0xff),
        ]
        let type = String(bytes: typeBytes, encoding: .ascii) ?? "????"
        return SMCKeyValue(type: type, bytes: bytes, dataSize: value.dataSize, dataAttributes: value.dataAttributes)
    }

    public func present(_ key: String) -> Bool {
        read(key) != nil
    }

    /// Enumerates the AppleSMC key table (reads `#KEY`, then selects each index).
    /// Used to discover temperature sensors generically across Mac models instead
    /// of relying on model-specific key names.
    public func enumerateKeys() -> [String] {
        guard connection != 0 else { return [] }
        var count: UInt32 = 0
        guard csmc_key_count(connection, &count) == 0, count > 0 else { return [] }
        var keys: [String] = []
        keys.reserveCapacity(Int(min(count, 8192)))
        var buffer = [CChar](repeating: 0, count: 5)
        for index in 0..<count {
            let status = buffer.withUnsafeMutableBufferPointer { pointer -> Int32 in
                guard let base = pointer.baseAddress else { return -1 }
                return csmc_key_at(connection, index, base)
            }
            guard status == 0 else { continue }
            let key = String(cString: buffer)
            if key.count == 4 {
                keys.append(key)
            }
        }
        return keys
    }

    /// Writes bytes to a key. Requires root; used by the helper and self-tests.
    @discardableResult
    public func write(_ key: String, bytes: [UInt8]) -> Int32 {
        guard connection != 0, key.utf8.count == 4, !bytes.isEmpty, bytes.count <= 32 else { return -1 }
        return key.withCString { pointer in
            bytes.withUnsafeBufferPointer { buffer in
                csmc_write(connection, pointer, buffer.baseAddress, UInt32(bytes.count))
            }
        }
    }
}

/// Reads live power telemetry without privileges. Uses SMC for fast power/voltage/current
/// values and IORegistry/IOPowerSources for battery state and the adapter contract.
public final class TelemetryReader {
    private let smc = SMCConnection()
    private var batteryService: io_service_t = 0
    private var rootDomainService: io_service_t = 0
    private var lastAdapterInfo: AdapterInfo?
    private var lastAdapterInfoAt: Date = .distantPast
    private var lastKeyPresence: [String: Bool] = [:]
    private var lastKeyPresenceAt: Date = .distantPast
    private var lastStableSystemPower: Double?
    private var lastThermals = ThermalSnapshot()
    private var lastThermalsAt: Date = .distantPast
    private var temperatureKeys = TemperatureKeyCatalog()
    private var lastTemperatureKeyScanAt: Date = .distantPast
    private var lastNotes: [String] = []

    private static let presenceKeys = [
        "CHIE", "CHTE", "CH0B", "CH0C", "CH0I", "CH0J",
        "bfD0", "bfE0", "bfF0", "ACLC", "PDTR", "VD0R", "ID0R",
        "PSTR", "B0AC", "B0AV", "B0AP", "TB0T", "AC-W",
    ]

    public init() {
        _ = smc.reopenIfNeeded()
    }

    deinit {
        if batteryService != 0 {
            IOObjectRelease(batteryService)
        }
        if rootDomainService != 0 {
            IOObjectRelease(rootDomainService)
        }
    }

    /// Clamshell state and the kernel SleepDisabled flag, read without privileges.
    /// Plain power assertions do not override lid-close sleep; SleepDisabled does.
    public func readSystemLidState() -> (lidClosed: Bool, sleepDisabled: Bool) {
        if rootDomainService == 0 {
            rootDomainService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        }
        guard rootDomainService != 0 else { return (false, false) }
        let lidClosed = (property("AppleClamshellState", service: rootDomainService) as? NSNumber)?.boolValue ?? false
        let sleepDisabled = (property("SleepDisabled", service: rootDomainService) as? NSNumber)?.boolValue ?? false
        return (lidClosed, sleepDisabled)
    }

    /// Fast single-purpose battery power read used by the hybrid pulse monitor.
    public func readBatteryPowerNow() -> Double? {
        let pBatteryMW = smc.read("B0AP")?.signed(byteCount: 4).map { Double($0) / 1000.0 }
        if let pBatteryMW, pBatteryMW.isFinite {
            return pBatteryMW
        }
        let vBattery = smc.read("B0AV")?.unsigned(byteCount: 2).map { Double($0) / 1000.0 }
        let iBattery = smc.read("B0AC")?.signed(byteCount: 2).map { Double($0) / 1000.0 }
        return PowerMath.batteryPower(voltage: vBattery, current: iBattery, smcB0AP: nil)
    }

    public func read() -> PowerSample {
        var notes: [String] = []
        let now = Date()

        if !smc.reopenIfNeeded() {
            notes.append("AppleSMC user client unavailable (sandboxed process or IOKit restriction)")
        }

        if now.timeIntervalSince(lastKeyPresenceAt) > 20 || lastKeyPresence.isEmpty {
            var presence: [String: Bool] = [:]
            for key in Self.presenceKeys {
                presence[key] = smc.read(key) != nil
            }
            lastKeyPresence = presence
            lastKeyPresenceAt = now
        }

        // --- Live SMC power path ---
        let vAdapter = smc.read("VD0R")?.float
        let iAdapter = smc.read("ID0R")?.float
        let pAdapterRaw = smc.read("PDTR")?.float
        let pstr = smc.read("PSTR")?.float
        let vBattery = smc.read("B0AV")?.unsigned(byteCount: 2).map { Double($0) / 1000.0 }
        let iBattery = smc.read("B0AC")?.signed(byteCount: 2).map { Double($0) / 1000.0 }
        let pBatteryMW = smc.read("B0AP")?.signed(byteCount: 4).map { Double($0) / 1000.0 }
        let temperature = smc.read("TB0T")?.float
        let acw = smc.read("AC-W")?.signed(byteCount: 1).map { Int($0) } ?? 0
        let chieRaw = smc.read("CHIE")?.uint8

        let attachedSMC = acw > 0
        let adapterPower: Double?
        if attachedSMC {
            if let pAdapterRaw, pAdapterRaw.isFinite, pAdapterRaw >= 0 {
                adapterPower = pAdapterRaw
            } else if let vAdapter, let iAdapter, vAdapter >= 4.5 {
                adapterPower = vAdapter * iAdapter
            } else {
                adapterPower = nil
            }
        } else {
            adapterPower = attachedSMC ? (pAdapterRaw ?? 0) : 0
        }

        let batteryPower = PowerMath.batteryPower(voltage: vBattery, current: iBattery, smcB0AP: pBatteryMW)
        let rawSystemPower = PowerMath.systemPower(adapterPower: adapterPower, batteryPower: batteryPower)
        // SMC fields update asynchronously: when a charge pulse ends, PDTR can fall before B0AC
        // decays, temporarily making adapterPower < batteryPower. Hold the last valid system
        // reading through that skew instead of displaying an impossible 0 W system.
        let systemPower: Double?
        if let raw = rawSystemPower,
           let batteryPower, batteryPower > 0.2, raw < 1.5,
           let stable = lastStableSystemPower {
            systemPower = stable
        } else {
            systemPower = rawSystemPower
            if let raw = rawSystemPower {
                lastStableSystemPower = raw
            }
        }

        // --- Slow battery state from IORegistry ---
        let registry = readBatteryRegistry()
        let soc = registry.soc ?? smc.read("BUIC")?.uint8.map(Int.init) ?? 0
        let state = PowerMath.classify(
            adapterAttached: attachedSMC,
            externalConnected: registry.externalConnected ?? false,
            chieRaw: chieRaw,
            adapterPower: adapterPower,
            batteryPower: batteryPower,
            isCharging: registry.isCharging ?? false
        )

        if let chieRaw, chieRaw != 0 {
            notes.append("CHIE is nonzero: adapter input is inhibited by SMC")
        }
        if let pBatteryMW, let vBattery, let iBattery {
            let calculated = vBattery * iBattery
            if abs(pBatteryMW - calculated) > max(0.5, abs(calculated) * 0.10) {
                notes.append(String(format: "B0AP %.2f W differs from V×I %.2f W", pBatteryMW, calculated))
            }
        }
        if !attachedSMC, registry.externalConnected == true {
            notes.append("IORegistry reports external power, but SMC AC-W is 0")
        }
        if lastNotes != notes {
            lastNotes = notes
        }

        let adapterInfo = readAdapterInfo(now: now)
        let publicSource = readPublicPowerSource() ?? "Unknown"
        let fans = readFans()
        if now.timeIntervalSince(lastThermalsAt) > 1.0 {
            lastThermals = readThermals()
            lastThermalsAt = now
        }

        return PowerSample(
            timestamp: now,
            adapterVoltage: vAdapter,
            adapterCurrent: iAdapter,
            adapterPower: adapterPower,
            batteryVoltage: vBattery,
            batteryCurrent: iBattery,
            batteryPower: batteryPower,
            systemPower: systemPower,
            pstrRaw: pstr,
            batteryTemperature: temperature,
            smcKeyPresence: lastKeyPresence,
            soc: soc,
            isCharging: registry.isCharging ?? false,
            externalConnected: registry.externalConnected ?? false,
            fullyCharged: registry.fullyCharged ?? false,
            adapterAttachedSMC: attachedSMC,
            chieRaw: chieRaw,
            notChargingReason: registry.notChargingReason ?? 0,
            cycleCount: registry.cycleCount ?? 0,
            designCapacity: registry.designCapacity ?? 0,
            nominalCapacity: registry.nominalCapacity ?? 0,
            fullChargeCapacity: registry.fullChargeCapacity ?? 0,
            publicPowerSource: publicSource,
            adapterInfo: adapterInfo,
            fans: fans,
            thermals: lastThermals,
            state: state,
            notes: notes
        )
    }

    // MARK: - Universal temperature discovery
    //
    // Sensor key names differ between Intel and Apple Silicon Macs (for example
    // Intel TC0*/TG*/TH0* versus Apple Silicon Tp*/Tg*), so the reader enumerates
    // the SMC key table once, filters plausible temperature keys by naming family,
    // and keeps only keys whose live values are in a sane temperature range.
    // Apple HID temperature sensors are classified by their descriptive names.
    // No model-specific sensor list is assumed.

    private struct TemperatureKeyCatalog {
        var cpu: [String] = []
        var gpu: [String] = []
        var ssd: [String] = []
        var battery: [String] = []
        var wifi: [String] = []
        var pmu: [String] = []
        var discovered = false
    }

    private enum TemperatureCategory {
        case cpu, gpu, ssd, battery, wifi, pmu
    }

    private func temperatureCategory(for key: String) -> TemperatureCategory? {
        guard key.count == 4, key.first == "T" else { return nil }
        if key.hasPrefix("TC") || key.hasPrefix("Tp") || key.hasPrefix("Te") {
            return .cpu
        }
        if key.hasPrefix("TG") || key.hasPrefix("Tg") {
            return .gpu
        }
        if key.hasPrefix("TB") {
            return .battery
        }
        if key.hasPrefix("TW") {
            return .wifi
        }
        if key.hasPrefix("TH") {
            return .ssd
        }
        return nil
    }

    private func hidCategory(for name: String) -> TemperatureCategory? {
        let lower = name.lowercased()
        if lower.contains("nand") || lower.contains("ssd") || lower.contains("storage") {
            return .ssd
        }
        if lower.contains("gas gauge") || lower.contains("battery") {
            return .battery
        }
        if lower.contains("pmu") || lower.contains("tdie") {
            return .pmu
        }
        if lower.contains("wi-fi") || lower.contains("wifi") || lower.contains("wlan") {
            return .wifi
        }
        if lower.contains("gpu") {
            return .gpu
        }
        if lower.contains("cpu") || lower.contains("soc") {
            return .cpu
        }
        return nil
    }

    private func refreshTemperatureKeysIfNeeded(now: Date) {
        if temperatureKeys.discovered, now.timeIntervalSince(lastTemperatureKeyScanAt) < 300 {
            return
        }
        lastTemperatureKeyScanAt = now
        let allKeys = smc.enumerateKeys()
        var catalog = TemperatureKeyCatalog()
        guard !allKeys.isEmpty else {
            // SMC may be closed briefly (for example while waking); retry next tick
            // without marking discovery complete.
            temperatureKeys = catalog
            return
        }
        for key in allKeys {
            guard let category = temperatureCategory(for: key) else { continue }
            // Probe each candidate once so non-float or implausible keys are not
            // polled every second.
            guard let value = smc.read(key)?.float, value.isFinite, value > 1, value < 125 else { continue }
            switch category {
            case .cpu: catalog.cpu.append(key)
            case .gpu: catalog.gpu.append(key)
            case .ssd: catalog.ssd.append(key)
            case .battery: catalog.battery.append(key)
            case .wifi: catalog.wifi.append(key)
            case .pmu: catalog.pmu.append(key)
            }
        }
        catalog.discovered = true
        temperatureKeys = catalog
    }

    private func readTemperatureKeys(_ keys: [String]) -> [Double] {
        keys.compactMap { key in
            guard let value = smc.read(key)?.float, value.isFinite, value > 1, value < 115 else { return nil }
            return Double(value)
        }
    }

    private func averageAndMax(_ values: [Double]) -> (average: Double?, max: Double?) {
        guard !values.isEmpty else { return (nil, nil) }
        return (values.reduce(0, +) / Double(values.count), values.max())
    }

    private func readThermals() -> ThermalSnapshot {
        let now = Date()
        refreshTemperatureKeysIfNeeded(now: now)

        let smcCPU = readTemperatureKeys(temperatureKeys.cpu)
        let smcGPU = readTemperatureKeys(temperatureKeys.gpu)
        let smcSSD = readTemperatureKeys(temperatureKeys.ssd)
        let smcBattery = readTemperatureKeys(temperatureKeys.battery)
        let smcWiFi = readTemperatureKeys(temperatureKeys.wifi)
        let smcPMU = readTemperatureKeys(temperatureKeys.pmu)

        var hidGroups: [TemperatureCategory: [Double]] = [:]
        var values = [Double](repeating: 0, count: 64)
        var names = [CChar](repeating: 0, count: 64 * 64)
        values.withUnsafeMutableBufferPointer { valueBuffer in
            names.withUnsafeMutableBufferPointer { nameBuffer in
                guard let valueBase = valueBuffer.baseAddress,
                      let nameBase = nameBuffer.baseAddress else { return }
                let count = Int(csmc_hid_temperatures(valueBase, nameBase, 64))
                guard count > 0 else { return }
                for index in 0..<min(count, 64) {
                    let name = String(cString: nameBase.advanced(by: index * 64))
                    let value = valueBase[index]
                    guard !name.isEmpty, value.isFinite, value > 1, value < 115 else { continue }
                    guard let category = hidCategory(for: name) else { continue }
                    hidGroups[category, default: []].append(Double(value))
                }
            }
        }
        let hidCPU = hidGroups[.cpu] ?? []
        let hidGPU = hidGroups[.gpu] ?? []
        let hidSSD = hidGroups[.ssd] ?? []
        let hidBattery = hidGroups[.battery] ?? []
        let hidWiFi = hidGroups[.wifi] ?? []
        let hidPMU = hidGroups[.pmu] ?? []

        let cpuValues = smcCPU.isEmpty ? hidCPU : smcCPU
        let gpuValues = smcGPU.isEmpty ? hidGPU : smcGPU
        let cpuStats = averageAndMax(cpuValues)
        let gpuStats = averageAndMax(gpuValues)
        let ssd = hidSSD.isEmpty ? averageAndMax(smcSSD).average : averageAndMax(hidSSD).average
        let battery = smcBattery.isEmpty ? averageAndMax(hidBattery).average : averageAndMax(smcBattery).average
        let wifi = smcWiFi.isEmpty ? averageAndMax(hidWiFi).average : averageAndMax(smcWiFi).average
        let pmu = hidPMU.isEmpty ? averageAndMax(smcPMU).average : averageAndMax(hidPMU).average

        return ThermalSnapshot(
            cpuAverageC: cpuStats.average,
            cpuMaxC: cpuStats.max,
            gpuAverageC: gpuStats.average,
            gpuMaxC: gpuStats.max,
            ssdC: ssd,
            batteryC: battery,
            wifiC: wifi,
            pmuC: pmu,
            cpuReadings: cpuValues,
            gpuReadings: gpuValues
        )
    }

    private func readFans() -> [FanInfo] {
        guard let countByte = smc.read("FNum")?.uint8 else { return [] }
        let count = min(Int(countByte), 4)
        guard count > 0 else { return [] }
        var result: [FanInfo] = []
        for index in 0..<count {
            let prefix = "F\(index)"
            guard let actual = smc.read(prefix + "Ac")?.float,
                  let minimum = smc.read(prefix + "Mn")?.float,
                  let maximum = smc.read(prefix + "Mx")?.float,
                  actual.isFinite, minimum.isFinite, maximum.isFinite, maximum > 0 else {
                continue
            }
            let target = smc.read(prefix + "Tg")?.float ?? actual
            let mode = Int(smc.read(prefix + "Md")?.uint8 ?? 0)
            result.append(FanInfo(
                id: index,
                currentRPM: Double(actual),
                targetRPM: Double(target),
                minRPM: Double(minimum),
                maxRPM: Double(maximum),
                mode: mode
            ))
        }
        return result
    }

    // MARK: - IORegistry

    private struct BatteryRegistry {
        var soc: Int?
        var isCharging: Bool?
        var externalConnected: Bool?
        var fullyCharged: Bool?
        var notChargingReason: UInt32?
        var cycleCount: Int?
        var designCapacity: Int?
        var nominalCapacity: Int?
        var fullChargeCapacity: Int?
    }

    private func openBatteryService() -> io_service_t {
        if batteryService == 0 {
            batteryService = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        }
        return batteryService
    }

    private func property(_ key: String, service: io_service_t) -> Any? {
        guard service != 0,
              let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) else {
            return nil
        }
        return value.takeRetainedValue()
    }

    private func boolValue(_ value: Any?) -> Bool? {
        guard let number = value as? NSNumber else { return nil }
        return number.boolValue
    }

    private func intValue(_ value: Any?) -> Int? {
        guard let number = value as? NSNumber else { return nil }
        return number.intValue
    }

    private func readBatteryRegistry() -> BatteryRegistry {
        var result = BatteryRegistry()
        let service = openBatteryService()
        guard service != 0 else { return result }

        result.soc = intValue(property("CurrentCapacity", service: service))
        result.externalConnected = boolValue(property("ExternalConnected", service: service))
        result.fullyCharged = boolValue(property("FullyCharged", service: service))
        let directCharging = boolValue(property("IsCharging", service: service))
        result.cycleCount = intValue(property("CycleCount", service: service))

        if let charger = property("ChargerData", service: service) as? [String: Any] {
            if let value = boolValue(charger["IsCharging"]) {
                result.isCharging = value
            }
            if let number = charger["NotChargingReason"] as? NSNumber {
                result.notChargingReason = number.uint32Value
            }
        }
        if result.isCharging == nil {
            result.isCharging = directCharging
        }

        if let battery = property("BatteryData", service: service) as? [String: Any] {
            result.designCapacity = intValue(battery["DesignCapacity"])
            result.nominalCapacity = intValue(battery["NominalChargeCapacity"])
            result.fullChargeCapacity = intValue(battery["FullChargeCapacity"])
        }
        if result.nominalCapacity == nil {
            result.nominalCapacity = intValue(property("NominalChargeCapacity", service: service))
        }
        return result
    }

    // MARK: - Public IOPowerSources

    private func readPublicPowerSource() -> String? {
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return nil }
        guard let type = IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() else { return nil }
        return type as String
    }

    private func readAdapterInfo(now: Date) -> AdapterInfo {
        if let cached = lastAdapterInfo, now.timeIntervalSince(lastAdapterInfoAt) < 5 {
            return cached
        }
        var info = AdapterInfo()
        if let unmanaged = IOPSCopyExternalPowerAdapterDetails() {
            let details = unmanaged.takeRetainedValue() as NSDictionary
            if let number = details["Watts"] as? NSNumber { info.watts = number.intValue }
            if let number = details["AdapterVoltage"] as? NSNumber {
                info.voltage = number.doubleValue / 1000.0
            }
            if let number = details["Current"] as? NSNumber {
                info.current = number.doubleValue / 1000.0
            }
            if let number = details["AdapterID"] as? NSNumber { info.adapterID = number.intValue }
            if let number = details["FamilyCode"] as? NSNumber { info.familyCode = number.intValue }
            if let number = details["AdapterPowerTier"] as? NSNumber { info.powerTier = number.intValue }
            if let menu = details["UsbHvcMenu"] as? [[String: Any]] {
                var profiles: [AdapterProfile] = []
                for entry in menu {
                    let index = (entry["Index"] as? NSNumber)?.intValue ?? profiles.count
                    let maxVoltage = (entry["MaxVoltage"] as? NSNumber)?.doubleValue ?? 0
                    let maxCurrent = (entry["MaxCurrent"] as? NSNumber)?.doubleValue ?? 0
                    if maxVoltage > 0, maxCurrent > 0 {
                        profiles.append(AdapterProfile(
                            index: index,
                            maxVoltage: maxVoltage / 1000.0,
                            maxCurrent: maxCurrent / 1000.0))
                    }
                }
                info.profiles = profiles.sorted { $0.index < $1.index }
            }
        }
        lastAdapterInfo = info
        lastAdapterInfoAt = now
        return info
    }
}
