import XCTest
@testable import MachargeCore

final class PowerModelTests: XCTestCase {
    func testBatteryPowerSignConvention() {
        // Positive current = charging.
        XCTAssertEqual(PowerMath.batteryPower(voltage: 12.8, current: 1.75, smcB0AP: nil)!, 22.4, accuracy: 0.001)
        // Negative current = discharging.
        XCTAssertEqual(PowerMath.batteryPower(voltage: 12.2, current: -0.41, smcB0AP: nil)!, -5.002, accuracy: 0.001)
        // B0AP (mW -> W) is preferred when present.
        XCTAssertEqual(PowerMath.batteryPower(voltage: 12.8, current: 1.75, smcB0AP: 22.335)!, 22.335, accuracy: 0.0001)
    }

    func testSystemPowerConservation() {
        // Charging: adapter 28.1 W, battery +22.3 W => system 5.8 W.
        XCTAssertEqual(PowerMath.systemPower(adapterPower: 28.1, batteryPower: 22.3)!, 5.8, accuracy: 0.001)
        // Idle pass-through: adapter 5.1 W, battery 0 W => system 5.1 W.
        XCTAssertEqual(PowerMath.systemPower(adapterPower: 5.1, batteryPower: 0)!, 5.1, accuracy: 0.001)
        // Firmware drain: adapter 0.19 W, battery -5.0 W => system 5.19 W.
        XCTAssertEqual(PowerMath.systemPower(adapterPower: 0.19, batteryPower: -5.0)!, 5.19, accuracy: 0.001)
        // On battery: adapter 0 W, battery -6 W => system 6 W.
        XCTAssertEqual(PowerMath.systemPower(adapterPower: 0, batteryPower: -6)!, 6.0, accuracy: 0.001)
        // A transient negative raw value is clamped to zero.
        XCTAssertEqual(PowerMath.systemPower(adapterPower: 6.0, batteryPower: 7.0)!, 0.0, accuracy: 0.001)
    }

    func testClassification() {
        XCTAssertEqual(PowerMath.classify(
            adapterAttached: false, externalConnected: false, chieRaw: 0,
            adapterPower: 0, batteryPower: -6, isCharging: false), .onBattery)

        XCTAssertEqual(PowerMath.classify(
            adapterAttached: true, externalConnected: false, chieRaw: 0x08,
            adapterPower: 0.2, batteryPower: -5.5, isCharging: false), .adapterIsolated)

        XCTAssertEqual(PowerMath.classify(
            adapterAttached: true, externalConnected: true, chieRaw: 0,
            adapterPower: 28, batteryPower: 22, isCharging: true), .charging)

        XCTAssertEqual(PowerMath.classify(
            adapterAttached: true, externalConnected: true, chieRaw: 0,
            adapterPower: 0.19, batteryPower: -5.0, isCharging: false), .firmwareDrain)

        XCTAssertEqual(PowerMath.classify(
            adapterAttached: true, externalConnected: true, chieRaw: 0,
            adapterPower: 5.1, batteryPower: 0, isCharging: false), .acIdle)
    }

    func testNotChargingReasonHoldBit() {
        let holding = PowerSample(notChargingReason: 0x0100_0000)
        XCTAssertTrue(holding.isHoldingAtChargeLimit)
        XCTAssertFalse(holding.isDrainingToChargeLimit)

        let idle = PowerSample(notChargingReason: 0)
        XCTAssertFalse(idle.isHoldingAtChargeLimit)
    }

    func testAdapterContractSummary() {
        let adapter = AdapterInfo(watts: 45, voltage: 20.0, current: 2.25)
        XCTAssertEqual(adapter.contractSummary, "45 W USB-C PD contract")
        XCTAssertEqual(AdapterInfo().contractSummary, "No adapter contract")
    }

    func testBatteryHealthUsesNominalCapacity() {
        let sample = PowerSample(designCapacity: 5103, nominalCapacity: 4838, fullChargeCapacity: 4705)
        XCTAssertEqual(sample.batteryHealthPercent!, 94.8, accuracy: 0.1)
    }
}
