//
//  HKMWorkouts.swift
//  HealthKitManager
//
//  Created by Fernando Fuentes on 27/01/25.
//

import Foundation
import HealthKit

internal extension HealthKitManager {

    // MARK: - Workout Effort

    /// The efforts Apple's Workout Effort scale accepts.
    static let workoutEffortRange = 1...10

    /// Relates `effort` to the most recent workout that started after `start`, as an `appleEffortScore` sample
    /// spanning the workout.
    @available(iOS 18.0, watchOS 11.0, *)
    func relateWorkoutEffort(_ effort: Int, toLatestWorkoutStartedAfter start: Date) async throws -> Bool {
        guard Self.workoutEffortRange.contains(effort) else {
            throw Permission.Error.invalidParameters("Workout effort must be within 1...10, got \(effort)")
        }
        let effortType = HKQuantityType(.workoutEffortScore)
        try await healthStore.requestAuthorization(toShare: [effortType], read: [HKObjectType.workoutType()])
        let descriptor = HKSampleQueryDescriptor(
            predicates: [.workout(HKQuery.predicateForSamples(withStart: start, end: nil))],
            sortDescriptors: [SortDescriptor(\.endDate, order: .reverse)],
            limit: 1
        )
        guard let workout = try await descriptor.result(for: healthStore).first else { return false }
        let sample = HKQuantitySample(
            type: effortType,
            quantity: HKQuantity(unit: .appleEffortScore(), doubleValue: Double(effort)),
            start: workout.startDate,
            end: workout.endDate
        )
        try await healthStore.relateWorkoutEffortSample(sample, with: workout, activity: nil)
        return true
    }
    
    // MARK: - Observer Query for Background Delivery
    
    /// Starts or stops observing workout changes using HKObserverQuery.
    ///
    /// This method sets up a real-time observer for workout data changes. When new workouts
    /// are recorded or modified, the completion handler is called with updated workout data.
    ///
    /// - Parameters:
    ///   - start: `true` to start observing, `false` to stop.
    ///   - completion: A closure called when workout data changes.
    ///                 Returns `Result<WorkoutData?, Error>`.
    ///
    /// - Note: Enable background delivery using `enableBackgroundWorkoutsUpdates(enabled:)`
    ///         to receive updates when the app is in the background.
    func observeWorkoutsQuery(
        _ start: Bool,
        completion: @escaping @Sendable (Result<WorkoutData?, Error>) -> Void
    ) {
        observeQuery(
            start,
            coordinator: workoutsObservation,
            descriptors: { [HKQueryDescriptor(sampleType: HKSampleType.workoutType(), predicate: nil)] },
            read: { [weak self] date in
                guard let self else { throw Permission.Error.unavailable }
                return try await self.getAllWorkouts(date: date)
            },
            completion: completion
        )
    }
    
    // MARK: - Predicates and Descriptors
    
    private func getPredicateForWorkouts(date: Date) ->  HKSamplePredicate<HKWorkout> {
        let calendar = Calendar(identifier: .gregorian)
        let startDate = calendar.startOfDay(for: date)
        let endDate = calendar.date(byAdding: .day, value: 1, to: startDate)!
        
        let predicateForSamples = HKQuery.predicateForSamples(withStart: startDate, end: endDate)
        return HKSamplePredicate.workout(predicateForSamples)
    }
    
    private func getDescriptorForWorkout(date: Date) -> HKSampleQueryDescriptor<HKWorkout> {
        let predicate = getPredicateForWorkouts(date: date)
        
        return HKSampleQueryDescriptor(
            predicates: [predicate],
            sortDescriptors: [SortDescriptor(\.startDate, order: .reverse)]
        )
    }
    
    func getHKWorkouts(by type: Workouts, date: Date) async throws -> [HKWorkout] {

        let sample = try await getDescriptorForWorkout(
            date: date
        ).result(for: healthStore)
            .filter { $0.workoutActivityType == type.activityType }

        return sample
    }

    func getWorkouts(by type: Workouts, date: Date) async throws -> WorkoutData {
        
        let sample = try await getDescriptorForWorkout(
            date: date
        ).result(for: healthStore)
            .filter { $0.workoutActivityType == type.activityType }
        
        return try await formatWorkout(sample)
    }

    func getHKWorkoutForWalking(date: Date) async throws -> [HKWorkout] {
        
        let sample = try await getDescriptorForWorkout(
            date: date
        ).result(for: healthStore)
            .filter { $0.workoutActivityType == Workouts.walking.activityType }
            

        return sample
    }

    func getWorkoutsForWalking(date: Date) async throws -> WorkoutData {
        
        let sample = try await getDescriptorForWorkout(
            date: date
        ).result(for: healthStore)
            .filter { $0.workoutActivityType == Workouts.walking.activityType }
        
        return try await formatWorkout(sample)
    }

    func getAllHKWorkouts(date: Date) async throws -> [HKWorkout] {
        // Get all the allowed activity types from the Workouts enum
        let allowedActivityTypes = Set(Workouts.allCases.map { $0.activityType })
        
        let sample = try await getDescriptorForWorkout(
            date: date
        ).result(for: healthStore)
            .filter { allowedActivityTypes.contains($0.workoutActivityType) }
        
        return sample
    }

    func getAllWorkouts(date: Date) async throws -> WorkoutData {
        // Get all the allowed activity types from the Workouts enum
        let allowedActivityTypes = Set(Workouts.allCases.map { $0.activityType })
        
        let sample = try await getDescriptorForWorkout(
            date: date
        ).result(for: healthStore)
            .filter { allowedActivityTypes.contains($0.workoutActivityType) }
        
        return try await formatWorkout(sample)
    }
    
}
