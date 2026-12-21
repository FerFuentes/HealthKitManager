//
//  RunPace.swift
//  HealthKitManager
//

import Foundation
import CoreLocation
import HealthKit

/// The distance unit a run is shown in: kilometres where the locale measures in metric, miles where it does not
/// (the United States and the United Kingdom), as Apple's Workout app does.
public enum RunDistanceUnit: String, Sendable, CaseIterable {
    case kilometers
    case miles

    /// The unit the device's locale uses for road distances.
    public init(locale: Locale = .current) {
        self = locale.measurementSystem == .metric ? .kilometers : .miles
    }

    /// The length of one unit, which is also the length of one split.
    public var meters: Double {
        switch self {
        case .kilometers: 1_000
        case .miles: 1_609.344
        }
    }

    /// "km" or "mi".
    public var symbol: String {
        switch self {
        case .kilometers: "km"
        case .miles: "mi"
        }
    }

    /// A distance in metres, in this unit.
    public func distance(fromMeters meters: Double) -> Double {
        meters / self.meters
    }

    /// A pace in seconds per metre, as seconds per one of this unit.
    public func pace(secondsPerMeter: Double) -> TimeInterval {
        secondsPerMeter * meters
    }

    /// A distance in metres as this unit with two decimals, "5.03".
    public func distanceText(meters: Double) -> String {
        distance(fromMeters: max(meters, 0)).formatted(.number.precision(.fractionLength(2)))
    }

    /// A pace in seconds per metre as minutes and seconds per this unit, "5:07"; "--:--" when there is no pace yet or
    /// it is slower than an hour per unit, which only standing still produces.
    public func paceText(secondsPerMeter: Double?) -> String {
        guard let secondsPerMeter, secondsPerMeter.isFinite, secondsPerMeter > 0 else { return "--:--" }
        let seconds = Int(pace(secondsPerMeter: secondsPerMeter).rounded())
        guard seconds < 3_600 else { return "--:--" }
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }
}

/// A run's progress at one moment: the active time so far, pauses left out, and the distance so far.
public struct RunProgressPoint: Equatable, Sendable {
    public let elapsed: TimeInterval
    public let meters: Double

    public init(elapsed: TimeInterval, meters: Double) {
        self.elapsed = elapsed
        self.meters = meters
    }
}

/// One split of a run: a whole unit, or the shorter stretch after the last whole one.
public struct RunSplit: Equatable, Sendable, Identifiable {
    /// From 1.
    public let number: Int
    public let meters: Double
    public let duration: TimeInterval
    /// `false` for the shorter stretch after the last whole unit.
    public let isComplete: Bool

    public var id: Int { number }
    public var secondsPerMeter: Double { meters > 0 ? duration / meters : 0 }

    public init(number: Int, meters: Double, duration: TimeInterval, isComplete: Bool) {
        self.number = number
        self.meters = meters
        self.duration = duration
        self.isComplete = isComplete
    }
}

/// Pace and split arithmetic over a run's progress, shared by the live run on the watch and the saved run read back.
public enum RunPace {
    /// The shortest stretch after the last whole split that is still shown as a split of its own.
    static let shortestPartialSplit = 10.0
    /// The least distance a pace window needs; less is GPS noise while standing.
    static let shortestPaceDistance = 5.0

    /// The run cut into splits of `splitMeters`, the time of each boundary interpolated between the points around
    /// it, plus the stretch after the last whole split when `includePartial` and it is long enough to mean anything.
    public static func splits(_ points: [RunProgressPoint], splitMeters: Double, includePartial: Bool = true) -> [RunSplit] {
        guard splitMeters > 0 else { return [] }
        let sorted = points.sorted { $0.elapsed < $1.elapsed }
        guard let first = sorted.first else { return [] }
        var splits: [RunSplit] = []
        var boundaryElapsed = first.elapsed
        var previous = first
        for point in sorted.dropFirst() {
            while point.meters >= Double(splits.count + 1) * splitMeters, point.meters > previous.meters {
                let boundary = Double(splits.count + 1) * splitMeters
                let share = (boundary - previous.meters) / (point.meters - previous.meters)
                let reachedAt = previous.elapsed + share * (point.elapsed - previous.elapsed)
                splits.append(RunSplit(number: splits.count + 1, meters: splitMeters, duration: reachedAt - boundaryElapsed, isComplete: true))
                boundaryElapsed = reachedAt
            }
            previous = point
        }
        let remaining = previous.meters - Double(splits.count) * splitMeters
        if includePartial, remaining >= shortestPartialSplit {
            splits.append(RunSplit(number: splits.count + 1, meters: remaining, duration: previous.elapsed - boundaryElapsed, isComplete: false))
        }
        return splits
    }

    /// The current pace in seconds per metre over the last `window` seconds of active time, or `nil` when the
    /// stretch covered is too short to tell a pace from GPS noise.
    public static func secondsPerMeter(_ points: [RunProgressPoint], window: TimeInterval = 30) -> Double? {
        guard let last = points.last else { return nil }
        let cutoff = last.elapsed - window
        guard let start = points.last(where: { $0.elapsed <= cutoff }) ?? points.first else { return nil }
        let meters = last.meters - start.meters
        let seconds = last.elapsed - start.elapsed
        guard meters >= shortestPaceDistance, seconds > 0 else { return nil }
        return seconds / meters
    }

    /// The active time between `start` and `date`, leaving out every pause.
    public static func activeElapsed(at date: Date, start: Date, pauses: [DateInterval]) -> TimeInterval {
        let paused = pauses.reduce(0) { total, pause in
            let overlapStart = max(pause.start, start)
            let overlapEnd = min(pause.end, date)
            return total + max(overlapEnd.timeIntervalSince(overlapStart), 0)
        }
        return max(date.timeIntervalSince(start) - paused, 0)
    }

    /// The pauses a saved workout's events describe, by hand or by motion. A pause never resumed lasts to the end.
    public static func pauses(from events: [HKWorkoutEvent], end: Date) -> [DateInterval] {
        var pauses: [DateInterval] = []
        var pausedAt: Date?
        for event in events.sorted(by: { $0.dateInterval.start < $1.dateInterval.start }) {
            switch event.type {
            case .pause, .motionPaused:
                pausedAt = pausedAt ?? event.dateInterval.start
            case .resume, .motionResumed:
                if let start = pausedAt, event.dateInterval.start >= start {
                    pauses.append(DateInterval(start: start, end: event.dateInterval.start))
                }
                pausedAt = nil
            default:
                break
            }
        }
        if let start = pausedAt, end > start {
            pauses.append(DateInterval(start: start, end: end))
        }
        return pauses
    }

    /// A route as progress points: the distance along it at each location, against active time. A location taken
    /// while paused adds no distance, and neither does the jump from the last one before a pause to the first after.
    public static func points(from locations: [CLLocation], start: Date, pauses: [DateInterval]) -> [RunProgressPoint] {
        var points: [RunProgressPoint] = []
        var meters = 0.0
        var previous: CLLocation?
        for location in locations.sorted(by: { $0.timestamp < $1.timestamp }) {
            guard !pauses.contains(where: { $0.contains(location.timestamp) }) else {
                previous = nil
                continue
            }
            if let previous { meters += location.distance(from: previous) }
            previous = location
            points.append(RunProgressPoint(elapsed: activeElapsed(at: location.timestamp, start: start, pauses: pauses), meters: meters))
        }
        return points
    }

    /// Distance samples as progress points: the running total at the end of each sample, against active time.
    public static func points(fromDistances samples: [(end: Date, meters: Double)], start: Date, pauses: [DateInterval]) -> [RunProgressPoint] {
        var meters = 0.0
        let origin = RunProgressPoint(elapsed: 0, meters: 0)
        return [origin] + samples.sorted { $0.end < $1.end }.map { sample in
            meters += sample.meters
            return RunProgressPoint(elapsed: activeElapsed(at: sample.end, start: start, pauses: pauses), meters: meters)
        }
    }
}

/// Pauses a run on its own when the runner stands still for a stretch and resumes it when they move again. Two
/// speeds keep it from flickering at a walk: it pauses below the slower one and resumes above the faster one.
public struct RunAutoPause: Sendable {
    public enum Change: Equatable, Sendable {
        case pause
        case resume
    }

    public let stillSeconds: TimeInterval
    public let stillSpeed: Double
    public let movingSpeed: Double
    public private(set) var isPaused = false
    private var stillSince: Date?

    /// - Parameters:
    ///   - stillSeconds: How long the runner stands still before the run pauses.
    ///   - stillSpeed: The speed in metres per second below which the runner counts as still.
    ///   - movingSpeed: The speed in metres per second above which a paused run resumes.
    public init(stillSeconds: TimeInterval = 10, stillSpeed: Double = 0.5, movingSpeed: Double = 1.0) {
        self.stillSeconds = stillSeconds
        self.stillSpeed = stillSpeed
        self.movingSpeed = movingSpeed
    }

    /// Takes one speed reading and says whether the run should pause or resume now. A negative speed is the
    /// system's "unknown" and changes nothing.
    public mutating func record(speed: Double, at date: Date) -> Change? {
        guard speed >= 0 else { return nil }
        if isPaused {
            guard speed > movingSpeed else { return nil }
            isPaused = false
            stillSince = nil
            return .resume
        }
        guard speed < stillSpeed else {
            stillSince = nil
            return nil
        }
        let since = stillSince ?? date
        stillSince = since
        guard date.timeIntervalSince(since) >= stillSeconds else { return nil }
        isPaused = true
        return .pause
    }

    /// Forgets the stretch being timed, as when the runner pauses or resumes by hand.
    public mutating func reset(isPaused: Bool) {
        self.isPaused = isPaused
        stillSince = nil
    }
}
