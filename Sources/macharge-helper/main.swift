import Foundation
import Darwin
import IOKit
import CSMC

// macharge-helper
// The only privileged component in MacPowerFlow. It owns writes to CHIE
// (adapter input inhibit: 0x08 = disconnected, 0x00 = connected), the SMC fan
// target/mode keys (F<n>Md / F<n>Tg) under a renewable lease, and the kernel
// SleepDisabled switch. Each is held only for a short renewable lease; on app
// crash, lease expiry, unplug, or helper restart CHIE is restored to 0x00,
// fans return to automatic mode, and SleepDisabled is cleared only if owned.
//
// It also owns the kernel SleepDisabled switch (pmset -a disablesleep), because plain power
// assertions do not override lid-close sleep on a MacBook. That switch is held with the same
// kind of renewable lease and is never cleared if it was already on before the helper set it.

private let defaultSocketPath = "/var/run/macharge-helper.sock"
private let sleepOwnedMarkerPath = "/var/run/macharge-helper.sleep-owned"
private let leaseClamp = 2...60

private func logLine(_ message: String) {
    let formatter = ISO8601DateFormatter()
    fputs("[\(formatter.string(from: Date()))] [macharge-helper] \(message)\n", stderr)
}

private func readSleepDisabledFlag() -> Bool? {
    let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
    guard service != 0 else { return nil }
    defer { IOObjectRelease(service) }
    guard let value = IORegistryEntryCreateCFProperty(
        service, "SleepDisabled" as CFString, kCFAllocatorDefault, 0
    )?.takeRetainedValue() else {
        return nil
    }
    return (value as? NSNumber)?.boolValue
}

final class HelperEngine {
    private var connection: UInt32 = 0
    private var holding = false
    private var deadlineNanoseconds: UInt64 = 0
    private var sleepHeld = false
    private var sleepDeadlineNanoseconds: UInt64 = 0
    private var sleepOwned = false
    private var fanHeld = false
    private var fanDeadlineNanoseconds: UInt64 = 0
    private var fanTargetRPM: Double = 0
    private var lastFanReassertLog: UInt64 = 0
    private var lastError = ""

    init() {
        connection = csmc_open()
        if connection == 0 {
            lastError = "AppleSMC user client unavailable"
            logLine(lastError)
        } else if chieValue() != nil {
            // Always begin from the connected state, even after a crash or reboot.
            if setAdapter(disconnected: false) {
                logLine("started; CHIE present; adapter connected")
            } else {
                logLine("started; initial CHIE=0x00 write failed: \(lastError)")
            }
        } else {
            logLine("started; CHIE key is absent on this Mac")
        }
        if FileManager.default.fileExists(atPath: sleepOwnedMarkerPath) {
            sleepOwned = true
            sleepHeld = true
            sleepDeadlineNanoseconds = DispatchTime.now().uptimeNanoseconds + 15_000_000_000
            logLine("sleep ownership marker found; awaiting app renewal")
        }
    }

    deinit {
        if holding {
            _ = setAdapter(disconnected: false)
        }
        if connection != 0 {
            csmc_close(connection)
        }
    }

    var smcAvailable: Bool { connection != 0 }

    func readKey(_ key: String) -> CSMCValue? {
        guard connection != 0, key.utf8.count == 4 else { return nil }
        var value = CSMCValue()
        let status = key.withCString { pointer in
            csmc_read(connection, pointer, &value)
        }
        guard status == 0, value.present != 0 else { return nil }
        return value
    }

    func chieValue() -> UInt8? {
        guard let value = readKey("CHIE"), value.dataSize == 1 else { return nil }
        return value.bytes.0
    }

    func acwValue() -> Int {
        guard let value = readKey("AC-W"), value.dataSize == 1 else { return 0 }
        return Int(Int8(bitPattern: value.bytes.0))
    }

    @discardableResult
    func setAdapter(disconnected: Bool) -> Bool {
        guard connection != 0 else {
            lastError = "AppleSMC user client unavailable"
            return false
        }
        guard let before = chieValue() else {
            lastError = "CHIE key is absent or unreadable"
            return false
        }
        let target: UInt8 = disconnected ? 0x08 : 0x00
        var bytes = target
        let status = "CHIE".withCString { keyPointer in
            withUnsafeBytes(of: &bytes) { buffer in
                csmc_write(connection, keyPointer, buffer.bindMemory(to: UInt8.self).baseAddress, 1)
            }
        }
        if status != 0 {
            let code = UInt32(bitPattern: status)
            lastError = String(format: "CHIE write failed: 0x%08x (%@), before=0x%02x",
                               code, String(cString: csmc_status_string(status)), before)
            return false
        }
        usleep(80_000)
        guard let after = chieValue(), after == target else {
            lastError = String(format: "CHIE readback mismatch: expected 0x%02x, got %@",
                               target, chieValue().map { String(format: "0x%02x", $0) } ?? "unreadable")
            return false
        }
        lastError = ""
        return true
    }

    // MARK: - Fan control (SMC F* keys)

    private func readFloatKey(_ key: String) -> Double? {
        guard let value = readKey(key), value.dataSize == 4 else { return nil }
        let bits = UInt32(value.bytes.0)
            | (UInt32(value.bytes.1) << 8)
            | (UInt32(value.bytes.2) << 16)
            | (UInt32(value.bytes.3) << 24)
        return Double(Float(bitPattern: bits))
    }

    private func readU8Key(_ key: String) -> UInt8? {
        guard let value = readKey(key), value.dataSize >= 1 else { return nil }
        return value.bytes.0
    }

    @discardableResult
    private func writeBytes(_ key: String, bytes: [UInt8]) -> Int32 {
        guard connection != 0, key.utf8.count == 4, !bytes.isEmpty else { return -1 }
        return key.withCString { keyPointer in
            bytes.withUnsafeBufferPointer { buffer in
                csmc_write(connection, keyPointer, buffer.baseAddress, UInt32(bytes.count))
            }
        }
    }

    private func writeFloatKey(_ key: String, value: Float) -> Bool {
        var mutable = value
        let bytes = withUnsafeBytes(of: &mutable) { Array($0) }
        let status = writeBytes(key, bytes: bytes)
        if status != 0 {
            lastError = String(format: "%@ write failed: 0x%08x", key, UInt32(bitPattern: status))
            return false
        }
        return true
    }

    private func fanKey(_ index: Int, _ suffix: String) -> String {
        "F\(index)\(suffix)"
    }

    private func fanCount() -> Int {
        Int(readU8Key("FNum") ?? 0)
    }

    private func setFanMode(_ index: Int, manual: Bool) -> Bool {
        let key = fanKey(index, "Md")
        let target: UInt8 = manual ? 1 : 0
        if readU8Key(key) == target { return true }
        let status = writeBytes(key, bytes: [target])
        if status != 0 {
            lastError = String(format: "%@ write failed: 0x%08x", key, UInt32(bitPattern: status))
            return false
        }
        for _ in 0..<6 {
            usleep(80_000)
            if readU8Key(key) == target { return true }
        }
        lastError = "\(key) readback mismatch (expected \(target), got \(String(describing: readU8Key(key))))"
        return false
    }

    private func applyFanTarget(_ rpm: Double) -> Bool {
        let count = fanCount()
        guard count > 0 else {
            lastError = "No fans detected on this Mac"
            return false
        }
        var applied = 0
        for index in 0..<min(count, 8) {
            guard let minimum = readFloatKey(fanKey(index, "Mn")),
                  let maximum = readFloatKey(fanKey(index, "Mx")),
                  maximum > 0 else {
                lastError = "Fan \(index) min/max unavailable"
                return false
            }
            let clamped = Float(min(max(rpm, minimum), maximum))
            let modeKey = fanKey(index, "Md")
            let targetKey = fanKey(index, "Tg")
            if readU8Key(modeKey) != 1, !setFanMode(index, manual: true) {
                return false
            }
            let before = readFloatKey(targetKey)
            if before == nil || abs((before ?? 0) - Double(clamped)) > 0.5 {
                if !writeFloatKey(targetKey, value: clamped) { return false }
            }
            var verified = false
            for _ in 0..<6 {
                usleep(80_000)
                if readU8Key(modeKey) == 1,
                   let after = readFloatKey(targetKey),
                   abs(after - Double(clamped)) <= 1.5 {
                    verified = true
                    break
                }
            }
            guard verified else {
                lastError = String(format: "Fan %d readback mismatch (mode=%@ target=%@)", index,
                                   String(describing: readU8Key(modeKey)),
                                   String(describing: readFloatKey(targetKey)))
                return false
            }
            applied += 1
        }
        return applied > 0
    }

    /// True when every fan is in manual mode at the clamped target RPM.
    /// Another fan utility (for example Macs Fan Control) can rewrite F0Md/F0Tg
    /// behind our back; the maintain loop uses this to reassert the held target.
    private func fanStateMatchesTarget(_ rpm: Double) -> Bool {
        let count = fanCount()
        guard count > 0 else { return false }
        for index in 0..<min(count, 8) {
            let modeKey = fanKey(index, "Md")
            let targetKey = fanKey(index, "Tg")
            guard readU8Key(modeKey) == 1 else { return false }
            guard let minimum = readFloatKey(fanKey(index, "Mn")),
                  let maximum = readFloatKey(fanKey(index, "Mx")),
                  maximum > 0,
                  let target = readFloatKey(targetKey) else {
                return false
            }
            let clamped = Float(min(max(rpm, minimum), maximum))
            if abs(target - Double(clamped)) > 1.5 {
                return false
            }
        }
        return true
    }

    @discardableResult
    func fanAutoAll() -> Bool {
        let count = fanCount()
        guard count > 0 else {
            lastError = "No fans detected on this Mac"
            return false
        }
        for index in 0..<min(count, 8) {
            let key = fanKey(index, "Md")
            if readU8Key(key) == 0 { continue }
            let status = writeBytes(key, bytes: [0])
            if status != 0 {
                lastError = String(format: "%@ write failed: 0x%08x", key, UInt32(bitPattern: status))
                return false
            }
        }
        for _ in 0..<6 {
            usleep(80_000)
            var allAuto = true
            for index in 0..<min(count, 8) where readU8Key(fanKey(index, "Md")) != 0 {
                allAuto = false
                break
            }
            if allAuto {
                lastError = ""
                return true
            }
        }
        lastError = "Fans did not return to automatic mode"
        return false
    }

    func restoreFansOnShutdown() {
        guard fanHeld else { return }
        let ok = fanAutoAll()
        fanHeld = false
        fanDeadlineNanoseconds = 0
        logLine(ok ? "shutdown: fans restored to automatic" : "shutdown: fan restore failed: \(lastError)")
    }

    func statusJSON(ok: Bool = true, overrideError: String? = nil) -> [String: Any] {
        let now = DispatchTime.now().uptimeNanoseconds
        let remaining: Int
        if holding && deadlineNanoseconds > now {
            remaining = Int((deadlineNanoseconds - now + 999_999_999) / 1_000_000_000)
        } else {
            remaining = 0
        }
        let chie = chieValue()
        let errorText = overrideError ?? (ok ? "" : lastError)
        return [
            "ok": ok,
            "holding": holding,
            "lease": remaining,
            "chie": chie.map { Int($0) } ?? -1,
            "acw": acwValue(),
            "smc": smcAvailable,
            "sleepCapable": true,
            "sleepDisabled": readSleepDisabledFlag() ?? false,
            "sleepHeld": sleepHeld,
            "sleepOwned": sleepOwned,
            "fanCapable": true,
            "fanHeld": fanHeld,
            "fanTarget": fanTargetRPM,
            "error": errorText,
        ]
    }

    func handle(commandLine: String) -> [String: Any] {
        let parts = commandLine.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        guard let rawCommand = parts.first else {
            return statusJSON(ok: false, overrideError: "empty command")
        }
        let command = rawCommand.uppercased()
        let now = DispatchTime.now().uptimeNanoseconds

        switch command {
        case "STATUS":
            return statusJSON()

        case "HOLD":
            let seconds = clampLease(parts.dropFirst().first)
            if !setAdapter(disconnected: true) {
                holding = false
                return statusJSON(ok: false)
            }
            holding = true
            deadlineNanoseconds = now &+ UInt64(seconds) * 1_000_000_000
            logLine("adapter inhibited (CHIE=0x08), lease \(seconds)s")
            return statusJSON()

        case "PING":
            let seconds = clampLease(parts.dropFirst().first)
            guard holding else {
                return statusJSON(ok: false, overrideError: "no active hold to renew")
            }
            deadlineNanoseconds = now &+ UInt64(seconds) * 1_000_000_000
            return statusJSON()

        case "RELEASE":
            let ok = setAdapter(disconnected: false)
            holding = false
            deadlineNanoseconds = 0
            logLine(ok ? "adapter reconnected (CHIE=0x00)" : "adapter reconnect failed: \(lastError)")
            return statusJSON(ok: ok)

        case "SLEEP":
            let argument = parts.dropFirst().first?.lowercased() ?? ""
            if argument == "1" || argument == "on" {
                let seconds = clampLease(parts.dropFirst(2).first)
                guard let current = readSleepDisabledFlag() else {
                    return statusJSON(ok: false, overrideError: "SleepDisabled property unavailable")
                }
                let wasHeld = sleepHeld
                if !current {
                    if !setSleepDisabled(true) {
                        sleepHeld = false
                        return statusJSON(ok: false)
                    }
                    if !sleepOwned {
                        sleepOwned = true
                        FileManager.default.createFile(
                            atPath: sleepOwnedMarkerPath,
                            contents: Data("1".utf8),
                            attributes: [.posixPermissions: 0o600]
                        )
                    }
                    logLine("SleepDisabled=1 set by helper")
                }
                sleepHeld = true
                sleepDeadlineNanoseconds = now &+ UInt64(seconds) * 1_000_000_000
                if !wasHeld {
                    logLine("holding SleepDisabled (lease \(seconds)s, owned=\(sleepOwned))")
                }
                return statusJSON()
            } else if argument == "0" || argument == "off" {
                let ok = releaseSleepOwnedIfNeeded()
                let wasHeld = sleepHeld
                sleepHeld = false
                sleepDeadlineNanoseconds = 0
                if wasHeld || ok {
                    logLine(ok ? "SleepDisabled hold released" : "SleepDisabled release failed: \(lastError)")
                }
                return statusJSON(ok: ok, overrideError: ok ? nil : lastError)
            } else {
                return statusJSON(ok: false, overrideError: "SLEEP expects 1 or 0")
            }

        case "FANHOLD":
            guard let rpmText = parts.dropFirst().first, let rpm = Double(rpmText), rpm.isFinite else {
                return statusJSON(ok: false, overrideError: "FANHOLD expects an RPM value")
            }
            let seconds = clampLease(parts.dropFirst(2).first)
            let force = (parts.dropFirst(3).first ?? "0") == "1"
            let targetChanged = !fanHeld || abs(fanTargetRPM - rpm) >= 0.5
            let needsApply = targetChanged || force || !fanStateMatchesTarget(rpm)
            if needsApply {
                if !applyFanTarget(rpm) {
                    let failure = lastError
                    _ = fanAutoAll()
                    fanHeld = false
                    fanDeadlineNanoseconds = 0
                    return statusJSON(ok: false, overrideError: failure.isEmpty ? "Fan target failed" : failure)
                }
                if targetChanged {
                    logLine(String(format: "fan manual target %.0f RPM", rpm))
                }
                fanTargetRPM = rpm
            }
            fanHeld = true
            fanDeadlineNanoseconds = now &+ UInt64(seconds) * 1_000_000_000
            return statusJSON()

        case "FANAUTO":
            let wasHeld = fanHeld
            let ok = fanAutoAll()
            fanHeld = false
            fanDeadlineNanoseconds = 0
            if wasHeld || !ok {
                logLine(ok ? "fans restored to automatic" : "fan auto restore failed: \(lastError)")
            }
            return statusJSON(ok: ok, overrideError: ok ? nil : lastError)

        case "SHUTDOWN":
            let ok = setAdapter(disconnected: false)
            holding = false
            deadlineNanoseconds = 0
            return statusJSON(ok: ok)

        default:
            return statusJSON(ok: false, overrideError: "unknown command")
        }
    }

    private func setSleepDisabled(_ disabled: Bool) -> Bool {
        if let current = readSleepDisabledFlag(), current == disabled {
            lastError = ""
            return true
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/pmset")
        process.arguments = ["-a", "disablesleep", disabled ? "1" : "0"]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
        } catch {
            lastError = "pmset launch failed: \(error.localizedDescription)"
            return false
        }
        process.waitUntilExit()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        let output = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        for _ in 0..<10 {
            usleep(100_000)
            if readSleepDisabledFlag() == disabled {
                lastError = ""
                return true
            }
        }
        lastError = "pmset disablesleep \(disabled ? 1 : 0) did not confirm"
            + (output.isEmpty ? " (status \(process.terminationStatus))" : ": \(output)")
        return false
    }

    @discardableResult
    private func releaseSleepOwnedIfNeeded() -> Bool {
        guard sleepOwned else { return true }
        guard setSleepDisabled(false) else { return false }
        sleepOwned = false
        try? FileManager.default.removeItem(atPath: sleepOwnedMarkerPath)
        return true
    }

    private func clampLease(_ text: String?) -> Int {
        let requested = Int(text ?? "") ?? 12
        return min(max(requested, leaseClamp.lowerBound), leaseClamp.upperBound)
    }

    /// Called from the main loop every 200 ms.
    func maintain() {
        let now = DispatchTime.now().uptimeNanoseconds
        if holding {
            if now >= deadlineNanoseconds {
                _ = setAdapter(disconnected: false)
                holding = false
                deadlineNanoseconds = 0
                logLine("lease expired; adapter reconnected")
            } else if acwValue() <= 0 {
                _ = setAdapter(disconnected: false)
                holding = false
                deadlineNanoseconds = 0
                logLine("adapter unplugged; CHIE cleared and hold released")
            }
        }
        if sleepHeld && now >= sleepDeadlineNanoseconds {
            let ok = releaseSleepOwnedIfNeeded()
            sleepHeld = false
            sleepDeadlineNanoseconds = 0
            logLine(ok ? "sleep lease expired; SleepDisabled restored" : "sleep lease expired; restore failed: \(lastError)")
        }
        if fanHeld {
            if now >= fanDeadlineNanoseconds {
                let ok = fanAutoAll()
                fanHeld = false
                fanDeadlineNanoseconds = 0
                logLine(ok ? "fan lease expired; automatic restored" : "fan lease expired; restore failed: \(lastError)")
            } else if !fanStateMatchesTarget(fanTargetRPM) {
                // Some fan utilities rewrite F0Md/F0Tg after their own schedule.
                // Reassert our leased target so manual control actually sticks.
                let ok = applyFanTarget(fanTargetRPM)
                if now >= (lastFanReassertLog &+ 2_000_000_000) {
                    lastFanReassertLog = now
                    if ok {
                        logLine(String(format: "fan target %.0f RPM reasserted after external override", fanTargetRPM))
                    } else {
                        logLine("fan target reassert failed: \(lastError)")
                    }
                }
            }
        }
    }
}

// MARK: - Socket server

private func parseArguments() -> String {
    let args = CommandLine.arguments
    if let index = args.firstIndex(of: "--socket"), index + 1 < args.count {
        return args[index + 1]
    }
    return defaultSocketPath
}

private func writeAll(fd: Int32, data: Data) {
    data.withUnsafeBytes { raw in
        guard let base = raw.bindMemory(to: UInt8.self).baseAddress else { return }
        var offset = 0
        while offset < raw.count {
            let written = send(fd, base.advanced(by: offset), raw.count - offset, 0)
            if written <= 0 {
                if errno == EINTR { continue }
                break
            }
            offset += written
        }
    }
}

private func readLine(fd: Int32, maxLength: Int = 512) -> String? {
    var bytes: [UInt8] = []
    var buffer = [UInt8](repeating: 0, count: 128)
    while bytes.count < maxLength {
        let count = recv(fd, &buffer, buffer.count, 0)
        if count > 0 {
            for index in 0..<count {
                if buffer[index] == 0x0A {
                    return String(decoding: bytes, as: UTF8.self)
                }
                if buffer[index] != 0x0D {
                    bytes.append(buffer[index])
                }
            }
        } else if count == 0 {
            break
        } else if errno == EINTR {
            continue
        } else {
            break
        }
    }
    return bytes.isEmpty ? nil : String(decoding: bytes, as: UTF8.self)
}

private func sendJSON(fd: Int32, object: [String: Any]) {
    guard let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]) else {
        return
    }
    var line = data
    line.append(0x0A)
    writeAll(fd: fd, data: line)
}

private let socketPath = parseArguments()
private let engine = HelperEngine()
private var stopRequested = false

signal(SIGPIPE, SIG_IGN)
signal(SIGTERM, SIG_IGN)
signal(SIGINT, SIG_IGN)
var signalSources: [DispatchSourceSignal] = []
for signalNumber in [SIGTERM, SIGINT] {
    let source = DispatchSource.makeSignalSource(signal: signalNumber, queue: .global())
    source.setEventHandler {
        stopRequested = true
    }
    source.resume()
    signalSources.append(source)
}

// Create listening socket.
let listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
guard listenFD >= 0 else {
    logLine("socket() failed: \(String(cString: strerror(errno)))")
    exit(1)
}

var address = sockaddr_un()
address.sun_family = sa_family_t(AF_UNIX)
let pathBytes = Array(socketPath.utf8)
let sunPathSize = MemoryLayout.size(ofValue: address.sun_path)
guard pathBytes.count < sunPathSize else {
    logLine("socket path too long: \(socketPath)")
    exit(1)
}
withUnsafeMutableBytes(of: &address.sun_path) { raw in
    raw.initializeMemory(as: UInt8.self, repeating: 0)
    for (index, byte) in pathBytes.enumerated() {
        raw[index] = byte
    }
}
unlink(socketPath)
let bindResult = withUnsafePointer(to: &address) { pointer in
    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
        bind(listenFD, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
    }
}
guard bindResult == 0 else {
    logLine("bind(\(socketPath)) failed: \(String(cString: strerror(errno)))")
    exit(1)
}
chmod(socketPath, 0o660)
if geteuid() == 0, let admin = getgrnam("admin") {
    chown(socketPath, 0, admin.pointee.gr_gid)
}
guard listen(listenFD, 8) == 0 else {
    logLine("listen() failed: \(String(cString: strerror(errno)))")
    exit(1)
}
logLine("listening on \(socketPath) (uid \(geteuid()))")

// Main loop: poll for clients, enforce the lease, watch for unplug.
while !stopRequested {
    engine.maintain()

    var descriptor = pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0)
    let pollResult = poll(&descriptor, 1, 200)
    if pollResult > 0 && (descriptor.revents & Int16(POLLIN)) != 0 {
        let client = accept(listenFD, nil, nil)
        if client >= 0 {
            var timeout = timeval(tv_sec: 1, tv_usec: 0)
            setsockopt(client, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            if let line = readLine(fd: client) {
                let response = engine.handle(commandLine: line)
                sendJSON(fd: client, object: response)
                if line.uppercased().hasPrefix("SHUTDOWN") {
                    close(client)
                    break
                }
            }
            close(client)
        }
    } else if pollResult < 0 && errno != EINTR {
        logLine("poll() failed: \(String(cString: strerror(errno)))")
        usleep(200_000)
    }
}

// Orderly shutdown always restores fans and reconnects the adapter.
engine.restoreFansOnShutdown()
if engine.smcAvailable {
    let release = engine.handle(commandLine: "RELEASE")
    logLine("shutdown: \(release["ok"] as? Bool == true ? "adapter reconnected" : "release failed")")
}
close(listenFD)
unlink(socketPath)
logLine("stopped")
