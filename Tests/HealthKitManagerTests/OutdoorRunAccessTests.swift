//
//  OutdoorRunAccessTests.swift
//  HealthKitManagerTests
//

import HealthKit
import Testing
@testable import HealthKitManager

/// A store that answers as told and counts every request for access.
private final class FakeAccessStore: HealthAccessStore, @unchecked Sendable {
    var requestStatus: HKAuthorizationRequestStatus
    var workoutStatus: HKAuthorizationStatus
    var answerOnRequest: HKAuthorizationStatus
    private(set) var requests: [(share: Set<HKSampleType>, read: Set<HKObjectType>)] = []

    init(requestStatus: HKAuthorizationRequestStatus, workoutStatus: HKAuthorizationStatus, answerOnRequest: HKAuthorizationStatus = .sharingAuthorized) {
        self.requestStatus = requestStatus
        self.workoutStatus = workoutStatus
        self.answerOnRequest = answerOnRequest
    }

    func requestAuthorization(toShare typesToShare: Set<HKSampleType>, read typesToRead: Set<HKObjectType>) async throws {
        requests.append((typesToShare, typesToRead))
        requestStatus = .unnecessary
        workoutStatus = answerOnRequest
    }

    func statusForAuthorizationRequest(toShare typesToShare: Set<HKSampleType>, read typesToRead: Set<HKObjectType>) async throws -> HKAuthorizationRequestStatus {
        requestStatus
    }

    func authorizationStatus(for type: HKObjectType) -> HKAuthorizationStatus {
        workoutStatus
    }
}

@Suite("Outdoor run access")
struct OutdoorRunAccessTests {
    @Test("An open answer reads as not determined, without asking")
    func notDetermined() async {
        let store = FakeAccessStore(requestStatus: .shouldRequest, workoutStatus: .notDetermined)
        #expect(await OutdoorRunAccess(store: store).status() == .notDetermined)
        #expect(store.requests.isEmpty)
    }

    @Test("A settled answer reads as allowed or denied from saving workouts")
    func settled() async {
        let allowed = FakeAccessStore(requestStatus: .unnecessary, workoutStatus: .sharingAuthorized)
        let denied = FakeAccessStore(requestStatus: .unnecessary, workoutStatus: .sharingDenied)
        #expect(await OutdoorRunAccess(store: allowed).status() == .allowed)
        #expect(await OutdoorRunAccess(store: denied).status() == .denied)
    }

    @Test("Asking happens once, for the run's types, the workout read included")
    func asksOnceForTheRunTypes() async throws {
        let store = FakeAccessStore(requestStatus: .shouldRequest, workoutStatus: .notDetermined)
        let access = OutdoorRunAccess(store: store)
        #expect(try await access.requestIfNeeded() == .allowed)
        #expect(try await access.requestIfNeeded() == .allowed)
        #expect(store.requests.count == 1)
        #expect(store.requests.first?.share == OutdoorRunAccess.shareTypes)
        #expect(store.requests.first?.read.contains(HKObjectType.workoutType()) == true)
        #expect(store.requests.first?.read.contains(HKSeriesType.workoutRoute()) == true)
    }

    @Test("A turned-down answer is not asked again")
    func deniedIsNotAskedAgain() async throws {
        let store = FakeAccessStore(requestStatus: .unnecessary, workoutStatus: .sharingDenied)
        #expect(try await OutdoorRunAccess(store: store).requestIfNeeded() == .denied)
        #expect(store.requests.isEmpty)
    }

    @Test("Reading runs back asks only to read, and only while some of it is open")
    func readingAsksOnlyToRead() async throws {
        let open = FakeAccessStore(requestStatus: .shouldRequest, workoutStatus: .notDetermined)
        try await OutdoorRunAccess(store: open).requestReadingIfNeeded()
        try await OutdoorRunAccess(store: open).requestReadingIfNeeded()
        #expect(open.requests.count == 1)
        #expect(open.requests.first?.share.isEmpty == true)
        #expect(open.requests.first?.read == OutdoorRunAccess.readTypes)
    }
}
