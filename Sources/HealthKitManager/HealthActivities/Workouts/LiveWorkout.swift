//
//  LiveWorkout.swift
//  HealthKitManager
//

import Foundation
import CoreLocation
import HealthKit

#if os(watchOS)
/// A workout recorded live on Apple Watch: it starts the session, collects heart rate and active energy while it runs,
/// follows pause and resume, and ends by saving the workout to Health or discarding it. An outdoor run also collects
/// its distance and pace, and records the route it is fed so the saved workout carries it.
public final class LiveWorkout: NSObject, @unchecked Sendable {
    /// The latest heart rate and the active energy so far, and from watchOS 27 the heart rate zone the system puts
    /// that reading in, numbered from 1 as the Workout app shows it. A run adds its distance so far, the active time
    /// that distance took, and its current pace over the last half minute.
    public struct Metrics: Sendable, Equatable {
        public let heartRate: Int?
        public let activeCalories: Int?
        public var heartRateZone: Int?
        public var distanceMeters: Double?
        public var elapsedSeconds: TimeInterval?
        public var paceSecondsPerMeter: Double?
    }

    public private(set) var startedAt: Date?
    public var isRunning: Bool { session != nil }
    /// Whether the session is paused, by hand or by the run's auto-pause.
    public var isPaused: Bool { session?.state == .paused }
    /// The active time so far, pauses left out, as Health will save it.
    public var elapsedTime: TimeInterval { builder?.elapsedTime ?? 0 }

    private let healthStore: HKHealthStore
    private let onMetrics: @Sendable (Metrics) -> Void
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private var hasRouteData = false
    /// The system's zone for the latest reading, from watchOS 27.
    private var currentZone: Int?
    private let progressLock = NSLock()
    private var progress: [RunProgressPoint] = []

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
        return try await begin(type, isIndoor: isIndoor)
    }

    /// Starts an outdoor run without asking for access, which `OutdoorRunAccess` settles before the run. Locations
    /// passed to `addRouteLocations(_:)` become the saved workout's route.
    /// - Returns: When the run started.
    @discardableResult
    public func startOutdoorRun() async throws -> Date {
        try await startOutdoorWorkout(.running)
    }

    /// Starts an outdoor workout of any type that records its route, such as `.hiking`, without asking for access,
    /// which `OutdoorRunAccess` settles first (a hike needs the same access as a run). It records exactly as
    /// ``startOutdoorRun()`` does: locations passed to ``addRouteLocations(_:)`` become the saved workout's route, and
    /// distance, pace and splits follow walking and running distance.
    /// - Returns: When the workout started.
    @discardableResult
    public func startOutdoorWorkout(_ type: Workouts) async throws -> Date {
        let start = try await begin(type, isIndoor: false)
        routeBuilder = builder?.seriesBuilder(for: HKSeriesType.workoutRoute()) as? HKWorkoutRouteBuilder
        return start
    }

    /// Adds locations to the run's route, leaving out fixes too vague to draw (more than 50 m off) and any before
    /// the run started. The live builder attaches the route when the workout is finished.
    public func addRouteLocations(_ locations: [CLLocation]) async throws {
        guard let routeBuilder, let startedAt else { return }
        let usable = locations.filter {
            $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= Self.mostRouteInaccuracy && $0.timestamp >= startedAt
        }
        guard !usable.isEmpty else { return }
        try await routeBuilder.insertRouteData(usable)
        hasRouteData = true
    }

    /// The splits run so far, every `splitMeters`, with the stretch since the last whole one.
    public func splits(every splitMeters: Double) -> [RunSplit] {
        RunPace.splits(progressLock.withLock { progress }, splitMeters: splitMeters)
    }

    /// The most a route fix may be off, in metres, to be drawn.
    static let mostRouteInaccuracy = 50.0

    private func begin(_ type: Workouts, isIndoor: Bool) async throws -> Date {
        let configuration = HKWorkoutConfiguration()
        configuration.activityType = type.activityType
        configuration.locationType = isIndoor ? .indoor : .outdoor
        let session = try HKWorkoutSession(healthStore: healthStore, configuration: configuration)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: configuration)
        builder.delegate = self
        self.session = session
        self.builder = builder
        routeBuilder = nil
        hasRouteData = false
        progressLock.withLock { progress = [] }
        let start = Date()
        session.startActivity(with: start)
        try await builder.beginCollection(at: start)
        startedAt = start
        currentZone = nil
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
    /// - Returns: From watchOS 27, the seconds the saved workout spent in each heart rate zone as the system counted
    ///   them, by zone number from 1; `nil` before watchOS 27, for a discarded workout, or when Health has none.
    @discardableResult
    public func end(saving: Bool) async throws -> [Int: TimeInterval]? {
        try await finish(saving: saving, metadata: [:])
    }

    /// Ends the workout like ``end(saving:)`` and, when saving, stores its climb and descent on the workout as
    /// `HKMetadataKeyElevationAscended` and `HKMetadataKeyElevationDescended`, as a hike does.
    /// - Returns: The same zone times as ``end(saving:)``.
    @discardableResult
    public func end(saving: Bool, elevation: WorkoutElevation) async throws -> [Int: TimeInterval]? {
        try await finish(saving: saving, metadata: elevation.metadata)
    }

    private func finish(saving: Bool, metadata: [String: Any]) async throws -> [Int: TimeInterval]? {
        guard let session, let builder else { return nil }
        session.end()
        self.session = nil
        self.builder = nil
        startedAt = nil
        let routeBuilder = self.routeBuilder
        self.routeBuilder = nil
        try await builder.endCollection(at: Date())
        if !saving || !hasRouteData { routeBuilder?.discard() }
        guard saving else {
            builder.discardWorkout()
            return nil
        }
        if !metadata.isEmpty { try await builder.addMetadata(metadata) }
        let workout = try await builder.finishWorkout()
        #if compiler(>=6.4)
        guard #available(watchOS 27.0, *), let group = workout?.zoneGroup(for: HKQuantityType(.heartRate)) else { return nil }
        return Self.secondsByZone(group)
        #else
        _ = workout
        return nil
        #endif
    }

    #if compiler(>=6.4)
    /// The time in each zone by its number as people see it: 1 is the easiest. Workout zones exist from the
    /// watchOS 27 SDK (Xcode 27, Swift 6.4); older toolchains build without them.
    @available(watchOS 27.0, *)
    static func secondsByZone(_ group: HKWorkoutZoneGroup) -> [Int: TimeInterval] {
        let offset = group.configuration.zones.contains { $0.index == 0 } ? 1 : 0
        return Dictionary(group.zoneDurations.map { ($0.zone.index + offset, $0.duration) }, uniquingKeysWith: +)
    }

    @available(watchOS 27.0, *)
    static func zoneNumber(_ zone: HKWorkoutZone, in configuration: HKWorkoutZoneConfiguration?) -> Int {
        zone.index + ((configuration?.zones.contains { $0.index == 0 } ?? false) ? 1 : 0)
    }
    #endif

    /// Ends a workout an earlier run of the app left open, which watchOS hands back after relaunching the app.
    public static func endRecoveredWorkout() async {
        let session = try? await HealthKitManager.shared.healthStore.recoverActiveWorkoutSession()
        session?.end()
    }
}

extension LiveWorkout: HKLiveWorkoutBuilderDelegate {
    public func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}

    #if compiler(>=6.4)
    /// From watchOS 27 the system places each heart rate reading in a zone; the zone goes out with the readings.
    @available(watchOS 27.0, *)
    public func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didUpdateWorkoutZone zoneUpdate: HKLiveWorkoutZoneUpdate) {
        guard let zone = zoneUpdate.currentZoneDuration?.zone else { return }
        let configuration = workoutBuilder.zoneGroup(for: HKQuantityType(.heartRate))?.configuration
        currentZone = Self.zoneNumber(zone, in: configuration)
    }
    #endif

    public func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        let heartRate = workoutBuilder.statistics(for: HKQuantityType(.heartRate))?.mostRecentQuantity()?
            .doubleValue(for: HKUnit.count().unitDivided(by: .minute()))
        let calories = workoutBuilder.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?
            .doubleValue(for: .kilocalorie())
        let distance = workoutBuilder.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?
            .doubleValue(for: .meter())
        let elapsed = workoutBuilder.elapsedTime
        let pace = distance.flatMap { record(RunProgressPoint(elapsed: elapsed, meters: $0)) }
        onMetrics(Metrics(
            heartRate: heartRate.map { Int($0.rounded()) },
            activeCalories: calories.map { Int($0.rounded()) },
            heartRateZone: currentZone,
            distanceMeters: distance,
            elapsedSeconds: distance == nil ? nil : elapsed,
            paceSecondsPerMeter: pace
        ))
    }

    /// Keeps the distance against active time for the splits and the current pace, and returns that pace. A
    /// reading standing still is kept too, so the pace fades to none instead of freezing on the last stretch run.
    private func record(_ point: RunProgressPoint) -> Double? {
        progressLock.withLock {
            if let last = progress.last, point.meters < last.meters || point.elapsed <= last.elapsed {
                return RunPace.secondsPerMeter(progress)
            }
            progress.append(point)
            return RunPace.secondsPerMeter(progress)
        }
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
