//
//  BuildEnvironmentDetectorTests.swift
//  SwiftAppUpdateKitTests
//
//  Created by Haoyuan Xia on 8/26/26.
//

import StoreKit
import Testing

@testable import SwiftAppUpdateKit

private actor EnvironmentLookupCounter {
    private(set) var count = 0

    func increment() {
        self.count += 1
    }
}

struct BuildEnvironmentDetectorTests {
    private func makeStrategy(
        isDebugBuild: Bool = false,
        isRunningInSimulator: Bool = false,
        isDebuggerAttached: Bool = false,
        environment: AppStore.Environment = .production,
        shouldFailEnvironmentLookup: Bool = false,
        lookupCounter: EnvironmentLookupCounter? = nil
    ) -> BuildEnvironmentDetectionStrategy {
        BuildEnvironmentDetectionStrategy(
            isDebugBuild: isDebugBuild,
            isRunningInSimulator: isRunningInSimulator,
            isDebuggerAttached: isDebuggerAttached,
            fetchAppTransactionEnvironment: {
                await lookupCounter?.increment()
                if shouldFailEnvironmentLookup {
                    throw URLError(.badServerResponse)
                }
                return environment
            }
        )
    }

    @Test
    func debugBuildIsDevelopmentWithoutEnvironmentLookup() async {
        let lookupCounter = EnvironmentLookupCounter()
        let strategy = self.makeStrategy(isDebugBuild: true, lookupCounter: lookupCounter)

        #expect(await strategy.detectEnvironment() == .development)
        #expect(await lookupCounter.count == 0)
    }

    @Test
    func simulatorBuildIsDevelopmentWithoutEnvironmentLookup() async {
        let lookupCounter = EnvironmentLookupCounter()
        let strategy = self.makeStrategy(isRunningInSimulator: true, lookupCounter: lookupCounter)

        #expect(await strategy.detectEnvironment() == .development)
        #expect(await lookupCounter.count == 0)
    }

    @Test
    func debuggerAttachedBuildIsDevelopmentWithoutEnvironmentLookup() async {
        let lookupCounter = EnvironmentLookupCounter()
        let strategy = self.makeStrategy(isDebuggerAttached: true, lookupCounter: lookupCounter)

        #expect(await strategy.detectEnvironment() == .development)
        #expect(await lookupCounter.count == 0)
    }

    @Test
    func testFlightBuildIsTest() async {
        let strategy = self.makeStrategy(environment: .sandbox)
        #expect(await strategy.detectEnvironment() == .test)
    }

    @Test
    func xcodeBuildIsDevelopment() async {
        let strategy = self.makeStrategy(environment: .xcode)
        #expect(await strategy.detectEnvironment() == .development)
    }

    @Test
    func productionBuildIsProduction() async {
        let strategy = self.makeStrategy(environment: .production)
        #expect(await strategy.detectEnvironment() == .production)
    }

    @Test
    func failedEnvironmentLookupFallsBackToProduction() async {
        let strategy = self.makeStrategy(shouldFailEnvironmentLookup: true)
        #expect(await strategy.detectEnvironment() == .production)
    }
}
