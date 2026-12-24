import Foundation

/// Logic-board layout families for MacBook models with cooling fans, derived from
/// public teardown layouts (iFixit):
/// - 13-inch single-fan Pro: 13" M1/M2 and 2018–2020 two-port Intel models
/// - 13-inch compact dual-fan Pro: 13" 2020 four-port Intel
/// - 15-inch dual-fan Pro: 15" 2018–2019 Intel
/// - 14-inch dual-fan Pro: 14" 2021+ Apple Silicon
/// - 16-inch dual-fan Pro: 16" 2019 Intel and 16" 2021+ Apple Silicon
/// - 13-inch single-fan Air: 2018–2020 Intel MacBook Air
/// - fanless: MacBook Air M1+ and 12-inch MacBook
public enum ThermalBoardFamily: String, Codable, Sendable {
    case singleFanPro13
    case dualFanCompact13
    case dualFan15
    case dualFan14
    case dualFan16
    case singleFanAir
    case fanless

    public var layoutName: String {
        switch self {
        case .singleFanPro13: return "13″ single-fan layout"
        case .dualFanCompact13: return "13″ dual-fan layout"
        case .dualFan15: return "15″ dual-fan layout"
        case .dualFan14: return "14″ dual-fan layout"
        case .dualFan16: return "16″ dual-fan layout"
        case .singleFanAir: return "13″ Air single-fan layout"
        case .fanless: return "fanless layout"
        }
    }

    public var isDualFan: Bool {
        switch self {
        case .dualFanCompact13, .dualFan15, .dualFan14, .dualFan16: return true
        default: return false
        }
    }
}

/// Resolved hardware description for the Thermal board view. It is built from
/// the detected model identifier, CPU brand string, and live SMC fan count — never
/// from a single hard-coded model.
public struct ThermalBoardProfile: Equatable, Sendable {
    public let modelIdentifier: String
    public let modelName: String
    public let chipName: String
    public let shortChipName: String
    public let family: ThermalBoardFamily
    public let detectedFanCount: Int

    public init(
        modelIdentifier: String,
        modelName: String,
        chipName: String,
        shortChipName: String,
        family: ThermalBoardFamily,
        detectedFanCount: Int
    ) {
        self.modelIdentifier = modelIdentifier
        self.modelName = modelName
        self.chipName = chipName
        self.shortChipName = shortChipName
        self.family = family
        self.detectedFanCount = detectedFanCount
    }
}

public enum MacModelCatalog {
    /// Marketing names for MacBook models from Apple Support / EveryMac / Stats.
    /// Model identifiers and names are a snapshot and fall back gracefully for
    /// models not listed.
    private static let names: [String: String] = [
        // MacBook Air (Intel models with fan, plus fanless models for completeness)
        "MacBookAir8,1": "MacBook Air (13-inch, Retina, 2018)",
        "MacBookAir8,2": "MacBook Air (13-inch, Retina, 2019)",
        "MacBookAir9,1": "MacBook Air (13-inch, Retina, 2020)",
        "MacBookAir10,1": "MacBook Air (13-inch, M1, 2020)",
        "Mac14,2": "MacBook Air (13-inch, M2, 2022)",
        "Mac14,15": "MacBook Air (15-inch, M2, 2023)",
        "Mac15,12": "MacBook Air (13-inch, M3, 2024)",
        "Mac15,13": "MacBook Air (15-inch, M3, 2024)",
        "Mac16,12": "MacBook Air (13-inch, M4, 2025)",
        "Mac16,13": "MacBook Air (15-inch, M4, 2025)",
        "Mac17,3": "MacBook Air (13-inch, M5, 2026)",
        "Mac17,4": "MacBook Air (15-inch, M5, 2026)",

        // MacBook (12-inch, fanless)
        "MacBook8,1": "MacBook (12-inch, 2015)",
        "MacBook9,1": "MacBook (12-inch, 2016)",
        "MacBook10,1": "MacBook (12-inch, 2017)",

        // MacBook Pro 13-inch (single fan, plus the 2020 four-port dual-fan model)
        "MacBookPro13,1": "MacBook Pro (13-inch, 2016, Two Thunderbolt 3 ports)",
        "MacBookPro13,2": "MacBook Pro (13-inch, 2016, Four Thunderbolt 3 ports)",
        "MacBookPro14,1": "MacBook Pro (13-inch, 2017, Two Thunderbolt 3 ports)",
        "MacBookPro14,2": "MacBook Pro (13-inch, 2017, Four Thunderbolt 3 ports)",
        "MacBookPro15,2": "MacBook Pro (13-inch, 2018/2019, Four Thunderbolt 3 ports)",
        "MacBookPro15,4": "MacBook Pro (13-inch, 2019, Two Thunderbolt 3 ports)",
        "MacBookPro16,2": "MacBook Pro (13-inch, 2020, Four Thunderbolt 3 ports)",
        "MacBookPro16,3": "MacBook Pro (13-inch, 2020, Two Thunderbolt 3 ports)",
        "MacBookPro17,1": "MacBook Pro (13-inch, M1, 2020)",
        "Mac14,7": "MacBook Pro (13-inch, M2, 2022)",

        // MacBook Pro 15-inch / 16-inch Intel (dual fan)
        "MacBookPro15,1": "MacBook Pro (15-inch, 2018)",
        "MacBookPro15,3": "MacBook Pro (15-inch, 2019)",
        "MacBookPro16,1": "MacBook Pro (16-inch, 2019)",
        "MacBookPro16,4": "MacBook Pro (16-inch, 2019)",

        // MacBook Pro 14-inch / 16-inch Apple Silicon (dual fan)
        "MacBookPro18,1": "MacBook Pro (16-inch, M1 Pro, 2021)",
        "MacBookPro18,2": "MacBook Pro (16-inch, M1 Max, 2021)",
        "MacBookPro18,3": "MacBook Pro (14-inch, M1 Pro, 2021)",
        "MacBookPro18,4": "MacBook Pro (14-inch, M1 Max, 2021)",
        "Mac14,5": "MacBook Pro (14-inch, M2 Max, 2023)",
        "Mac14,9": "MacBook Pro (14-inch, M2 Pro, 2023)",
        "Mac14,6": "MacBook Pro (16-inch, M2 Max, 2023)",
        "Mac14,10": "MacBook Pro (16-inch, M2 Pro, 2023)",
        "Mac15,3": "MacBook Pro (14-inch, M3, 2023)",
        "Mac15,6": "MacBook Pro (14-inch, M3 Pro, 2023)",
        "Mac15,8": "MacBook Pro (14-inch, M3 Max, 2023)",
        "Mac15,10": "MacBook Pro (14-inch, M3 Max, 2023)",
        "Mac15,7": "MacBook Pro (16-inch, M3 Pro, 2023)",
        "Mac15,9": "MacBook Pro (16-inch, M3 Max, 2023)",
        "Mac15,11": "MacBook Pro (16-inch, M3 Max, 2023)",
        "Mac16,1": "MacBook Pro (14-inch, M4, 2024)",
        "Mac16,6": "MacBook Pro (14-inch, M4 Max, 2024)",
        "Mac16,8": "MacBook Pro (14-inch, M4 Pro, 2024)",
        "Mac16,5": "MacBook Pro (16-inch, M4 Max, 2024)",
        "Mac16,7": "MacBook Pro (16-inch, M4 Pro, 2024)",
        "Mac17,2": "MacBook Pro (14-inch, M5, 2025)",
        "Mac17,7": "MacBook Pro (14-inch, M5 Max, 2026)",
        "Mac17,9": "MacBook Pro (14-inch, M5 Pro, 2026)",
        "Mac17,11": "MacBook Pro (14-inch, M5 Max, 2026)",
        "Mac17,13": "MacBook Pro (14-inch, M5 Pro, 2026)",
        "Mac17,6": "MacBook Pro (16-inch, M5 Max, 2026)",
        "Mac17,8": "MacBook Pro (16-inch, M5 Pro, 2026)",
        "Mac17,10": "MacBook Pro (16-inch, M5 Max, 2026)",
        "Mac17,12": "MacBook Pro (16-inch, M5 Pro, 2026)",
        "Mac18,1": "MacBook Pro (14-inch, M6, 2026)"
    ]

    private static let families: [String: ThermalBoardFamily] = [
        "MacBookAir8,1": .singleFanAir,
        "MacBookAir8,2": .singleFanAir,
        "MacBookAir9,1": .singleFanAir,
        "MacBookAir10,1": .fanless,
        "Mac14,2": .fanless,
        "Mac14,15": .fanless,
        "Mac15,12": .fanless,
        "Mac15,13": .fanless,
        "Mac16,12": .fanless,
        "Mac16,13": .fanless,
        "Mac17,3": .fanless,
        "Mac17,4": .fanless,
        "MacBook8,1": .fanless,
        "MacBook9,1": .fanless,
        "MacBook10,1": .fanless,

        "MacBookPro13,1": .singleFanPro13,
        "MacBookPro13,2": .singleFanPro13,
        "MacBookPro14,1": .singleFanPro13,
        "MacBookPro14,2": .singleFanPro13,
        "MacBookPro15,2": .singleFanPro13,
        "MacBookPro15,4": .singleFanPro13,
        "MacBookPro16,2": .dualFanCompact13,
        "MacBookPro16,3": .singleFanPro13,
        "MacBookPro17,1": .singleFanPro13,
        "Mac14,7": .singleFanPro13,

        "MacBookPro15,1": .dualFan15,
        "MacBookPro15,3": .dualFan15,
        "MacBookPro16,1": .dualFan16,
        "MacBookPro16,4": .dualFan16,

        "MacBookPro18,1": .dualFan16,
        "MacBookPro18,2": .dualFan16,
        "MacBookPro18,3": .dualFan14,
        "MacBookPro18,4": .dualFan14,
        "Mac14,5": .dualFan14,
        "Mac14,9": .dualFan14,
        "Mac14,6": .dualFan16,
        "Mac14,10": .dualFan16,
        "Mac15,3": .dualFan14,
        "Mac15,6": .dualFan14,
        "Mac15,8": .dualFan14,
        "Mac15,10": .dualFan14,
        "Mac15,7": .dualFan16,
        "Mac15,9": .dualFan16,
        "Mac15,11": .dualFan16,
        "Mac16,1": .dualFan14,
        "Mac16,6": .dualFan14,
        "Mac16,8": .dualFan14,
        "Mac16,5": .dualFan16,
        "Mac16,7": .dualFan16,
        "Mac17,2": .dualFan14,
        "Mac17,7": .dualFan14,
        "Mac17,9": .dualFan14,
        "Mac17,11": .dualFan14,
        "Mac17,13": .dualFan14,
        "Mac17,6": .dualFan16,
        "Mac17,8": .dualFan16,
        "Mac17,10": .dualFan16,
        "Mac17,12": .dualFan16,
        "Mac18,1": .dualFan14
    ]

    public static func marketingName(for identifier: String) -> String? {
        names[identifier]
    }

    public static func family(for identifier: String) -> ThermalBoardFamily? {
        families[identifier]
    }

    public static func shortChipName(_ raw: String) -> String {
        var value = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for token in ["(R)", "(TM)", "(tm)", " CPU", " Processor"] {
            value = value.replacingOccurrences(of: token, with: "")
        }
        value = value.replacingOccurrences(of: "Intel Core ", with: "Core ")
        value = value.replacingOccurrences(of: "Intel(R) Core(TM) ", with: "Core ")
        if let at = value.range(of: " @") {
            value = String(value[..<at.lowerBound])
        }
        if value.hasPrefix("Apple ") {
            value.removeFirst("Apple ".count)
        }
        let collapsed = value.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return collapsed.isEmpty ? "SoC" : collapsed
    }

    public static func profile(
        modelIdentifier: String,
        chipName: String,
        fanCount: Int
    ) -> ThermalBoardProfile {
        let identifier = modelIdentifier.isEmpty ? "Mac" : modelIdentifier
        let name = names[identifier] ?? fallbackName(for: identifier)
        var family = families[identifier] ?? inferredFamily(for: identifier, fanCount: fanCount)

        // Runtime fan count is the ultimate authority for fan presence. A model
        // listed as single-fan that exposes two fans (for example the 13-inch 2020
        // four-port Pro) gets the compact dual-fan layout.
        if fanCount >= 2, !family.isDualFan, family != .fanless {
            family = family == .singleFanPro13 ? .dualFanCompact13 : .dualFan14
        }
        if fanCount == 1, family == .fanless {
            family = .singleFanPro13
        }
        if fanCount >= 2, family == .fanless {
            family = .dualFan14
        }

        return ThermalBoardProfile(
            modelIdentifier: identifier,
            modelName: name,
            chipName: chipName.isEmpty ? "Apple Silicon" : chipName,
            shortChipName: shortChipName(chipName),
            family: family,
            detectedFanCount: fanCount
        )
    }

    private static func inferredFamily(for identifier: String, fanCount: Int) -> ThermalBoardFamily {
        if identifier.hasPrefix("MacBookAir") {
            return fanCount > 0 ? .singleFanAir : .fanless
        }
        if fanCount == 0 {
            return .fanless
        }
        if fanCount >= 2 {
            if identifier.contains("16,") || identifier.hasPrefix("Mac14,6") || identifier.hasPrefix("Mac14,10") ||
                identifier.hasPrefix("Mac15,7") || identifier.hasPrefix("Mac15,9") || identifier.hasPrefix("Mac15,11") ||
                identifier.hasPrefix("Mac16,5") || identifier.hasPrefix("Mac16,7") || identifier.hasPrefix("Mac17,6") ||
                identifier.hasPrefix("Mac17,8") || identifier.hasPrefix("Mac17,10") || identifier.hasPrefix("Mac17,12") {
                return .dualFan16
            }
            if identifier.contains("13,") {
                return .dualFanCompact13
            }
            return .dualFan14
        }
        return .singleFanPro13
    }

    private static func fallbackName(for identifier: String) -> String {
        if identifier.hasPrefix("MacBookPro") {
            return "MacBook Pro (\(identifier))"
        }
        if identifier.hasPrefix("MacBookAir") {
            return "MacBook Air (\(identifier))"
        }
        if identifier.hasPrefix("MacBook") {
            return "MacBook (\(identifier))"
        }
        if identifier.hasPrefix("Mac") {
            return "MacBook (\(identifier))"
        }
        return "MacBook"
    }
}
