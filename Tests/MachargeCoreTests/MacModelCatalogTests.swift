import XCTest
@testable import MachargeCore

final class MacModelCatalogTests: XCTestCase {
    func testKnownMacBookModelsMapToBoardFamilies() {
        let m2 = MacModelCatalog.profile(modelIdentifier: "Mac14,7", chipName: "Apple M2", fanCount: 1)
        XCTAssertEqual(m2.family, .singleFanPro13)
        XCTAssertEqual(m2.modelName, "MacBook Pro (13-inch, M2, 2022)")
        XCTAssertEqual(m2.shortChipName, "M2")

        let m1Pro14 = MacModelCatalog.profile(modelIdentifier: "MacBookPro18,3", chipName: "Apple M1 Pro", fanCount: 2)
        XCTAssertEqual(m1Pro14.family, .dualFan14)
        XCTAssertEqual(m1Pro14.shortChipName, "M1 Pro")

        let m4Pro16 = MacModelCatalog.profile(modelIdentifier: "Mac16,7", chipName: "Apple M4 Pro", fanCount: 2)
        XCTAssertEqual(m4Pro16.family, .dualFan16)

        let pro13FourPort = MacModelCatalog.profile(modelIdentifier: "MacBookPro16,2", chipName: "Intel Core i7", fanCount: 2)
        XCTAssertEqual(pro13FourPort.family, .dualFanCompact13)

        let airIntel = MacModelCatalog.profile(modelIdentifier: "MacBookAir9,1", chipName: "Intel Core i5", fanCount: 1)
        XCTAssertEqual(airIntel.family, .singleFanAir)

        let airM1 = MacModelCatalog.profile(modelIdentifier: "MacBookAir10,1", chipName: "Apple M1", fanCount: 0)
        XCTAssertEqual(airM1.family, .fanless)
    }

    func testUnknownModelsFallBackToDetectedFanCount() {
        XCTAssertEqual(
            MacModelCatalog.profile(modelIdentifier: "FutureMac1,1", chipName: "Apple M9", fanCount: 0).family,
            .fanless
        )
        XCTAssertEqual(
            MacModelCatalog.profile(modelIdentifier: "FutureMac1,1", chipName: "Apple M9", fanCount: 1).family,
            .singleFanPro13
        )
        XCTAssertEqual(
            MacModelCatalog.profile(modelIdentifier: "FutureMac1,1", chipName: "Apple M9", fanCount: 2).family,
            .dualFan14
        )
        XCTAssertEqual(
            MacModelCatalog.profile(modelIdentifier: "MacBookPro15,2", chipName: "Intel Core i7", fanCount: 2).family,
            .dualFanCompact13
        )
    }

    func testShortChipNameNormalization() {
        XCTAssertEqual(MacModelCatalog.shortChipName("Apple M2"), "M2")
        XCTAssertEqual(MacModelCatalog.shortChipName("Apple M1 Pro"), "M1 Pro")
        XCTAssertEqual(MacModelCatalog.shortChipName("Intel(R) Core(TM) i7-9750H CPU @ 2.60GHz"), "Core i7-9750H")
        XCTAssertEqual(MacModelCatalog.shortChipName("  "), "SoC")
    }
}
