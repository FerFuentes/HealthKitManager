//
//  HealthRecordsTests.swift
//  HealthKitManager
//

import Foundation
import Testing
import HealthKit
@testable import HealthKitManager

/// The record reads' range and order rules. The reads and writes themselves need a granted store, which the simulator
/// does not have, so they are covered through the helpers they share.
struct HealthRecordsTests {

    private let start = Date(timeIntervalSince1970: 1_800_000_000)
    private var end: Date { start.addingTimeInterval(3_600) }

    @Test func aStrictRangeKeepsOnlySamplesStartingInsideIt() {
        let strict = HealthKitManager.rangePredicate(start, end, strict: true)
        let loose = HealthKitManager.rangePredicate(start, end, strict: false)
        #expect(strict.predicateFormat != loose.predicateFormat)
        #expect(strict == HKQuery.predicateForSamples(withStart: start, end: end, options: .strictStartDate))
        #expect(loose == HKQuery.predicateForSamples(withStart: start, end: end, options: []))
    }

    @Test func oldestFirstSortsByStartAndNewestFirstByEndDescending() {
        let early = HKQuantitySample(
            type: HKQuantityType(.stepCount), quantity: HKQuantity(unit: .count(), doubleValue: 10),
            start: start, end: start.addingTimeInterval(600)
        )
        let late = HKQuantitySample(
            type: HKQuantityType(.stepCount), quantity: HKQuantity(unit: .count(), doubleValue: 20),
            start: start.addingTimeInterval(60), end: end
        )
        let oldest: [SortDescriptor<HKQuantitySample>] = HealthKitManager.sortDescriptors(for: .oldestFirst)
        let newest: [SortDescriptor<HKQuantitySample>] = HealthKitManager.sortDescriptors(for: .newestFirst)
        let none: [SortDescriptor<HKQuantitySample>] = HealthKitManager.sortDescriptors(for: .unspecified)

        #expect([late, early].sorted(using: oldest).map(\.uuid) == [early.uuid, late.uuid])
        #expect([early, late].sorted(using: newest).map(\.uuid) == [late.uuid, early.uuid])
        #expect(none.isEmpty)
    }

    @Test func characteristicsAreNilWithoutAccess() {
        #expect(HealthKitManager.shared.biologicalSex() == nil)
    }
}
