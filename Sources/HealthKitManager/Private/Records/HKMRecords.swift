//
//  HKMRecords.swift
//  HealthKitManager
//

import HealthKit

internal extension HealthKitManager {

    /// A date range predicate, keeping only samples that start inside it when `strict`.
    static func rangePredicate(_ start: Date, _ end: Date, strict: Bool) -> NSPredicate {
        HKQuery.predicateForSamples(withStart: start, end: end, options: strict ? .strictStartDate : [])
    }

    /// The sort descriptors for an order, by start date or end date.
    static func sortDescriptors<Sample: HKSample>(for order: HealthSampleOrder) -> [SortDescriptor<Sample>] {
        switch order {
        case .unspecified: []
        case .oldestFirst: [SortDescriptor(\Sample.startDate)]
        case .newestFirst: [SortDescriptor(\Sample.endDate, order: .reverse)]
        }
    }

    /// Reads quantity samples matching a predicate.
    func quantitySamples(
        of type: HKQuantityType, predicate: NSPredicate, order: HealthSampleOrder, limit: Int?
    ) async throws -> [HKQuantitySample] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.quantitySample(type: type, predicate: predicate)],
            sortDescriptors: Self.sortDescriptors(for: order),
            limit: limit
        )
        return try await descriptor.result(for: healthStore)
    }

    /// Reads workouts matching a predicate.
    func workouts(predicate: NSPredicate, order: HealthSampleOrder, limit: Int?) async throws -> [HKWorkout] {
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(predicate)],
            sortDescriptors: Self.sortDescriptors(for: order),
            limit: limit
        )
        return try await descriptor.result(for: healthStore)
    }

    /// The date of birth characteristic, `nil` when unset or unreadable.
    func dateOfBirth() -> DateComponents? {
        try? healthStore.dateOfBirthComponents()
    }

    /// The biological sex characteristic, `nil` when unset or unreadable.
    func biologicalSex() -> HKBiologicalSex? {
        guard let sex = try? healthStore.biologicalSex().biologicalSex, sex != .notSet else { return nil }
        return sex
    }

    /// Saves one sample.
    func save(_ sample: HKSample) async throws {
        try await healthStore.save(sample)
    }

    /// Deletes the app's samples of a type matching a predicate, returning how many went.
    func deleteSamples(of type: HKSampleType, matching predicate: NSPredicate) async throws -> Int {
        try await healthStore.deleteObjects(of: type, predicate: predicate)
    }

    /// Builds and saves a finished workout with `HKWorkoutBuilder`, inside the package.
    func saveFinishedWorkout(
        _ activityType: HKWorkoutActivityType, start: Date, end: Date, samples: [HKSample], metadata: [String: Any]
    ) async throws -> HKWorkout? {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = activityType
        let builder = HKWorkoutBuilder(healthStore: healthStore, configuration: configuration, device: .local())
        try await builder.beginCollection(at: start)
        if !metadata.isEmpty {
            try await builder.addMetadata(metadata)
        }
        if !samples.isEmpty {
            try await builder.addSamples(samples)
        }
        try await builder.endCollection(at: end)
        return try await builder.finishWorkout()
    }
}
