//
//  WorkoutElevationTests.swift
//  HealthKitManagerTests
//

import HealthKit
import Testing
@testable import HealthKitManager

@Suite("Workout elevation")
struct WorkoutElevationTests {
    @Test("A steady climb and descent count in full")
    func steadyClimbAndDescent() {
        let elevation = WorkoutElevation(altitudes: [100, 105, 110, 120, 115, 104, 100])
        #expect(elevation.ascended == 20)
        #expect(elevation.descended == 20)
    }

    @Test("Noise under the hysteresis never adds up to a climb")
    func noiseIsIgnored() {
        let noisy = (0..<200).map { 500 + ($0.isMultiple(of: 2) ? 1.4 : -1.4) }
        let elevation = WorkoutElevation(altitudes: noisy)
        #expect(elevation.ascended == 0)
        #expect(elevation.descended == 0)
    }

    @Test("A change counts once it reaches the hysteresis, from the last counted level")
    func countsFromLastCountedLevel() {
        var elevation = WorkoutElevation(hysteresis: 3)
        for altitude in [10.0, 11, 12, 12.9] { elevation.record(altitude: altitude) }
        #expect(elevation.ascended == 0)
        elevation.record(altitude: 13)
        #expect(elevation.ascended == 3)
        elevation.record(altitude: 11)
        #expect(elevation.descended == 0)
        elevation.record(altitude: 9.5)
        #expect(elevation.descended == 3.5)
        #expect(elevation.referenceAltitude == 9.5)
    }

    @Test("Zero hysteresis counts every change, and readings that are not numbers are skipped")
    func zeroHysteresisAndInvalidReadings() {
        let elevation = WorkoutElevation(altitudes: [0, 1, .nan, 0.5, .infinity, 2], hysteresis: 0)
        #expect(elevation.ascended == 2.5)
        #expect(elevation.descended == 0.5)
    }

    @Test("A negative hysteresis is treated as none")
    func negativeHysteresis() {
        #expect(WorkoutElevation(hysteresis: -4).hysteresis == 0)
    }

    @Test("The metadata carries both totals as metres")
    func metadataInMeters() throws {
        let metadata = WorkoutElevation(ascended: 812.5, descended: 790).metadata
        let ascended = try #require(metadata[HKMetadataKeyElevationAscended] as? HKQuantity)
        let descended = try #require(metadata[HKMetadataKeyElevationDescended] as? HKQuantity)
        #expect(ascended.doubleValue(for: .meter()) == 812.5)
        #expect(descended.doubleValue(for: .meter()) == 790)
        #expect(ascended.is(compatibleWith: .foot()))
    }

    @Test("Hiking maps to HealthKit's hiking activity, and back")
    func hikingActivityType() {
        #expect(Workouts.hiking.activityType == .hiking)
        #expect(Workouts.from(activityType: .hiking) == .hiking)
    }

    @Test("A hike needs the same access as an outdoor run: the workout, its route and walking distance")
    func hikeAccessMatchesRun() {
        #expect(OutdoorRunAccess.shareTypes.contains(HKSeriesType.workoutRoute()))
        #expect(OutdoorRunAccess.readTypes.contains(HKQuantityType(.distanceWalkingRunning)))
    }
}
