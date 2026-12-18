import XCTest
@testable import LitheUI

final class BrightnessScaleTests: XCTestCase {

    private let floors: [Double] = [0.4, 0.3, 0.2]

    // MARK: The floor

    /// The promise the feature rests on: no level, on any kind of display, lets
    /// through less than the floor. A screen that can be dragged to black is a
    /// screen the user cannot find the slider on to drag it back.
    func testNothingGoesUnderTheFloor() {
        for floor in floors {
            for softwareOnly in [false, true] {
                for level in stride(from: -200.0, through: 200.0, by: 0.5) {
                    let factor = BrightnessScale.factor(level: level, floor: floor, softwareOnly: softwareOnly)
                    XCTAssertGreaterThanOrEqual(factor, floor - 1e-9, "level \(level), floor \(floor)")
                    XCTAssertLessThanOrEqual(factor, 1 + 1e-9, "level \(level), floor \(floor)")
                }
            }
        }
    }

    func testBacklightRangeLeavesThePictureAlone() {
        for level in stride(from: 0.0, through: 100.0, by: 1) {
            XCTAssertEqual(BrightnessScale.factor(level: level, floor: 0.3, softwareOnly: false), 1)
        }
    }

    func testBottomOfTheScaleIsExactlyTheFloor() {
        for floor in floors {
            let factor = BrightnessScale.factor(level: BrightnessScale.lowest, floor: floor, softwareOnly: false)
            XCTAssertEqual(factor, floor, accuracy: 1e-9)
        }
    }

    func testDarkeningIsMonotonic() {
        var previous = 0.0
        for level in stride(from: BrightnessScale.lowest, through: 0, by: 1) {
            let factor = BrightnessScale.factor(level: level, floor: 0.2, softwareOnly: false)
            XCTAssertGreaterThanOrEqual(factor, previous)
            previous = factor
        }
    }

    func testSoftwareOnlyDisplayUsesItsWholeRange() {
        XCTAssertEqual(BrightnessScale.factor(level: 100, floor: 0.3, softwareOnly: true), 1, accuracy: 1e-9)
        XCTAssertEqual(BrightnessScale.factor(level: 0, floor: 0.3, softwareOnly: true), 0.3, accuracy: 1e-9)
        XCTAssertEqual(BrightnessScale.factor(level: 50, floor: 0.3, softwareOnly: true), 0.65, accuracy: 1e-9)
    }

    // MARK: Backlight mapping

    /// Zero on the scale must not be zero on the built-in backlight: that
    /// switches the panel off.
    func testBuiltInBacklightNeverReachesZero() {
        let minimum = 1.0 / 64.0
        XCTAssertEqual(BrightnessScale.raw(fromPercent: 0, minimum: minimum), minimum, accuracy: 1e-12)
        XCTAssertGreaterThan(BrightnessScale.raw(fromPercent: -40, minimum: minimum), 0)
        XCTAssertEqual(BrightnessScale.raw(fromPercent: 100, minimum: minimum), 1, accuracy: 1e-12)
    }

    func testBacklightMappingRoundTrips() {
        for minimum in [0.0, 1.0 / 64.0] {
            for percent in stride(from: 0.0, through: 100.0, by: 6.25) {
                let raw = BrightnessScale.raw(fromPercent: percent, minimum: minimum)
                XCTAssertEqual(BrightnessScale.percent(fromRaw: raw, minimum: minimum), percent, accuracy: 1e-9)
            }
        }
    }

    func testBacklightBelowTheMinimumReadsAsZero() {
        XCTAssertEqual(BrightnessScale.percent(fromRaw: 0, minimum: 1.0 / 64.0), 0)
    }

    // MARK: Coming back

    func testSavedDarkeningReturnsWhileBacklightIsAtTheBottom() {
        XCTAssertEqual(BrightnessScale.restored(hardware: 0, savedDim: -30, allowsBelowZero: true), -30)
        XCTAssertEqual(BrightnessScale.restored(hardware: 1, savedDim: -30, allowsBelowZero: true), -30)
    }

    /// Raised with the keyboard while Lithe was closed: the darkening must not
    /// come back on top of it.
    func testSavedDarkeningIsDroppedOnceBacklightWasRaised() {
        XCTAssertEqual(BrightnessScale.restored(hardware: 40, savedDim: -30, allowsBelowZero: true), 40)
    }

    func testSavedDarkeningIsIgnoredWhenTheFeatureIsOff() {
        XCTAssertEqual(BrightnessScale.restored(hardware: 0, savedDim: -30, allowsBelowZero: false), 0)
    }

    func testSavedDarkeningIsHeldToTheScale() {
        XCTAssertEqual(BrightnessScale.restored(hardware: 0, savedDim: -400, allowsBelowZero: true), BrightnessScale.lowest)
        XCTAssertEqual(BrightnessScale.restored(hardware: 0, savedDim: nil, allowsBelowZero: true), 0)
    }

    // MARK: Above 100

    func testTopOfTheScaleMirrorsTheBottom() {
        XCTAssertEqual(BrightnessScale.highest - 100, -BrightnessScale.lowest)
    }

    /// Up to 100 the picture is left alone; the boost belongs to the marked
    /// stretch only.
    func testNoBoostUpToHundred() {
        for level in stride(from: BrightnessScale.lowest, through: 100, by: 0.5) {
            XCTAssertEqual(BrightnessScale.boost(level: level), 1)
            XCTAssertEqual(BrightnessScale.appliedBoost(level: level, headroom: 4), 1)
        }
    }

    func testBoostReachesThePeakAtTheTop() {
        XCTAssertEqual(BrightnessScale.boost(level: BrightnessScale.highest), BrightnessScale.peakBoost, accuracy: 1e-9)
        XCTAssertEqual(BrightnessScale.boost(level: 125), 1 + (BrightnessScale.peakBoost - 1) / 2, accuracy: 1e-9)
    }

    func testBoostIsMonotonicAndBounded() {
        var previous = 1.0
        for level in stride(from: 100.0, through: 400.0, by: 0.5) {
            let boost = BrightnessScale.boost(level: level)
            XCTAssertGreaterThanOrEqual(boost, previous)
            XCTAssertLessThanOrEqual(boost, BrightnessScale.peakBoost + 1e-9, "level \(level)")
            previous = boost
        }
    }

    /// The promise of the upper stretch: never more than the display can show
    /// right now, so nothing clips once the headroom is there.
    func testAppliedBoostNeverExceedsTheHeadroom() {
        for headroom in stride(from: 1.1, through: 16.0, by: 0.1) {
            for level in stride(from: 100.0, through: 200.0, by: 1) {
                let applied = BrightnessScale.appliedBoost(level: level, headroom: headroom)
                XCTAssertLessThanOrEqual(applied, headroom + 1e-9, "level \(level), headroom \(headroom)")
                XCTAssertGreaterThanOrEqual(applied, 1)
            }
        }
    }

    func testAppliedBoostFollowsTheLevelWhenThereIsRoom() {
        XCTAssertEqual(BrightnessScale.appliedBoost(level: 150, headroom: 16), BrightnessScale.peakBoost, accuracy: 1e-9)
        XCTAssertEqual(BrightnessScale.appliedBoost(level: 150, headroom: 1.6), 1.6, accuracy: 1e-9)
    }

    /// Before the display has switched into extended range, only the small wake
    /// value is asked for, and never more than the level itself wants.
    func testWakeValueWhileHeadroomIsClosed() {
        XCTAssertEqual(BrightnessScale.appliedBoost(level: 150, headroom: 1), BrightnessScale.wakeBoost, accuracy: 1e-9)
        XCTAssertEqual(BrightnessScale.appliedBoost(level: 101, headroom: 1), BrightnessScale.boost(level: 101), accuracy: 1e-9)
        XCTAssertGreaterThan(BrightnessScale.wakeBoost, 1)
    }

    // MARK: Battery guard

    func testBoostIsBlockedOnLowBattery() {
        XCTAssertFalse(BrightnessScale.boostAllowed(onBattery: true, charge: 0.19))
        XCTAssertFalse(BrightnessScale.boostAllowed(onBattery: true, charge: 0.05))
        XCTAssertTrue(BrightnessScale.boostAllowed(onBattery: true, charge: 0.2))
        XCTAssertTrue(BrightnessScale.boostAllowed(onBattery: true, charge: 0.8))
    }

    func testChargerOrUnknownChargeNeverBlocks() {
        XCTAssertTrue(BrightnessScale.boostAllowed(onBattery: false, charge: 0.05))
        XCTAssertTrue(BrightnessScale.boostAllowed(onBattery: true, charge: nil))
    }

    // MARK: Keeping a boost across a re-read

    func testBoostIsKeptWhileBacklightIsAtTheTop() {
        XCTAssertEqual(BrightnessScale.keptBoost(current: 130, hardware: 100, canBoost: true), 130)
        XCTAssertEqual(BrightnessScale.keptBoost(current: 130, hardware: 99, canBoost: true), 130)
    }

    /// Lowered with the keys, or moved to a display without headroom: the boost
    /// ends instead of coming back on top.
    func testBoostIsDroppedOnceBacklightWasLoweredOrDisplayCannot() {
        XCTAssertNil(BrightnessScale.keptBoost(current: 130, hardware: 80, canBoost: true))
        XCTAssertNil(BrightnessScale.keptBoost(current: 130, hardware: 100, canBoost: false))
        XCTAssertNil(BrightnessScale.keptBoost(current: 90, hardware: 100, canBoost: true))
        XCTAssertNil(BrightnessScale.keptBoost(current: nil, hardware: 100, canBoost: true))
    }

    func testKeptBoostIsHeldToTheScale() {
        XCTAssertEqual(BrightnessScale.keptBoost(current: 900, hardware: 100, canBoost: true), BrightnessScale.highest)
    }
}
