//
//  RunPaceTests.swift
//  HealthKitManager
//

import CoreLocation
import Foundation
import HealthKit
import Testing
@testable import HealthKitManager

/// The run arithmetic both ends share: units by locale, splits and pace from progress, pauses from workout events,
/// a route as progress, and auto-pause. The reads themselves need a granted store, which the simulator does not have,
/// so they are covered through these.
struct RunPaceTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)

    private func point(_ elapsed: TimeInterval, _ meters: Double) -> RunProgressPoint {
        RunProgressPoint(elapsed: elapsed, meters: meters)
    }

    // MARK: Units

    @Test func metricLocalesUseKilometresAndUSAndUKUseMiles() {
        #expect(RunDistanceUnit(locale: Locale(identifier: "es_MX")) == .kilometers)
        #expect(RunDistanceUnit(locale: Locale(identifier: "de_DE")) == .kilometers)
        #expect(RunDistanceUnit(locale: Locale(identifier: "en_US")) == .miles)
        #expect(RunDistanceUnit(locale: Locale(identifier: "en_GB")) == .miles)
    }

    @Test func distanceAndPaceConvertBetweenUnits() {
        #expect(RunDistanceUnit.kilometers.distance(fromMeters: 5_000) == 5)
        #expect(abs(RunDistanceUnit.miles.distance(fromMeters: 1_609.344) - 1) < 0.000_001)
        #expect(RunDistanceUnit.kilometers.pace(secondsPerMeter: 0.3) == 300)
        #expect(abs(RunDistanceUnit.miles.pace(secondsPerMeter: 0.3) - 482.8032) < 0.000_1)
    }

    @Test func paceTextIsMinutesAndSecondsAndDashesWithoutAPace() {
        #expect(RunDistanceUnit.kilometers.paceText(secondsPerMeter: 0.307) == "5:07")
        #expect(RunDistanceUnit.miles.paceText(secondsPerMeter: 0.3) == "8:03")
        #expect(RunDistanceUnit.kilometers.paceText(secondsPerMeter: nil) == "--:--")
        #expect(RunDistanceUnit.kilometers.paceText(secondsPerMeter: 0) == "--:--")
        #expect(RunDistanceUnit.kilometers.paceText(secondsPerMeter: 4) == "--:--")
    }

    @Test func distanceTextHasTwoDecimals() {
        #expect(RunDistanceUnit.kilometers.distanceText(meters: 5_034).hasPrefix("5"))
        #expect(RunDistanceUnit.kilometers.distanceText(meters: 5_034).hasSuffix("03"))
    }

    // MARK: Splits

    @Test func splitBoundariesAreInterpolatedBetweenPoints() {
        let points = [point(0, 0), point(250, 800), point(350, 1_200), point(600, 2_000)]
        let splits = RunPace.splits(points, splitMeters: 1_000)
        #expect(splits.count == 2)
        #expect(splits[0].number == 1)
        #expect(abs(splits[0].duration - 300) < 0.000_1)
        #expect(abs(splits[1].duration - 300) < 0.000_1)
        #expect(splits.allSatisfy { $0.isComplete })
    }

    @Test func theStretchAfterTheLastWholeSplitIsAPartialSplit() {
        let splits = RunPace.splits([point(0, 0), point(300, 1_000), point(390, 1_300)], splitMeters: 1_000)
        #expect(splits.count == 2)
        #expect(splits[1].isComplete == false)
        #expect(abs(splits[1].meters - 300) < 0.000_1)
        #expect(abs(splits[1].duration - 90) < 0.000_1)
        #expect(abs(splits[1].secondsPerMeter - 0.3) < 0.000_1)
    }

    @Test func aFewMetresAfterTheLastSplitAreNoSplitAndPartialsCanBeLeftOut() {
        #expect(RunPace.splits([point(0, 0), point(300, 1_000), point(302, 1_004)], splitMeters: 1_000).count == 1)
        #expect(RunPace.splits([point(0, 0), point(390, 1_300)], splitMeters: 1_000, includePartial: false).count == 1)
    }

    @Test func onePointCrossingSeveralBoundariesMakesEverySplit() {
        let splits = RunPace.splits([point(0, 0), point(900, 3_000)], splitMeters: 1_000)
        #expect(splits.count == 3)
        #expect(splits.allSatisfy { abs($0.duration - 300) < 0.000_1 })
    }

    @Test func noPointsOrNoLengthMakeNoSplits() {
        #expect(RunPace.splits([], splitMeters: 1_000).isEmpty)
        #expect(RunPace.splits([point(0, 0), point(10, 50)], splitMeters: 0).isEmpty)
    }

    // MARK: Current pace

    @Test func currentPaceCoversTheLastWindowOnly() {
        let points = [point(0, 0), point(60, 100), point(90, 200), point(120, 300)]
        let pace = RunPace.secondsPerMeter(points, window: 30)
        #expect(pace.map { abs($0 - 0.3) < 0.000_1 } == true)
    }

    @Test func standingStillHasNoPace() {
        #expect(RunPace.secondsPerMeter([point(0, 100), point(20, 102), point(40, 103)], window: 30) == nil)
        #expect(RunPace.secondsPerMeter([]) == nil)
    }

    // MARK: Pauses

    @Test func activeTimeLeavesPausesOut() {
        let pauses = [DateInterval(start: start.addingTimeInterval(100), duration: 50)]
        #expect(RunPace.activeElapsed(at: start.addingTimeInterval(300), start: start, pauses: pauses) == 250)
        #expect(RunPace.activeElapsed(at: start.addingTimeInterval(120), start: start, pauses: pauses) == 100)
        #expect(RunPace.activeElapsed(at: start.addingTimeInterval(50), start: start, pauses: pauses) == 50)
    }

    @Test func pausesComeFromPauseAndMotionEventsAndAnOpenOneLastsToTheEnd() {
        func event(_ type: HKWorkoutEventType, _ offset: TimeInterval) -> HKWorkoutEvent {
            HKWorkoutEvent(type: type, dateInterval: DateInterval(start: start.addingTimeInterval(offset), duration: 0), metadata: nil)
        }
        let end = start.addingTimeInterval(1_000)
        let pauses = RunPace.pauses(
            from: [event(.resume, 200), event(.pause, 100), event(.motionPaused, 500), event(.motionResumed, 560), event(.pause, 900)],
            end: end
        )
        #expect(pauses.map(\.duration) == [100, 60, 100])
        #expect(pauses.first?.start == start.addingTimeInterval(100))
    }

    // MARK: Route as progress

    @Test func aRouteBecomesDistanceAlongItAgainstActiveTime() {
        let origin = CLLocationCoordinate2D(latitude: 19.4326, longitude: -99.1332)
        let locations = (0...3).map { index in
            CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: origin.latitude + Double(index) * 0.001, longitude: origin.longitude),
                altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                timestamp: start.addingTimeInterval(Double(index) * 30)
            )
        }
        let points = RunPace.points(from: locations.reversed(), start: start, pauses: [])
        #expect(points.count == 4)
        #expect(points.map(\.elapsed) == [0, 30, 60, 90])
        #expect(abs(points[3].meters - locations[0].distance(from: locations[3])) < 1)
    }

    @Test func locationsTakenWhilePausedAddNoDistance() {
        let origin = CLLocationCoordinate2D(latitude: 19.4326, longitude: -99.1332)
        let locations = (0...3).map { index in
            CLLocation(
                coordinate: CLLocationCoordinate2D(latitude: origin.latitude + Double(index) * 0.001, longitude: origin.longitude),
                altitude: 0, horizontalAccuracy: 5, verticalAccuracy: 5,
                timestamp: start.addingTimeInterval(Double(index) * 30)
            )
        }
        let pauses = [DateInterval(start: start.addingTimeInterval(40), end: start.addingTimeInterval(70))]
        let points = RunPace.points(from: locations, start: start, pauses: pauses)
        #expect(points.count == 3)
        #expect(abs(points[2].meters - locations[0].distance(from: locations[1])) < 1)
        #expect(points[2].elapsed == 60)
    }

    @Test func distanceSamplesAddUpFromZero() {
        let samples = [(end: start.addingTimeInterval(120), meters: 400.0), (end: start.addingTimeInterval(60), meters: 200.0)]
        let points = RunPace.points(fromDistances: samples, start: start, pauses: [])
        #expect(points == [point(0, 0), point(60, 200), point(120, 600)])
    }

    // MARK: Auto-pause

    @Test func autoPauseWaitsForTheStillStretchThenResumesOnMoving() {
        var autoPause = RunAutoPause(stillSeconds: 10)
        #expect(autoPause.record(speed: 3, at: start) == nil)
        #expect(autoPause.record(speed: 0.2, at: start.addingTimeInterval(1)) == nil)
        #expect(autoPause.record(speed: 0.1, at: start.addingTimeInterval(8)) == nil)
        #expect(autoPause.record(speed: 0, at: start.addingTimeInterval(11)) == .pause)
        #expect(autoPause.isPaused)
        #expect(autoPause.record(speed: 0.8, at: start.addingTimeInterval(12)) == nil)
        #expect(autoPause.record(speed: 2.5, at: start.addingTimeInterval(13)) == .resume)
        #expect(autoPause.isPaused == false)
    }

    @Test func movingAgainRestartsTheStillStretchAndUnknownSpeedChangesNothing() {
        var autoPause = RunAutoPause(stillSeconds: 10)
        _ = autoPause.record(speed: 0.1, at: start)
        _ = autoPause.record(speed: 2, at: start.addingTimeInterval(5))
        #expect(autoPause.record(speed: 0.1, at: start.addingTimeInterval(12)) == nil)
        #expect(autoPause.record(speed: -1, at: start.addingTimeInterval(30)) == nil)
        #expect(autoPause.record(speed: 0.1, at: start.addingTimeInterval(22)) == .pause)
    }

    @Test func aManualPauseOrResumeResetsTheAutoPause() {
        var autoPause = RunAutoPause(stillSeconds: 10)
        _ = autoPause.record(speed: 0.1, at: start)
        autoPause.reset(isPaused: false)
        #expect(autoPause.record(speed: 0.1, at: start.addingTimeInterval(10)) == nil)
        autoPause.reset(isPaused: true)
        #expect(autoPause.record(speed: 3, at: start.addingTimeInterval(11)) == .resume)
    }
}
