//
//  OutdoorRunAccess.swift
//  HealthKitManager
//

import Foundation
import HealthKit

/// The part of a health store that settles access: asking, and telling whether asking is still needed and what the
/// member decided about writing a type. `HKHealthStore` is one.
public protocol HealthAccessStore: Sendable {
    func requestAuthorization(toShare typesToShare: Set<HKSampleType>, read typesToRead: Set<HKObjectType>) async throws
    func statusForAuthorizationRequest(toShare typesToShare: Set<HKSampleType>, read typesToRead: Set<HKObjectType>) async throws -> HKAuthorizationRequestStatus
    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus
}

extension HKHealthStore: HealthAccessStore {}

/// Health access for an outdoor run, asked at the moment it is first needed and never during a run. The watch asks
/// for what a run saves (the workout and its route) and reads (heart rate, energy, distance, the date of birth heart
/// rate zones are worked out from, and the workout itself, without which HealthKit refuses a route request) when the
/// member first chooses a run; the iPhone asks only to read a run back when the member first opens one. The access is
/// the app's, shared with its watch app.
public struct OutdoorRunAccess: Sendable {
    /// Whether the member still has to be asked, allowed saving runs, or turned it down.
    public enum Status: Sendable, Equatable {
        case notDetermined
        case allowed
        case denied
    }

    public static let shareTypes: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
    public static let readTypes: Set<HKObjectType> = [
        HKObjectType.workoutType(), HKSeriesType.workoutRoute(), HKQuantityType(.distanceWalkingRunning),
        HKQuantityType(.activeEnergyBurned), HKQuantityType(.heartRate), HKCharacteristicType(.dateOfBirth)
    ]

    private let store: HealthAccessStore

    /// Settles access on the shared manager's store.
    public init() {
        store = HealthKitManager.shared.healthStore
    }

    /// - Parameter store: Where access is settled, for a test that counts the requests.
    public init(store: HealthAccessStore) {
        self.store = store
    }

    /// Where access to record a run stands, without asking. Saving the workout decides allowed or denied, since
    /// HealthKit only tells write answers.
    public func status() async -> Status {
        let request = try? await store.statusForAuthorizationRequest(toShare: Self.shareTypes, read: Self.readTypes)
        guard request != .shouldRequest else { return .notDetermined }
        return store.authorizationStatus(for: HKObjectType.workoutType()) == .sharingAuthorized ? .allowed : .denied
    }

    /// Asks to record runs, only while the answer is still open, and returns where access then stands.
    @discardableResult
    public func requestIfNeeded() async throws -> Status {
        if await status() == .notDetermined {
            try await store.requestAuthorization(toShare: Self.shareTypes, read: Self.readTypes)
        }
        return await status()
    }

    /// Asks only to read runs back (the route, heart rate and distance), and only if some of it was never asked.
    public func requestReadingIfNeeded() async throws {
        let request = try await store.statusForAuthorizationRequest(toShare: [], read: Self.readTypes)
        guard request == .shouldRequest else { return }
        try await store.requestAuthorization(toShare: [], read: Self.readTypes)
    }
}
