//
//  UpdateCheckerModifierTests.swift
//  SwiftAppUpdateKitSwiftUITests
//
//  Created by Haoyuan Xia on 8/27/26.
//

import Foundation
import Testing

@testable import SwiftAppUpdateKit
@testable import SwiftAppUpdateKitSwiftUI

// MARK: - Mocks

private struct ModifierMockBuildEnvironmentDetector: BuildEnvironmentDetector {
    func detectEnvironment() async -> AppBuildEnvironment {
        return .production
    }
}

private actor ModifierMockUpdateSource: UpdateSource {
    private let metadata: AppStoreMetadata

    init(metadata: AppStoreMetadata) {
        self.metadata = metadata
    }

    func fetchMetadata(
        bundleIdentifier _: String,
        storefrontCountryCode _: String?,
        languageCodes _: [String]
    ) async throws(LookupRequestError) -> AppStoreMetadata {
        return self.metadata
    }
}

private struct ModifierMockStorefrontResolver: StorefrontResolver {
    func resolveStorefrontCountryCode() async -> String? {
        return "US"
    }
}

private struct ModifierMockAppStoreLanguageResolver: AppStoreLanguageResolver {
    func resolveLanguageCodes() -> [String] {
        return ["en_us"]
    }
}

private struct ModifierMockURLOpener: URLOpener {
    @MainActor
    func open(_: URL) async -> Bool {
        return false
    }
}

// MARK: - Tests

@MainActor
struct UpdateCheckerModifierTests {
    private static let installedVersionString = "1.4.2"
    private static let storeVersionString = "1.5.0"

    private static let allOptionalPolicy = UpdatePolicy(
        major: .optional,
        minor: .optional,
        patch: .optional,
        revision: .optional
    )

    private func makeMetadata(versionString: String = Self.storeVersionString) -> AppStoreMetadata {
        return AppStoreMetadata(
            trackID: 123_456,
            versionString: versionString,
            version: AppVersion(versionString),
            minimumOperatingSystemVersion: AppVersion("17.0"),
            releaseDate: .distantPast,
            productPageURL: URL(string: "https://apps.apple.com/app/id123456")!,
            releaseNotes: nil,
            artworkURL: nil,
            fileSizeInBytes: nil
        )
    }

    private func makeChecker(
        storeVersionString: String = Self.storeVersionString
    ) -> UpdateChecker {
        let installedVersionString = Self.installedVersionString
        return UpdateChecker(
            configuration: UpdateCheckConfiguration(policy: Self.allOptionalPolicy),
            promptStateStore: InMemoryPromptStateStore(),
            buildEnvironmentDetector: ModifierMockBuildEnvironmentDetector(),
            updateSource: ModifierMockUpdateSource(metadata: self.makeMetadata(versionString: storeVersionString)),
            storefrontResolver: ModifierMockStorefrontResolver(),
            appStoreLanguageResolver: ModifierMockAppStoreLanguageResolver(),
            urlOpener: ModifierMockURLOpener(),
            currentDateProvider: { Date() },
            currentOSVersionProvider: { AppVersion("17.0") },
            bundleMetadataProvider: {
                BundleMetadata(
                    bundleIdentifier: "com.example.app",
                    installedVersionString: installedVersionString,
                    installedVersion: AppVersion(installedVersionString)
                )
            }
        )
    }

    // MARK: - Settle Interval and Claiming

    @Test
    func updateIsClaimedAfterSettleInterval() async throws {
        let checker = self.makeChecker()
        try await checker.check(shouldBypassThrottle: true)

        let description = await UpdateCheckerModifier.waitAndClaim(
            checker: checker,
            settleInterval: .milliseconds(10)
        )

        #expect(description != nil)
        #expect(checker.presentationState == .presenting)
    }

    @Test
    func nothingIsClaimedWhenNoPendingUpdateExists() async throws {
        // Store version equals installed version, so no update is found.
        let checker = self.makeChecker(storeVersionString: Self.installedVersionString)
        try await checker.check(shouldBypassThrottle: true)

        let description = await UpdateCheckerModifier.waitAndClaim(
            checker: checker,
            settleInterval: .milliseconds(10)
        )

        #expect(description == nil)
        #expect(!checker.isUpdatePromptReady)
    }

    @Test
    func cancellationDuringSettleIntervalPreventsClaim() async throws {
        let checker = self.makeChecker()
        try await checker.check(shouldBypassThrottle: true)

        let task = Task<UpdateDescription?, Never> {
            await UpdateCheckerModifier.waitAndClaim(
                checker: checker,
                settleInterval: .seconds(60)
            )
        }
        task.cancel()
        let result = await task.value

        #expect(result == nil)
        // Cancellation leaves the pending update unclaimed.
        #expect(checker.presentationState == .awaitingPermission)
    }

    // MARK: - Ordering

    @Test
    func permissionGrantedBeforeUpdateArrivesYieldsNothingThenClaimsOnCheckCompletion() async throws {
        // Ordering B: permission is already granted when the modifier runs, but the check has
        // not yet completed. waitAndClaim finds nothing to claim and returns nil. Once the check
        // completes, the modifier's task(id:) re-triggers (shouldAttemptPresentation becomes
        // true) and a new waitAndClaim call succeeds.
        let checker = self.makeChecker()

        // Permission is granted, but no update exists yet.
        let resultBeforeCheck = await UpdateCheckerModifier.waitAndClaim(
            checker: checker,
            settleInterval: .milliseconds(10)
        )
        #expect(resultBeforeCheck == nil)

        // Check completes, update is now pending.
        try await checker.check(shouldBypassThrottle: true)

        // The re-triggered task now claims the update.
        let resultAfterCheck = await UpdateCheckerModifier.waitAndClaim(
            checker: checker,
            settleInterval: .milliseconds(10)
        )
        #expect(resultAfterCheck != nil)
        #expect(checker.presentationState == .presenting)
    }

    // MARK: - Withdrawal and Exclusivity

    @Test
    func updateIsClaimableAgainAfterWithdrawal() async throws {
        let checker = self.makeChecker()
        try await checker.check(shouldBypassThrottle: true)

        _ = checker.claimUpdatePrompt()
        checker.releaseUpdatePrompt()

        // Once released, the next waitAndClaim succeeds and re-enters presenting state.
        let description = await UpdateCheckerModifier.waitAndClaim(
            checker: checker,
            settleInterval: .milliseconds(10)
        )
        #expect(description != nil)
        #expect(checker.presentationState == .presenting)
    }
}
