//
//  LiveWorkout.swift
//  HealthKitManager
//

import Foundation
import HealthKit

#if os(watchOS)
/// A workout recorded live on Apple Watch: it starts the session, collects heart rate and active energy while it runs,
/// follows pause and resume, and ends by saving the workout to Health or discarding it.
public final class LiveWorkout: NSObject, @unchecked Sendable {
    /// The latest heart rate and the active energy so far.
    public struct Metrics: Sendable, Equatable {
        public let heartRate: Int?
        public let activeCalories: Int?
    }

    public private(set) var startedAt: Date?
    public var isRunning: Bool { session != nil }

    private let healthStore: HKHealthStore
    private let onMetrics: @Sendable (Metrics) -> Void
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?

    /// - Parameter onMetrics: Called with each new reading, on a background queue.
    public init(onMetrics: @escaping @Sendable (Metrics) -> Void) {
        healthStore = HealthKitManager.shared.healthStore
        self.onMetrics = onMetrics
        super.init()
    }

    /// Asks to save workouts and read heart rate and energy the first time, then starts recording.
    /// - Returns: When the workout started.
    @discardableResult
    public func start(_ type: Workouts, isIndoor: Bool = true) async throws -> Date {
        try await healthStore.requestAuthorization(
            toShare: [HKObjectType.workoutType()],
            read: [HKQuantityType(.heartRate), HKQuantityType(.activeEnergyBurned)]
        )
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = type.activityType
        configuration.locationType = isIndoor ? .indoor : .outdoor
        let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        builder.delegate = self
        self.session = session
        self.builder = builder
        let start = Date()
        session.startActivity(with: start)
        try await builder.beginCollection(at: start)
        startedAt = start
        return start
    }

    public func pause() {
        guard session?.state == .running else { return }
        session?.pause()
    }

    public func resume() {
        guard session?.state == .paused else { return }
        session?.resume()
    }

    /// Ends the workout: saved to Health, or dropped when `saving` is false.
    public func end(saving: Bool) async throws {
        guard let session, let builder else { return }
        session.end()
        self.session = nil
        self.builder = nil
        startedAt = nil
        try await builder.endCollection(at: Date())
        if saving {
            try await builder.finishWorkout()
        } else {
            builder.discardWorkout()
        }
    }

    /// Ends a workout an earlier run of the app left open, which watchOS hands back after relaunching the app.
    public static func endRecoveredWorkout() async {
        let session = try? await HealthKitManager.shared.healthStore.recoverActiveWorkoutSession()
        session?.end()
    }
}

extension LiveWorkout: HKLiveWorkoutBuilderDelegate {
    public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    public func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let calories = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?
            .doubleValue(for: .kilocalorie())
        onMetrics(Metrics(heartRate: heartRate.map { Int($0.rounded()) }, activeCalories: calories.map { Int($0.rounded()) }))
    }
}
#endif

#if os(iOS)
/// Starts a workout on the paired Apple Watch from the iPhone.
public enum WatchWorkoutLauncher {
    /// Opens the watch app straight into a workout of this type; the watch app records it with `LiveWorkout`.
    public static func start(_ type: Workouts, isIndoor: Bool = true) async throws {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = type.activityType
        configuration.locationType = isIndoor ? .indoor : .outdoor
        try await HealthKitManager.shared.healthStore.startWatchApp(toHandle: configuration)
    }
}
#endif
