import Foundation
import Darwin

public enum HelperError: Error, LocalizedError, Equatable {
    case notInstalled
    case unreachable(String)
    case protocolError(String)
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .notInstalled: return "Root helper is not installed"
        case .unreachable(let message), .protocolError(let message), .rejected(let message): return message
        }
    }
}

/// Client for the optional root helper that owns writes to the single SMC key CHIE
/// and the kernel SleepDisabled switch (pmset disablesleep). Both are held only for
/// the duration of a short renewable lease.
public final class HelperClient {
    public static let defaultSocketPath = "/var/run/macharge-helper.sock"
    public static let installedBinaryPath = "/Library/PrivilegedHelperTools/com.macharge.helper"

    private let socketPath: String

    public init(socketPath: String? = nil) {
        if let socketPath {
            self.socketPath = socketPath
        } else if let environment = ProcessInfo.processInfo.environment["MACHARGE_HELPER_SOCKET"], !environment.isEmpty {
            self.socketPath = environment
        } else {
            self.socketPath = Self.defaultSocketPath
        }
    }

    public var isInstalledOnDisk: Bool {
        FileManager.default.isExecutableFile(atPath: Self.installedBinaryPath)
    }

    public func status() -> HelperState {
        do {
            let response = try request("STATUS")
            return parse(response)
        } catch {
            return HelperState(reachable: false, installed: isInstalledOnDisk, error: error.localizedDescription)
        }
    }

    public func hold(leaseSeconds: Int) throws -> HelperState {
        let response = try request("HOLD \(max(2, min(leaseSeconds, 60)))")
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper failed to inhibit adapter")
        }
        return state
    }

    public func ping(leaseSeconds: Int) throws -> HelperState {
        let response = try request("PING \(max(2, min(leaseSeconds, 60)))")
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper did not renew the adapter lease")
        }
        return state
    }

    public func release() throws -> HelperState {
        let response = try request("RELEASE")
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper failed to reconnect adapter")
        }
        return state
    }

    /// Holds the kernel SleepDisabled switch through the helper's renewable lease.
    /// This is what actually prevents lid-close sleep; it is released by the helper
    /// on expiry, or immediately by `sleepRelease()`.
    public func sleepHold(leaseSeconds: Int) throws -> HelperState {
        let response = try request("SLEEP 1 \(max(2, min(leaseSeconds, 60)))")
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper failed to hold SleepDisabled")
        }
        if !state.sleepCapable || state.sleepDisabled != true {
            throw HelperError.rejected("Helper did not confirm SleepDisabled=1")
        }
        return state
    }

    public func sleepRelease() throws -> HelperState {
        let response = try request("SLEEP 0")
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper failed to release SleepDisabled")
        }
        return state
    }

    /// Holds the manual fan target for all fans with a renewable lease.
    public func fanHold(rpm: Double, leaseSeconds: Int, force: Bool = false) throws -> HelperState {
        let response = try request(String(format: "FANHOLD %.1f %d %d", rpm, max(2, min(leaseSeconds, 60)), force ? 1 : 0))
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper failed to set fan speed")
        }
        return state
    }

    public func fanAuto() throws -> HelperState {
        let response = try request("FANAUTO")
        let state = parse(response)
        if response["ok"] as? Bool != true {
            throw HelperError.rejected(state.error ?? "Helper failed to restore automatic fans")
        }
        return state
    }

    private func parse(_ response: [String: Any]) -> HelperState {
        let ok = response["ok"] as? Bool ?? false
        let error = response["error"] as? String
        let sleepDisabled = (response["sleepDisabled"] as? NSNumber)?.boolValue
        let fanTarget = (response["fanTarget"] as? NSNumber)?.doubleValue
        return HelperState(
            reachable: true,
            installed: isInstalledOnDisk,
            holding: response["holding"] as? Bool ?? false,
            chieInhibited: (response["chie"] as? NSNumber)?.intValue != 0,
            acw: (response["acw"] as? NSNumber)?.intValue ?? 0,
            remainingLease: (response["lease"] as? NSNumber)?.intValue ?? 0,
            sleepDisabled: sleepDisabled,
            sleepCapable: response["sleepCapable"] as? Bool ?? false,
            sleepHeld: response["sleepHeld"] as? Bool ?? false,
            fanCapable: response["fanCapable"] as? Bool ?? false,
            fanHeld: response["fanHeld"] as? Bool ?? false,
            fanTargetRPM: fanTarget,
            error: ok ? nil : (error?.isEmpty == false ? error : "Helper rejected request")
        )
    }

    private func request(_ line: String) throws -> [String: Any] {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else {
            throw HelperError.unreachable("socket() failed: \(String(cString: strerror(errno)))")
        }
        defer { close(fd) }

        var timeout = timeval(tv_sec: 2, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))

        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let pathBytes = Array(socketPath.utf8)
        let maxPath = MemoryLayout.size(ofValue: address.sun_path)
        guard pathBytes.count < maxPath else {
            throw HelperError.unreachable("Helper socket path is too long")
        }
        withUnsafeMutableBytes(of: &address.sun_path) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            for (index, byte) in pathBytes.enumerated() {
                raw[index] = byte
            }
        }
        let connectResult = withUnsafePointer(to: &address) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { socketAddress in
                connect(fd, socketAddress, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else {
            let code = errno
            if code == ENOENT || code == ECONNREFUSED {
                throw HelperError.notInstalled
            }
            throw HelperError.unreachable("connect() failed: \(String(cString: strerror(code)))")
        }

        let payload = Array((line + "\n").utf8)
        var sent = 0
        while sent < payload.count {
            let result = payload.withUnsafeBytes { raw in
                send(fd, raw.baseAddress!.advanced(by: sent), payload.count - sent, 0)
            }
            if result <= 0 {
                throw HelperError.unreachable("send() failed: \(String(cString: strerror(errno)))")
            }
            sent += result
        }

        var response = [UInt8]()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while response.count < 8192 {
            let count = recv(fd, &buffer, buffer.count, 0)
            if count > 0 {
                for index in 0..<count {
                    if buffer[index] == 0x0A { break }
                    response.append(buffer[index])
                }
                if buffer.prefix(count).contains(0x0A) { break }
            } else if count == 0 {
                break
            } else {
                if errno == EINTR { continue }
                throw HelperError.unreachable("recv() failed: \(String(cString: strerror(errno)))")
            }
        }
        guard !response.isEmpty else {
            throw HelperError.protocolError("Helper closed the connection without a reply")
        }
        let data = Data(response)
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw HelperError.protocolError("Helper returned malformed JSON")
        }
        return object
    }
}
