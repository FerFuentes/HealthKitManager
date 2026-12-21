//
//  HKMRunRoute.swift
//  HealthKitManager
//

import CoreLocation
import HealthKit

internal extension HealthKitManager {

    /// Every location of every route attached to the workout, oldest first.
    func routeLocations(of workout: HKWorkout) async throws -> [CLLocation] {
        let routes = try await HKSampleQueryDescriptor(
            predicates: [.workoutRoute(HKQuery.predicateForObjects(from: workout))],
            sortDescriptors: [SortDescriptor(\.startDate)]
        ).result(for: healthStore)
        var locations: [CLLocation] = []
        for route in routes {
            for try await location in HKWorkoutRouteQueryDescriptor(route).results(for: healthStore) {
                locations.append(location)
            }
        }
        return locations.sorted { $0.timestamp < $1.timestamp }
    }

    /// The workout's splits from its route, or from its distance samples when it has no route.
    func splits(of workout: HKWorkout, every splitMeters: Double) async throws -> [RunSplit] {
        let pauses = RunPace.pauses(from: workout.workoutEvents ?? [], end: workout.endDate)
        let locations = try await routeLocations(of: workout)
        guard locations.isEmpty else {
            return RunPace.splits(RunPace.points(from: locations, start: workout.startDate, pauses: pauses), splitMeters: splitMeters)
        }
        let distances = try await distanceSamples(of: workout).map {
            (end: $0.endDate, meters: $0.quantity.doubleValue(for: .meter()))
        }
        guard !distances.isEmpty else { return [] }
        return RunPace.splits(RunPace.points(fromDistances: distances, start: workout.startDate, pauses: pauses), splitMeters: splitMeters)
    }

    /// The distance samples recorded with the workout, or, for an app that saved them unattached, those inside its
    /// time range.
    private func distanceSamples(of workout: HKWorkout) async throws -> [HKQuantitySample] {
        let type = HKQuantityType(.distanceWalkingRunning)
        let attached = try await quantitySamples(
            of: type, predicate: HKQuery.predicateForObjects(from: workout), order: .oldestFirst, limit: nil
        )
        guard attached.isEmpty else { return attached }
        return try await quantitySamples(
            of: type,
            predicate: Self.rangePredicate(workout.startDate, workout.endDate, strict: true),
            order: .oldestFirst,
            limit: nil
        )
    }
}
