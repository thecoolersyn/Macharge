import Foundation
import AppKit
import CoreGraphics
import Darwin
import IOKit
import IOKit.ps
import MachargeCore

struct DiagnosticAdapterInfo: Equatable {
    var present: Bool
    var watts: Int?
    var voltage: Double?
    var current: Double?
    var manufacturer: String?
    var serial: String?
}

struct DiagnosticStorageInfo: Equatable {
    var name: String
    var capacityBytes: Int64
    var freeBytes: Int64
    var fileSystem: String
    var mediumType: String
    var manufacturer: String
    var serial: String?
    var firmware: String?
}

struct DiagnosticDisplayInfo: Equatable {
    var name: String
    var sizeInches: String
    var panelResolution: String?
    var pixelWidth: Int
    var pixelHeight: Int
    var logicalWidth: Int
    var logicalHeight: Int
    var refreshRate: Double
    var scale: Double
}

struct DiagnosticSystemInfo: Equatable {
    var macOSVersion: String
    var build: String
    var kernel: String
    var architecture: String
    var modelName: String
    var modelIdentifier: String
    var chip: String
    var serial: String
    var hardwareUUID: String
    var physicalCores: Int
    var logicalCores: Int
    var performanceCores: Int
    var efficiencyCores: Int
    var memoryBytes: UInt64
    var pageSize: Int
    var batterySerial: String?
    var batteryCycles: Int
    var batteryHealthPercent: Double?
}

struct DiagnosticInfo {
    var system: DiagnosticSystemInfo
    var display: DiagnosticDisplayInfo
    var storage: DiagnosticStorageInfo
    var adapter: DiagnosticAdapterInfo
}

struct SSDSpeedResult: Equatable {
    var readMBps: Double
    var writeMBps: Double
    var bytesTested: Int
}

enum DiagnosticsReader {
    static func read() -> DiagnosticInfo {
        DiagnosticInfo(
            system: readSystem(),
            display: readDisplay(),
            storage: readStorage(),
            adapter: readAdapter()
        )
    }

    private static func sysctlString(_ name: String) -> String? {
        var size = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 0 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        return String(cString: buffer)
    }

    private static func sysctlInt(_ name: String) -> Int? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        guard sysctlbyname(name, &value, &size, nil, 0) == 0 else { return nil }
        return Int(value)
    }

    private static func platformExpertProperty(_ key: String) -> Any? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPlatformExpertDevice"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard let value = IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0) else {
            return nil
        }
        return value.takeRetainedValue()
    }

    private static func stringValue(_ value: Any?) -> String? {
        if let string = value as? String, !string.isEmpty { return string }
        return nil
    }

    private static func modelMarketingName(_ identifier: String) -> String {
        MacModelCatalog.marketingName(for: identifier)
            ?? {
                switch identifier {
                case "Mac14,5", "Mac14,9": return "MacBook Pro (14-inch)"
                case "Mac14,6", "Mac14,10": return "MacBook Pro (16-inch)"
                case "Mac14,2": return "MacBook Air (M2, 2022)"
                case "Mac14,15": return "MacBook Air (15-inch, M2, 2023)"
                case "MacBookPro18,3", "MacBookPro18,4": return "MacBook Pro (14-inch, 2021)"
                case "MacBookPro18,1", "MacBookPro18,2": return "MacBook Pro (16-inch, 2021)"
                default: return "Mac"
                }
            }()
    }

    private static func panelResolutionForModel(_ identifier: String) -> String? {
        switch identifier {
        case "Mac14,7": return "2560 × 1600"
        case "Mac14,2": return "2560 × 1664"
        case "Mac14,5", "Mac14,9", "MacBookPro18,3", "MacBookPro18,4": return "3024 × 1964"
        case "Mac14,6", "Mac14,10", "MacBookPro18,1", "MacBookPro18,2": return "3456 × 2234"
        case "Mac14,15": return "2880 × 1864"
        default: return nil
        }
    }

    private static func screenSizeForModel(_ identifier: String) -> String {
        switch identifier {
        case "Mac14,7": return "13.3″"
        case "Mac14,2": return "13.6″"
        case "Mac14,5", "Mac14,9", "MacBookPro18,3", "MacBookPro18,4": return "14.2″"
        case "Mac14,6", "Mac14,10", "MacBookPro18,1", "MacBookPro18,2": return "16.2″"
        case "Mac14,15": return "15.3″"
        default: return "—"
        }
    }

    private static func readSystem() -> DiagnosticSystemInfo {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let osVersion = "\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)"
        let modelIdentifier = sysctlString("hw.model") ?? stringValue(platformExpertProperty("model")) ?? "Mac"
        let serial = stringValue(platformExpertProperty("IOPlatformSerialNumber")) ?? "—"
        let uuid = stringValue(platformExpertProperty("IOPlatformUUID")) ?? "—"
        let physical = sysctlInt("hw.physicalcpu") ?? 0
        let logical = sysctlInt("hw.logicalcpu") ?? 0
        let perf = sysctlInt("hw.perflevel0.physicalcpu") ?? 0
        let eff = sysctlInt("hw.perflevel1.physicalcpu") ?? 0
        var memory: UInt64 = 0
        var memorySize = MemoryLayout<UInt64>.size
        sysctlbyname("hw.memsize", &memory, &memorySize, nil, 0)
        let pageSize = sysctlInt("hw.pagesize") ?? Int(getpagesize())

        var batterySerial: String?
        var cycles = 0
        var health: Double?
        if let battery = batteryProperties() {
            batterySerial = battery["Serial"] as? String
            cycles = (battery["CycleCount"] as? NSNumber)?.intValue ?? 0
            let batteryData = battery["BatteryData"] as? [String: Any]
            let design = ((batteryData?["DesignCapacity"] as? NSNumber)?.doubleValue ?? 0)
            let nominal = ((batteryData?["NominalChargeCapacity"] as? NSNumber)?.doubleValue ?? 0)
            if design > 0, nominal > 0 { health = nominal / design * 100 }
        }

        return DiagnosticSystemInfo(
            macOSVersion: osVersion,
            build: sysctlString("kern.osversion") ?? "—",
            kernel: sysctlString("kern.osrelease") ?? "—",
            architecture: sysctlString("hw.machine") ?? "arm64",
            modelName: modelMarketingName(modelIdentifier),
            modelIdentifier: modelIdentifier,
            chip: sysctlString("machdep.cpu.brand_string") ?? "Apple Silicon",
            serial: serial,
            hardwareUUID: uuid,
            physicalCores: physical,
            logicalCores: logical,
            performanceCores: perf,
            efficiencyCores: eff,
            memoryBytes: memory,
            pageSize: pageSize,
            batterySerial: batterySerial,
            batteryCycles: cycles,
            batteryHealthPercent: health
        )
    }

    private static func readDisplay() -> DiagnosticDisplayInfo {
        let screen = NSScreen.main
        let displayID = CGMainDisplayID()
        let mode = CGDisplayCopyDisplayMode(displayID)
        let pixelWidth = mode.map { Int($0.pixelWidth) } ?? Int((screen?.frame.width ?? 0) * (screen?.backingScaleFactor ?? 1))
        let pixelHeight = mode.map { Int($0.pixelHeight) } ?? Int((screen?.frame.height ?? 0) * (screen?.backingScaleFactor ?? 1))
        let logicalWidth = Int(screen?.frame.width ?? 0)
        let logicalHeight = Int(screen?.frame.height ?? 0)
        var refresh = mode?.refreshRate ?? 0
        if refresh <= 0 { refresh = Double(screen?.maximumFramesPerSecond ?? 60) }
        let model = sysctlString("hw.model") ?? ""
        return DiagnosticDisplayInfo(
            name: screen?.localizedName ?? "Built-in display",
            sizeInches: screenSizeForModel(model),
            panelResolution: panelResolutionForModel(model),
            pixelWidth: pixelWidth,
            pixelHeight: pixelHeight,
            logicalWidth: logicalWidth,
            logicalHeight: logicalHeight,
            refreshRate: refresh,
            scale: Double(screen?.backingScaleFactor ?? 2)
        )
    }

    private static func readAdapter() -> DiagnosticAdapterInfo {
        var watts: Int?
        var voltage: Double?
        var current: Double?
        var manufacturer: String?
        var serial: String?
        if let unmanaged = IOPSCopyExternalPowerAdapterDetails() {
            let details = unmanaged.takeRetainedValue() as NSDictionary
            if let number = details["Watts"] as? NSNumber { watts = number.intValue }
            if let number = details["AdapterVoltage"] as? NSNumber { voltage = number.doubleValue / 1000.0 }
            if let number = details["Current"] as? NSNumber { current = number.doubleValue / 1000.0 }
            for (key, value) in details {
                guard let key = key as? String, let string = value as? String, !string.isEmpty else { continue }
                let lower = key.lowercased()
                if lower.contains("serial") { serial = string }
                if lower.contains("manufacturer") || lower == "vendor" || lower == "vendor name" { manufacturer = string }
            }
        }
        if let battery = batteryProperties() {
            if let adapter = battery["AdapterDetails"] as? NSDictionary {
                if watts == nil { watts = (adapter["Watts"] as? NSNumber)?.intValue }
                if voltage == nil, let v = adapter["AdapterVoltage"] as? NSNumber { voltage = v.doubleValue / 1000.0 }
                if current == nil, let c = adapter["Current"] as? NSNumber { current = c.doubleValue / 1000.0 }
                for (key, value) in adapter {
                    guard let key = key as? String, let string = value as? String, !string.isEmpty else { continue }
                    let lower = key.lowercased()
                    if serial == nil, lower.contains("serial") { serial = string }
                    if manufacturer == nil, lower.contains("manufacturer") || lower == "vendor" || lower == "vendor name" { manufacturer = string }
                }
            }
        }
        return DiagnosticAdapterInfo(
            present: watts != nil || voltage != nil || current != nil,
            watts: watts,
            voltage: voltage,
            current: current,
            manufacturer: manufacturer,
            serial: serial
        )
    }

    private static func readStorage() -> DiagnosticStorageInfo {
        var name = "Internal SSD"
        var manufacturer = "Apple"
        var serial: String?
        var firmware: String?
        var medium = "SSD"

        let matching = IOServiceMatching("IOBlockStorageDevice")
        var iterator: io_iterator_t = 0
        if IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS {
            while case let service = IOIteratorNext(iterator), service != 0 {
                defer { IOObjectRelease(service) }
                if let props = properties(service),
                   let characteristics = props["Device Characteristics"] as? [String: Any] {
                    let product = (characteristics["Product Name"] as? String) ?? ""
                    if product.contains("Disk Image") || product.isEmpty { continue }
                    if !product.localizedCaseInsensitiveContains("SSD") && !product.localizedCaseInsensitiveContains("APPLE") {
                        continue
                    }
                    name = product
                    if let vendor = characteristics["Vendor Name"] as? String, !vendor.isEmpty {
                        manufacturer = vendor
                    } else if product.hasPrefix("APPLE") {
                        manufacturer = "Apple"
                    }
                    if let value = characteristics["Serial Number"] as? String, !value.isEmpty { serial = value }
                    if let value = characteristics["Product Revision Level"] as? String, !value.isEmpty { firmware = value }
                    if let value = characteristics["Medium Type"] as? String, !value.isEmpty { medium = value }
                    break
                }
            }
            IOObjectRelease(iterator)
        }

        let rootURL = URL(fileURLWithPath: "/")
        let values = try? rootURL.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey])
        let capacity = Int64(values?.volumeTotalCapacity ?? 0)
        let free = Int64(values?.volumeAvailableCapacityForImportantUsage ?? 0)
        var fileSystem = "APFS"
        var stat = statfs()
        if statfs("/", &stat) == 0 {
            fileSystem = withUnsafeBytes(of: &stat.f_fstypename) { raw in
                let bytes = raw.bindMemory(to: CChar.self)
                return String(cString: bytes.baseAddress!)
            }.uppercased()
        }
        return DiagnosticStorageInfo(
            name: name,
            capacityBytes: capacity,
            freeBytes: free,
            fileSystem: fileSystem,
            mediumType: medium,
            manufacturer: manufacturer,
            serial: serial,
            firmware: firmware
        )
    }

    private static func properties(_ service: io_service_t) -> [String: Any]? {
        var unmanaged: Unmanaged<CFMutableDictionary>?
        guard IORegistryEntryCreateCFProperties(service, &unmanaged, kCFAllocatorDefault, 0) == KERN_SUCCESS,
              let dictionary = unmanaged?.takeRetainedValue() as? [String: Any] else {
            return nil
        }
        return dictionary
    }

    private static func batteryProperties() -> [String: Any]? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        return properties(service)
    }
}

@MainActor
final class DiagnosticsModel: ObservableObject {
    @Published var info: DiagnosticInfo
    @Published var speedTestRunning = false
    @Published var speedTestResult: SSDSpeedResult?
    @Published var speedTestError: String?

    init() {
        info = DiagnosticsReader.read()
    }

    func refresh() {
        info = DiagnosticsReader.read()
    }

    func runSpeedTest() {
        guard !speedTestRunning else { return }
        speedTestRunning = true
        speedTestError = nil
        speedTestResult = nil
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try Self.measureSpeed()
                DispatchQueue.main.async {
                    self.speedTestResult = result
                    self.speedTestRunning = false
                }
            } catch {
                DispatchQueue.main.async {
                    self.speedTestError = error.localizedDescription
                    self.speedTestRunning = false
                }
            }
        }
    }

    private struct SpeedTestError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    private nonisolated static func measureSpeed() throws -> SSDSpeedResult {
        let bytes = 64 * 1024 * 1024
        let chunk = 1024 * 1024
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("macharge-ssd-\(UUID().uuidString)")
        let fd = open(url.path, O_CREAT | O_RDWR | O_TRUNC, S_IRUSR | S_IWUSR)
        guard fd >= 0 else { throw SpeedTestError(message: "Could not create temporary test file") }
        defer {
            close(fd)
            unlink(url.path)
        }
        _ = fcntl(fd, F_NOCACHE, 1)
        var buffer = [UInt8](repeating: 0x5A, count: chunk)
        let chunks = bytes / chunk

        let writeStart = CFAbsoluteTimeGetCurrent()
        for _ in 0..<chunks {
            let written = buffer.withUnsafeBytes { write(fd, $0.baseAddress, chunk) }
            if written != chunk { throw SpeedTestError(message: "SSD write test failed") }
        }
        let writeSeconds = max(0.0001, CFAbsoluteTimeGetCurrent() - writeStart)

        lseek(fd, 0, SEEK_SET)
        let readStart = CFAbsoluteTimeGetCurrent()
        var totalRead = 0
        while true {
            let count = buffer.withUnsafeMutableBytes { read(fd, $0.baseAddress, chunk) }
            if count <= 0 { break }
            totalRead += count
        }
        let readSeconds = max(0.0001, CFAbsoluteTimeGetCurrent() - readStart)
        if totalRead <= 0 { throw SpeedTestError(message: "SSD read test failed") }

        return SSDSpeedResult(
            readMBps: Double(totalRead) / readSeconds / 1_000_000,
            writeMBps: Double(bytes) / writeSeconds / 1_000_000,
            bytesTested: bytes
        )
    }
}

func formatBytes(_ bytes: Int64) -> String {
    let formatter = ByteCountFormatter()
    formatter.countStyle = .decimal
    formatter.allowedUnits = [.useGB, .useMB]
    return formatter.string(fromByteCount: bytes)
}

func formatBytesUInt(_ bytes: UInt64) -> String {
    formatBytes(Int64(clamping: bytes))
}
