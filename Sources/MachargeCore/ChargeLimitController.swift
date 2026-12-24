import Foundation
import CPowerUI

public enum ChargeLimitError: Error, LocalizedError, Equatable {
    case unavailable(String)
    case rejected(String)

    public var errorDescription: String? {
        switch self {
        case .unavailable(let message), .rejected(let message): return message
        }
    }
}

/// Native macOS Manual Charge Limit through the private PowerUI framework.
/// PowerUIAgent (running as root) owns the entitlement and enforces the limit.
public final class NativeChargeLimit {
    public init() {}

    public func status() -> MCLState {
        var raw = CMCLStatus()
        let rc = cmcl_get_status(&raw)
        let errorText = String(cString: cmcl_status_error(&raw))
        var available = raw.available
        let limits: [Int] = withUnsafeBytes(of: &available) { rawBuffer in
            let values = rawBuffer.bindMemory(to: Int32.self)
            return (0..<Int(raw.availableCount)).compactMap { index in
                index < values.count ? Int(values[index]) : nil
            }
        }
        let resolvedLimits = limits.isEmpty ? [80, 85, 90, 95, 100] : limits
        if rc != 0 {
            return MCLState(
                supported: raw.supported == 1,
                enabled: raw.enabled != 0,
                limit: Int(raw.limit),
                optimizedEnabled: raw.optimizedEnabled != 0,
                availableLimits: resolvedLimits,
                error: errorText.isEmpty ? "PowerUI unavailable" : errorText
            )
        }
        return MCLState(
            supported: raw.supported == 1,
            enabled: raw.enabled != 0,
            limit: Int(raw.limit),
            optimizedEnabled: raw.optimizedEnabled != 0,
            availableLimits: resolvedLimits,
            error: nil
        )
    }

    public func setLimit(_ limit: Int) throws {
        var errorBuffer = [CChar](repeating: 0, count: 256)
        let rc: Int32 = errorBuffer.withUnsafeMutableBufferPointer { buffer in
            cmcl_set_limit(Int32(limit), buffer.baseAddress, buffer.count)
        }
        if rc != 0 {
            throw ChargeLimitError.rejected(Self.string(fromCStringBuffer: errorBuffer))
        }
    }

    public func disable() throws {
        var errorBuffer = [CChar](repeating: 0, count: 256)
        let rc: Int32 = errorBuffer.withUnsafeMutableBufferPointer { buffer in
            cmcl_disable(buffer.baseAddress, buffer.count)
        }
        if rc != 0 {
            throw ChargeLimitError.rejected(Self.string(fromCStringBuffer: errorBuffer))
        }
    }

    private static func string(fromCStringBuffer buffer: [CChar]) -> String {
        let bytes = buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) }
        let text = String(decoding: bytes, as: UTF8.self)
        return text.isEmpty ? "PowerUI returned an unknown error" : text
    }
}
