//
//  WorkoutElevation.swift
//  HealthKitManager
//

import Foundation
import HealthKit

/// The climbing and descending of a workout, in metres, counted from a series of altitude readings with hysteresis:
/// a change counts only once the altitude has moved `hysteresis` metres away from the last counted level, so the few
/// metres a barometer or GPS wanders while standing still never add up to a climb.
///
/// Feed readings as they arrive with ``record(altitude:)``, or count a whole series at once with
/// ``init(altitudes:hysteresis:)``. Hand the result to `LiveWorkout.end(saving:elevation:)` on Apple Watch to save it
/// on the workout as `HKMetadataKeyElevationAscended` and `HKMetadataKeyElevationDescended`.
public struct WorkoutElevation: Sendable, Equatable {
    /// Metres climbed so far.
    public private(set) var ascended: Double = 0
    /// Metres descended so far.
    public private(set) var descended: Double = 0
    /// How far, in metres, the altitude must move from the last counted level before the change counts.
    public let hysteresis: Double
    /// The altitude the next change is measured from; `nil` until the first reading.
    public private(set) var referenceAltitude: Double?

    /// Nothing climbed yet.
    /// - Parameter hysteresis: Metres the altitude must move before a change counts; 3 m ignores barometric noise.
    public init(hysteresis: Double = 3) {
        self.hysteresis = max(0, hysteresis)
    }

    /// Counts a whole series of altitudes, oldest first.
    public init(altitudes: some Sequence<Double>, hysteresis: Double = 3) {
        self.init(hysteresis: hysteresis)
        for altitude in altitudes { record(altitude: altitude) }
    }

    /// Already-known totals, such as ones read back from a saved workout.
    public init(ascended: Double, descended: Double, hysteresis: Double = 3) {
        self.init(hysteresis: hysteresis)
        self.ascended = max(0, ascended)
        self.descended = max(0, descended)
    }

    /// Adds the next altitude reading, in metres. Readings that are not finite are ignored.
    public mutating func record(altitude: Double) {
        guard altitude.isFinite else { return }
        guard let reference = referenceAltitude else {
            referenceAltitude = altitude
            return
        }
        let change = altitude - reference
        guard abs(change) >= hysteresis, change != 0 else { return }
        if change > 0 {
            ascended += change
        } else {
            descended -= change
        }
        referenceAltitude = altitude
    }

    /// The workout metadata HealthKit reads elevation from: `HKMetadataKeyElevationAscended` and
    /// `HKMetadataKeyElevationDescended`, as length quantities in metres.
    public var metadata: [String: Any] {
        [
            HKMetadataKeyElevationAscended: HKQuantity(unit: .meter(), doubleValue: ascended),
            HKMetadataKeyElevationDescended: HKQuantity(unit: .meter(), doubleValue: descended)
        ]
    }

    /// The elevation a saved workout carries in its metadata, or `nil` when it has none.
    public init?(workout: HKWorkout) {
        let ascended = (workout.metadata?[HKMetadataKeyElevationAscended] as? HKQuantity)?.doubleValue(for: .meter())
        let descended = (workout.metadata?[HKMetadataKeyElevationDescended] as? HKQuantity)?.doubleValue(for: .meter())
        guard ascended != nil || descended != nil else { return nil }
        self.init(ascended: ascended ?? 0, descended: descended ?? 0)
    }
}
