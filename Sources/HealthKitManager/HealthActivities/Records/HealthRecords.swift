//
//  HealthRecords.swift
//  HealthKitManager
//

import Foundation
import CoreLocation
import HealthKit

/// The order samples come back in.
public enum HealthSampleOrder: Sendable {
    /// In the order HealthKit returns them.
    case unspecified
    /// Earliest start first.
    case oldestFirst
    /// Latest end first, so the first sample is the most recent one.
    case newestFirst
}

/// Protocol for reading and writing individual Health records through the package's one store.
///
/// Conform to this protocol to read raw quantity samples and workouts, read the member's date of birth and biological
/// sex, save and delete the app's own samples, and save a finished workout. The store never leaves the package.
public protocol HealthRecords {
    /// Reads the quantity samples of a type between two dates.
    /// - Parameters:
    ///   - type: The quantity type to read.
    ///   - start: The start of the range.
    ///   - end: The end of the range.
    ///   - strictStartDate: `true` to keep only samples that start inside the range.
    ///   - order: The order of the samples.
    ///   - limit: The most samples to return, or `nil` for all of them.
    /// - Returns: The samples, from every source.
    func readQuantitySamples(
        of type: HKQuantityType, from start: Date, to end: Date, strictStartDate: Bool, order: HealthSampleOrder, limit: Int?
    ) async throws -> [HKQuantitySample]

    /// Reads the workouts between two dates, of every activity type.
    /// - Parameters:
    ///   - start: The start of the range.
    ///   - end: The end of the range.
    ///   - strictStartDate: `true` to keep only workouts that start inside the range.
    ///   - order: The order of the workouts.
    ///   - limit: The most workouts to return, or `nil` for all of them.
    /// - Returns: The workouts, from every source.
    func readWorkouts(
        from start: Date, to end: Date, strictStartDate: Bool, order: HealthSampleOrder, limit: Int?
    ) async throws -> [HKWorkout]

    /// The member's date of birth, or `nil` when it is not set or cannot be read.
    func dateOfBirth() -> DateComponents?

    /// The member's biological sex, or `nil` when it is not set or cannot be read.
    func biologicalSex() -> HKBiologicalSex?

    /// Saves one sample the app wrote.
    /// - Parameter sample: The sample to save.
    func saveSample(_ sample: HKSample) async throws

    /// Deletes the app's own samples of a type that match a predicate. HealthKit deletes only what the app saved.
    /// - Parameters:
    ///   - type: The sample type to delete from.
    ///   - predicate: Which of the app's samples to delete.
    /// - Returns: How many samples were deleted.
    @discardableResult
    func deleteOwnSamples(of type: HKSampleType, matching predicate: NSPredicate) async throws -> Int

    /// Saves a finished workout recorded by the app, with its samples and metadata.
    /// - Parameters:
    ///   - activityType: The workout's activity type.
    ///   - start: When the workout started.
    ///   - end: When the workout ended.
    ///   - samples: Samples measured during the workout, such as its active energy.
    ///   - metadata: The workout's metadata.
    /// - Returns: The saved workout, or `nil` when HealthKit saved none.
    @discardableResult
    func saveFinishedWorkout(
        _ activityType: HKWorkoutActivityType, start: Date, end: Date, samples: [HKSample], metadata: [String: Any]
    ) async throws -> HKWorkout?

    /// Reads the route a workout carries, from whichever app or device recorded it.
    /// - Parameter workout: The workout whose route to read.
    /// - Returns: Its locations, oldest first; empty when it has no route or reading routes was not allowed.
    func readRouteLocations(of workout: HKWorkout) async throws -> [CLLocation]

    /// Reads a workout's splits: from its route when it has one, else from the distance samples recorded with it.
    /// Pauses are left out of each split's time.
    /// - Parameters:
    ///   - workout: The workout to split.
    ///   - splitMeters: The length of one split, such as `RunDistanceUnit.kilometers.meters`.
    /// - Returns: Each whole split, then the stretch after the last one; empty without a route or distances.
    func readSplits(of workout: HKWorkout, every splitMeters: Double) async throws -> [RunSplit]
}

extension HealthRecords {
    public func readQuantitySamples(
        of type: HKQuantityType, from start: Date, to end: Date, strictStartDate: Bool = false,
        order: HealthSampleOrder = .unspecified, limit: Int? = nil
    ) async throws -> [HKQuantitySample] {
        try await HealthKitManager.shared.quantitySamples(
            of: type, predicate: HealthKitManager.rangePredicate(start, end, strict: strictStartDate), order: order, limit: limit
        )
    }

    public func readWorkouts(
        from start: Date, to end: Date, strictStartDate: Bool = false, order: HealthSampleOrder = .unspecified, limit: Int? = nil
    ) async throws -> [HKWorkout] {
        try await HealthKitManager.shared.workouts(
            predicate: HealthKitManager.rangePredicate(start, end, strict: strictStartDate), order: order, limit: limit
        )
    }

    public func dateOfBirth() -> DateComponents? {
        HealthKitManager.shared.dateOfBirth()
    }

    public func biologicalSex() -> HKBiologicalSex? {
        HealthKitManager.shared.biologicalSex()
    }

    public func saveSample(_ sample: HKSample) async throws {
        try await HealthKitManager.shared.save(sample)
    }

    @discardableResult
    public func deleteOwnSamples(of type: HKSampleType, matching predicate: NSPredicate) async throws -> Int {
        try await HealthKitManager.shared.deleteSamples(of: type, matching: predicate)
    }

    @discardableResult
    public func saveFinishedWorkout(
        _ activityType: HKWorkoutActivityType, start: Date, end: Date, samples: [HKSample] = [], metadata: [String: Any] = [:]
    ) async throws -> HKWorkout? {
        try await HealthKitManager.shared.saveFinishedWorkout(
            activityType, start: start, end: end, samples: samples, metadata: metadata
        )
    }

    public func readRouteLocations(of workout: HKWorkout) async throws -> [CLLocation] {
        try await HealthKitManager.shared.routeLocations(of: workout)
    }

    public func readSplits(of workout: HKWorkout, every splitMeters: Double) async throws -> [RunSplit] {
        try await HealthKitManager.shared.splits(of: workout, every: splitMeters)
    }
}
