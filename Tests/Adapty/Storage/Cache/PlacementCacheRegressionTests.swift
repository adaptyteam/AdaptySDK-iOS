@testable import Adapty
import Foundation
import Testing

extension StorageCacheTests {
    @Suite("Placement cache isolation (#185)", .layer(.integration))
    struct PlacementCacheRegressionTests {
        @Test(arguments: Kind.allCases, [true, false])
        func reloadAfterSegmentChange(kind: Kind, eligible: Bool) async throws {
            try await withSDK(kind) { sdk in
                if !eligible { try await sdk.drawOnY(assignments: ["Y": "VY"]) }
                try await sdk.load(.segment("A", eligible), version: 200, variation: "V1")
                try await sdk.moveToB()
                try await sdk.load(.segment("B", eligible), version: 100, variation: "V2")
                try await sdk.checkStoredPlacements(.segment("A", eligible), .segment("B", eligible))
                try await sdk.readCache(.segment("B", eligible), variation: "V2")
            }
        }

        @Test(arguments: Kind.allCases, [true, false])
        func cacheFirstAfterSegmentChange(kind: Kind, eligible: Bool) async throws {
            try await withSDK(kind) { sdk in
                if !eligible { try await sdk.drawOnY(assignments: ["Y": "VY"]) }
                try await sdk.load(.segment("A", eligible), version: 200, variation: "V1")
                try await sdk.moveToB()
                try await sdk.load(.segment("B", eligible), version: 100, variation: "V2", policy: .returnCacheDataElseLoad)
                try await sdk.checkStoredPlacements(.segment("A", eligible), .segment("B", eligible))
            }
        }

        @Test(arguments: Kind.allCases, [true, false])
        func eligibilityChangeInSameSegment(kind: Kind, initiallyEligible: Bool) async throws {
            try await withSDK(kind) { sdk in
                let first = Audience.segment("A", initiallyEligible)
                let second = Audience.segment("A", !initiallyEligible)
                if !initiallyEligible { try await sdk.drawOnY() }
                try await sdk.load(first, version: 200, variation: "V1")

                try await sdk.changeEligibility(to: !initiallyEligible)
                try await sdk.load(second, version: 100, variation: "V2")
                try await sdk.checkStoredPlacements(first, second)
                try await sdk.readCache(second, variation: "V2")

                try await sdk.changeEligibility(to: initiallyEligible)
                try await sdk.readCache(first, variation: "V1")
            }
        }

        @Test(arguments: Kind.allCases, [true, false])
        func cacheFirstSeparatesDefaultAudience(kind: Kind, defaultFirst: Bool) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.drawOnY()
                let segment = Audience.segment("A", false)
                let first = defaultFirst ? Audience.defaultAudience : segment
                let second = defaultFirst ? segment : .defaultAudience
                try await sdk.load(first, version: 200, variation: "V1")
                try await sdk.load(second, version: 100, variation: "V2", policy: .returnCacheDataElseLoad)
                try await sdk.checkStoredPlacements(first, second)
            }
        }

        @Test(arguments: Kind.allCases)
        func preloadAndGetUseSameKeys(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.preload(.segment("A", true), version: 200, variation: "V1")
                try await sdk.readCache(.segment("A", true), variation: "V1")
                try await sdk.preload(.defaultAudience, version: 150, variation: "VD")
                try await sdk.drawOnY()
                try await sdk.moveToB()
                try await sdk.preload(.segment("B", false), version: 100, variation: "V2")

                try await sdk.checkStoredPlacements(.segment("A", true), .segment("B", false))
                try await sdk.readCache(.segment("B", false), variation: "V2")
                try await sdk.readCache(.defaultAudience, variation: "VD")
            }
        }

        @Test
        func preloadRetryExcludesCurrentSegmentAndAssignedVariations() {
            let ids = Adapty.outdatedPreloadPlacementIds([
                "X": (.init(segmentId: "A", crossPlacementEligible: false), nil),
                "Y": (.init(segmentId: "B", crossPlacementEligible: false), nil),
                "Z": (nil, nil),
                "W": (.init(segmentId: "A", crossPlacementEligible: true), nil),
            ], currentSegmentId: "B")
            #expect(ids == ["X", "W"])
        }

        @Test(arguments: Kind.allCases, [false, true])
        func overlappingPreloadsAcrossSegmentChange(kind: Kind, rejectA: Bool) async throws {
            try await withSDK(kind) { sdk in
                let state = CrossPlacementState(variationIdByPlacements: ["Z": "V1"], version: 2)
                try #require(await CrossPlacementStorage.set(crossPlacementState: state, for: sdk.manager.userId))
                let xA = try sdk.expectedRequest("X", .segment("A", false))
                let xB = try sdk.expectedRequest("X", .segment("B", false))
                let yB = try sdk.expectedRequest("Y", .segment("B", false))
                let z = sdk.expectedVariationRequest("Z")
                let stub = PlacementURLProtocol.stub
                stub.prepare(
                    xA, rejectA ? Self.wrongSegment : try sdk.body("X", 100, "XA", [:]),
                    status: rejectA ? 400 : 200,
                    responses: [
                        xB: try sdk.body("X", 200, "XB", [:]),
                        yB: try sdk.body("Y", 300, "YB", [:]),
                        z: try sdk.body("Z", 400, "V1", [:], single: true),
                    ]
                ) {
                    try await sdk.moveToB()
                    try await sdk.preloadGroup(["Y"])
                }

                try await sdk.preloadGroup(["X", "Z"])

                let expected = rejectA ? [xA, xB, yB, z] : [xA, yB, z]
                #expect(stub.requests.count == expected.count)
                #expect(Set(stub.requests) == Set(expected))
                #expect(stub.profileRequests == ["PATCH"])
                #expect(await readMetaFromDisk(for: sdk.key(.segment("A", false)))?.dataVersion == (rejectA ? nil : 100))
                #expect(await readMetaFromDisk(for: sdk.key(.segment("B", false)))?.dataVersion == (rejectA ? 200 : nil))
                #expect(await readMetaFromDisk(for: sdk.key(.segment("A", false), placement: "Y")) == nil)
                #expect(await readMetaFromDisk(for: sdk.key(.segment("B", false), placement: "Y"))?.dataVersion == 300)
                let variation = kind == .flow ? AdaptyFlow.cacheKey(variationId: "V1") : AdaptyOnboarding.cacheKey(variationId: "V1")
                #expect(await readMetaFromDisk(for: variation)?.dataVersion == 400)
            }
        }

        private static let wrongSegment = Data(#"{"error_code":"INCORRECT_SEGMENT_HASH_ERROR"}"#.utf8)

        @Test(arguments: Kind.allCases, [false, true])
        func preloadRefreshesRejectedSegmentOnce(kind: Kind, changed: Bool) async throws {
            try await withSDK(kind) { sdk in
                let xA = try sdk.expectedRequest("X", .segment("A", true))
                let yA = try sdk.expectedRequest("Y", .segment("A", true))
                let xB = try sdk.expectedRequest("X", .segment("B", true))
                let yB = try sdk.expectedRequest("Y", .segment("B", true))
                let stub = PlacementURLProtocol.stub
                stub.prepare(
                    xA, Self.wrongSegment, status: 400,
                    responses: [
                        yA: try sdk.body("Y", 100, "YA", [:]),
                        xB: try sdk.body("X", 200, "XB", [:]),
                        yB: try sdk.body("Y", 300, "YB", [:]),
                    ],
                    fetchedSegment: changed ? "B" : "A"
                )

                do {
                    try await sdk.preloadGroup(["X", "Y"])
                    #expect(changed)
                } catch let error as AdaptyError {
                    #expect(!changed)
                    #expect(error.preloadErrors?.count == 1)
                    #expect((error.preloadErrors?["X"]?.wrapped as? HTTPError)?.statusCode == 400)
                }

                // Y(A) succeeded, but must also be requested for B if the profile changed.
                let expected = changed ? [xA, yA, xB, yB] : [xA, yA]
                #expect(stub.requests.count == expected.count)
                #expect(Set(stub.requests) == Set(expected))
                #expect(stub.profileRequests == ["GET"])
            }
        }

        @Test(arguments: Kind.allCases, [nil, "A", "B"] as [String?])
        func preloadProfileChangedBeforeRetry(kind: Kind, refreshedSegment: String?) async throws {
            try await withSDK(kind) { sdk in
                let xA = try sdk.expectedRequest("X", .segment("A", true))
                let nextProfileId = UUID().uuidString.lowercased()
                let stub = PlacementURLProtocol.stub
                if let refreshedSegment {
                    stub.prepare(
                        xA, Self.wrongSegment, status: 400, fetchedSegment: refreshedSegment,
                        identifyAs: nextProfileId,
                        beforeProfileReply: { try await Adapty.identify("customer-2") }
                    )
                } else {
                    // P2 is active before the backend rejects X(A). There should be no profile refresh.
                    stub.prepare(xA, Self.wrongSegment, status: 400, identifyAs: nextProfileId) {
                        try await Adapty.identify("customer-2")
                    }
                }

                do {
                    try await sdk.preloadGroup(["X"])
                    Issue.record("Expected profileWasChanged")
                } catch let error as AdaptyError {
                    #expect(error.isProfileWasChanged)
                }
                #expect(Adapty.optionalSDK?.profileManager?.userId.profileId == nextProfileId)
                #expect(stub.profileRequests.filter { $0 == "GET" }.count == (refreshedSegment == nil ? 0 : 1))
                #expect(stub.requests == [xA])
            }
        }

        @Test(arguments: Kind.allCases)
        func anotherProfileInSameSegmentUsesCachedPlacement(kind: Kind) async throws {
            try await withSDK(kind) { first in
                try await first.load(.segment("A", true), version: 200, variation: "V1")
                let second = try await Fixture(kind)
                try #require(second.profileId != first.profileId)
                try await second.readCache(.segment("A", true), variation: "V1")
            }
        }

        @Test(arguments: Kind.allCases)
        func sameSegmentKeepsNewerVersion(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                let audience = Audience.segment("A", true)
                try await sdk.load(audience, version: 200, variation: "V1")
                try await sdk.load(audience, version: 100, variation: "V2", expecting: "V1")
                try await sdk.readCache(audience, variation: "V1")
                try await sdk.load(audience, version: 300, variation: "V2")
                try await sdk.readCache(audience, variation: "V2")
            }
        }

        @Test(arguments: Kind.allCases)
        func serverErrorReadsCacheBeforeFallback(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                let audience = Audience.segment("A", true)
                try await sdk.load(audience, version: 200, variation: "V1")
                try await sdk.reloadAfterServerError(audience, expecting: "V1")
            }
        }

        @Test(arguments: Kind.allCases, [true, false])
        func serverErrorPrefersCurrentEligibilityEvenWhenExpired(kind: Kind, eligible: Bool) async throws {
            try await withSDK(kind) { sdk in
                if eligible { try await sdk.drawOnY() }
                try await sdk.load(.segment("A", !eligible), version: 200, variation: "other")
                try await sdk.changeEligibility(to: eligible)
                let current = Audience.segment("A", eligible)
                try await sdk.load(current, version: 100, variation: "current")
                try await sdk.expire(current)
                try await sdk.load(.defaultAudience, version: 300, variation: "default")

                try await sdk.reloadAfterServerError(
                    current, expecting: "current", policy: .returnCacheDataIfNotExpiredElseLoad(maxAge: 60)
                )
            }
        }

        @Test(arguments: Kind.allCases, [true, false])
        func serverErrorUsesOppositeEligibilityBeforeDefault(kind: Kind, eligible: Bool) async throws {
            try await withSDK(kind) { sdk in
                if eligible { try await sdk.drawOnY() }
                let other = Audience.segment("A", !eligible)
                try await sdk.preload(other, version: 100, variation: "other", draw: ["X": "other", "Y": "other-Y"])
                try await sdk.changeEligibility(to: eligible)
                try await sdk.load(.defaultAudience, version: 200, variation: "default")

                let current = Audience.segment("A", eligible)
                try await sdk.reloadAfterServerError(current, expecting: "other", policy: .returnCacheDataElseLoad)
                try await sdk.expire(other)
                let dataURL = await sdk.key(other).dataFileURL
                let original = try Data(contentsOf: dataURL)
                try await sdk.reloadAfterServerError(
                    current, expecting: "other", policy: .returnCacheDataIfNotExpiredElseLoad(maxAge: 60)
                )
                let meta = try await Cache.Meta(from: sdk.key(other).metaFileURL)
                #expect(meta.key == sdk.key(other))
                #expect(meta.dataVersion == 100)
                #expect(meta.storedAt == Date(timeIntervalSince1970: 1))
                #expect(meta.lastAccessedAt > meta.storedAt)
                #expect(try Data(contentsOf: dataURL) == original)
                let currentKey = sdk.key(current)
                #expect(await !FileManager.default.fileExists(atPath: currentKey.metaFileURL.path))
                #expect(await !FileManager.default.fileExists(atPath: currentKey.dataFileURL.path))
            }
        }

        @Test(arguments: Kind.allCases, [404, 499, 500])
        func serverErrorUsesDefaultButNeverAnotherSegment(kind: Kind, status: Int) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 300, variation: "A-eligible")
                try await sdk.drawOnY()
                try await sdk.load(.segment("A", false), version: 200, variation: "A")
                try await sdk.load(.defaultAudience, version: 100, variation: "default")
                try await sdk.moveToB()

                try await sdk.reloadAfterServerError(.segment("B", false), expecting: "default", status: status)
            }
        }

        @Test
        func eligibleCacheEntryCanBeDecodedWithoutItsAssignments() async throws {
            try await withSDK(.flow) { sdk in
                let assignments = ["X": "V1", "Y": "VY"]
                try await sdk.preload(.segment("A", true), version: 100, variation: "V1", draw: assignments)
                let userId = sdk.manager.userId
                let fallback = await Cache.findPlacement(
                    AdaptyFlow.self, placementId: "X", withLocale: nil, for: userId,
                    inSegmentId: "A", crossPlacementEligible: false
                )
                #expect(fallback?.variationIdByPlacements == [:])
                #expect(await CrossPlacementStorage.state(for: userId)?.variationIdByPlacements == [:])

                let current = await Cache.readPlacement(
                    AdaptyFlow.self, placementId: "X", segmentId: "A", locale: nil, fetchPolicy: .returnCacheDataElseLoad, for: userId
                )
                #expect(current?.variationIdByPlacements == assignments)
                #expect(await CrossPlacementStorage.state(for: userId)?.variationIdByPlacements == assignments)
            }
        }

        @Test(arguments: Kind.allCases, [404, 499, 500])
        func cacheMissPreservesFallbackServerPolicyAndLastError(kind: Kind, status: Int) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 200, variation: "A")
                try await sdk.moveToB()
                let main = try sdk.expectedRequest("X", .segment("B", true))
                var fallback = try sdk.expectedRequest("X", .defaultAudience)
                fallback.url = fallback.url.replacingOccurrences(of: "configs.invalid", with: "fallback.invalid")
                // The stub returns 400 for a second request, distinct from the main backend error.
                PlacementURLProtocol.stub.prepare(main, nil, status: status)
                do {
                    switch kind {
                    case .flow: _ = try await Adapty.getFlow(placementId: "X")
                    case .onboarding: _ = try await Adapty.getOnboarding(placementId: "X", locale: "en")
                    }
                    Issue.record("Expected the last backend error")
                } catch let error as AdaptyError {
                    #expect((error.wrapped as? HTTPError)?.statusCode == (status == 404 ? 404 : 400))
                }
                #expect(PlacementURLProtocol.stub.requests == (status == 404 ? [main] : [main, fallback]))
            }
        }

        @Test(arguments: Kind.allCases)
        func serverErrorSkipsCorruptOppositeEligibility(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 200, variation: "other")
                try await sdk.drawOnY()
                try await sdk.load(.defaultAudience, version: 100, variation: "default")
                let url = await sdk.key(.segment("A", true)).dataFileURL
                try Data("invalid".utf8).write(to: url)
                try await sdk.reloadAfterServerError(.segment("A", false), expecting: "default")
                #expect(!FileManager.default.fileExists(atPath: url.path))
            }
        }

        @Test
        func serverErrorChecksOnboardingLanguageForEachAudience() async throws {
            try await withSDK(.onboarding) { sdk in
                try await sdk.load(.defaultAudience, version: 100, variation: "default")
                try await sdk.drawOnY()
                try await sdk.cacheOnboarding(eligible: false, locale: "fr")
                try await sdk.cacheOnboarding(eligible: true, locale: "en-US")
                try await sdk.reloadAfterServerError(.segment("A", false), expecting: "en-US")

                try await sdk.cacheOnboarding(eligible: true, locale: "fr")
                try await sdk.reloadAfterServerError(.segment("A", false), expecting: "default")
            }
        }

        @Test(arguments: Kind.allCases)
        func testUserSkipsInitialCacheButUsesItAfterServerError(kind: Kind) async throws {
            try await withSDK(kind) { first in
                let audience = Audience.segment("A", true)
                try await first.load(audience, version: 100, variation: "V1")
                let tester = try await Fixture(kind, isTestUser: true)
                try await tester.reloadAfterServerError(audience, expecting: "V1", policy: .returnCacheDataElseLoad)
                let getId = try #require(PlacementURLProtocol.stub.disableCacheId)

                try await tester.preload(audience, version: 200, variation: "V2")
                let preloadId = try #require(PlacementURLProtocol.stub.disableCacheId)
                #expect(getId != preloadId)
                let regular = try await Fixture(kind)
                try await regular.readCache(audience, variation: "V2")
            }
        }

        @Test(arguments: Kind.allCases)
        func profileChangedBeforeServerError(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                let request = try sdk.expectedRequest("X", .segment("A", true))
                let nextProfileId = UUID().uuidString.lowercased()
                PlacementURLProtocol.stub.prepare(request, nil, status: 500, identifyAs: nextProfileId) {
                    try await Adapty.identify("customer-2")
                }

                do {
                    switch kind {
                    case .flow: _ = try await Adapty.getFlow(placementId: "X")
                    case .onboarding: _ = try await Adapty.getOnboarding(placementId: "X", locale: "en")
                    }
                    Issue.record("Returned a placement after the profile changed")
                } catch let error as AdaptyError {
                    #expect(error.isProfileWasChanged)
                }
                #expect(Adapty.optionalSDK?.profileManager?.userId.profileId == nextProfileId)
                #expect(PlacementURLProtocol.stub.requests == [request])
            }
        }

        @Test(arguments: Kind.allCases)
        func assignedVariationIsReadEvenOnReload(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 200, variation: "V1")
                try await sdk.drawOnY(assignments: ["Y": "VY", "X": "V1"])
                try await sdk.reloadAssignedVariation(.segment("A", false), variation: "V1", version: 200)
            }
        }

        @Test(arguments: Kind.allCases, [("V1", "V1", 100), ("V2", "V1", 200), ("V2", "V3", 300)])
        func assignedVariationUsesFirstMatchingAudience(
            kind: Kind, scenario: (eligible: String, ineligible: String, expectedVersion: Int)
        ) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 100, variation: scenario.eligible)
                try await sdk.drawOnY()
                try await sdk.load(.segment("A", false), version: 200, variation: scenario.ineligible)
                try await sdk.load(.defaultAudience, version: 300, variation: "V1")

                try await sdk.changeEligibility(to: true)
                try await sdk.drawOnY(assignments: ["Y": "VY", "X": "V1"])
                try await sdk.reloadAssignedVariation(.segment("A", false), variation: "V1", version: scenario.expectedVersion)
                try await sdk.reloadAssignedVariation(.defaultAudience, variation: "V1", version: 300)
            }
        }

        @Test(arguments: Kind.allCases, [true, false])
        func assignedVariationAppearsDuringRequest(kind: Kind, eligible: Bool) async throws {
            try await withSDK(kind) { sdk in
                // A fresh draw from the current audience would return V2 instead of the assigned V1.
                try await sdk.drawOnY()
                try await sdk.load(.segment("A", false), version: 50, variation: "V2")
                try await sdk.changeEligibility(to: true)
                try await sdk.drawOnY(assignments: ["Y": "VY", "X": "V1"])
                try await sdk.fetchAssignedVariation(in: "A", preloadEligibilityBefore404: eligible)
            }
        }

        @Test(arguments: Kind.allCases)
        func assignedVariationIgnoresAnotherSegmentAndReusesSharedRecord(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 200, variation: "V1")
                try await sdk.drawOnY(assignments: ["Y": "VY", "X": "V1"])
                try await sdk.moveToB()
                try await sdk.fetchAssignedVariation(in: "B")
                try await sdk.reloadAssignedVariation(.segment("B", false), variation: "V1", version: 100)
            }
        }

        @Test(arguments: Kind.allCases)
        func restartWithAnotherProfileUsesItsOwnAssignments(kind: Kind) async throws {
            try await withSDK(kind) { first in
                try await first.drawOnY()
                try await first.load(.segment("A", false), version: 200, variation: "V1")

                let second = try await Fixture(kind)
                try #require(second.profileId != first.profileId)
                try await second.load(.segment("A", true), version: 100, variation: "V2", policy: .returnCacheDataElseLoad)
            }
        }

        @Test(arguments: Kind.allCases)
        func defaultAudienceReadsCacheAfterServerError(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.defaultAudience, version: 200, variation: "V1", draw: ["X": "V1", "Y": "VY"])
                try await sdk.reloadAfterServerError(.defaultAudience, expecting: "V1")
            }
        }

        @Test(arguments: Kind.allCases)
        func onlyExplicitDefaultAudienceComparesCacheWithFileAfterError(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.defaultAudience, version: 100, variation: "V1")
                let previous = Adapty.fallbackPlacements
                defer { Adapty.fallbackPlacements = previous }
                Adapty.fallbackPlacements = try await sdk.fallbackFile(version: 200, variation: "V2")

                try await sdk.readCache(.defaultAudience, variation: "V1")
                try await sdk.reloadAfterServerError(.segment("A", true), expecting: "V1")
                try await sdk.reloadAfterServerError(.defaultAudience, expecting: "V2")
            }
        }

        @Test(arguments: [false, true], ["V1", "V2"])
        func segmentCacheUsesNewerFileOnlyForAssignedVariation(assigned: Bool, fileVariation: String) async throws {
            try await withSDK(.flow) { sdk in
                try await sdk.load(.segment("A", true), version: 100, variation: "V1")
                if assigned { try await sdk.drawOnY(assignments: ["Y": "VY", "X": "V1"]) }
                let file = try await sdk.fallbackFile(version: 200, variation: fileVariation)

                let draw = await Cache.readPlacement(
                    AdaptyFlow.self,
                    placementId: "X",
                    segmentId: "A",
                    locale: nil,
                    fetchPolicy: .returnCacheDataElseLoad,
                    for: sdk.manager.userId,
                    useFallbackFile: file
                )
                #expect(draw?.content.variationId == "V1")
                let expectedVersion = assigned && fileVariation == "V1" ? 200 : 100
                #expect(draw?.content.placement.version == expectedVersion)
            }
        }

        @Test(arguments: ["V1", "V2", "missing"])
        func defaultAudienceUsesSameAssignmentForCacheAndFile(assigned: String) async throws {
            try await withSDK(.flow) { sdk in
                try await sdk.load(.defaultAudience, version: 100, variation: "V1")
                let file = try await sdk.fallbackFile(version: 200, variation: "V2")
                try await sdk.drawOnY(assignments: ["Y": "VY", "X": assigned])

                let draw = await Cache.readPlacement(
                    AdaptyFlow.self,
                    placementId: "X",
                    segmentId: nil,
                    locale: nil,
                    fetchPolicy: .returnCacheDataElseLoad,
                    for: sdk.manager.userId,
                    useFallbackFile: file
                )
                #expect(draw?.content.variationId == (assigned == "missing" ? nil : assigned))
            }
        }

        @Test(arguments: Kind.allCases)
        func reloadAfterSegmentAndEligibilityChange(kind: Kind) async throws {
            try await withSDK(kind) { sdk in
                try await sdk.load(.segment("A", true), version: 200, variation: "V1")
                try await sdk.drawOnY()
                try await sdk.moveToB()
                try await sdk.load(.segment("B", false), version: 300, variation: "V2")
                try await sdk.reloadAfterServerError(.segment("B", false), expecting: "V2")
            }
        }

        enum Kind: String, CaseIterable { case flow, onboarding }
        private enum Audience { case segment(String, Bool), defaultAudience }

        @StorageActor
        private func withSDK(_ kind: Kind, test: @AdaptyActor (Fixture) async throws -> Void) async throws {
            // Other serialized cache tests lower the eviction limit to a few bytes.
            let previous = (Cache.rootDirectory, Cache.maxBytes, Cache.totalBytesUpperBound, Cache.nextEvictionScanAllowedAt)
            let root = prepareCacheTest()
            Cache.maxBytes = 1024 * 1024
            defer {
                cleanupCacheTest(root)
                (Cache.rootDirectory, Cache.maxBytes, Cache.totalBytesUpperBound, Cache.nextEvictionScanAllowedAt) = previous
            }
            try await test(Fixture(kind))
        }

        @AdaptyActor
        private struct Fixture {
            let kind: Kind
            let manager: ProfileManager
            let profileId: String

            init(_ kind: Kind, isTestUser: Bool = false) async throws {
                self.kind = kind
                ProfileStorage.clearProfile()
                profileId = ProfileStorage.userId.profileId
                let configuration = AdaptyConfiguration
                    .builder(withAPIKey: "public_live_185.0000000000000000000000000000000000000000")
                    .with(observerMode: true)
                    .with(backendBaseUrl: URL(string: "https://main.invalid")!)
                    .with(backendBaseUrl: URL(string: "https://fallback.invalid")!, for: .fallback)
                    .with(backendBaseUrl: URL(string: "https://configs.invalid")!, for: .configs)
                    .with(urlProtocolClasses: [PlacementURLProtocol.self])
                    .build()
                let backend = await Backend(with: configuration, environment: Environment.initialTestEnvironment.value)
                let previous = AdaptyConfiguration.ipAddressCollectionDisabled
                AdaptyConfiguration.ipAddressCollectionDisabled = true
                defer { AdaptyConfiguration.ipAddressCollectionDisabled = previous }
                PlacementURLProtocol.stub.prepare(nil, nil, isTestUser: isTestUser)
                let sdk = await Adapty(configuration: configuration, backend: backend)
                Adapty.set(shared: sdk)
                // Profile creation retries indefinitely if a fixture becomes invalid.
                manager = try await withThrowingTimeout(.seconds(15)) { try await sdk.createdProfileManager }
                #expect(PlacementURLProtocol.stub.profileRequests == ["POST"])
                try #require(manager.currentProfile.profileId == profileId)
                try #require(manager.isTestUser == isTestUser)
                try #require(manager.segmentId == "A")
                try #require(await assignments() == [:])
            }

            func moveToB() async throws {
                try #require(manager.segmentId == "A")
                let before = await assignments()
                try await Adapty.updateProfile(params: AdaptyProfileParameters.Builder().with(firstName: "B").build())
                try #require(manager.currentProfile.profileId == profileId)
                try #require(manager.segmentId == "B")
                try #require(await assignments() == before)
            }

            private func assignments() async -> [String: String]? {
                await CrossPlacementStorage.state(for: manager.userId)?.variationIdByPlacements
            }

            func changeEligibility(to eligible: Bool) async throws {
                if eligible {
                    try await manager.syncCrossPlacementState()
                    try #require(await assignments() == [:])
                } else {
                    try await drawOnY()
                }
            }

            func drawOnY(assignments map: [String: String] = ["Y": "VY", "Z": "VZ"]) async throws {
                try await load(.segment("A", true), version: 200, variation: "VY", placement: "Y", draw: map)
                try #require(await assignments() == map)
            }

            func load(
                _ audience: Audience,
                version: Int,
                variation: String,
                policy: AdaptyPlacementFetchPolicy = .reloadRevalidatingCacheData,
                expecting expected: String? = nil,
                placement: String = "X",
                draw: [String: String] = [:]
            ) async throws {
                let request = try expectedRequest(placement, audience)
                let response = try body(placement, version, variation, draw)
                PlacementURLProtocol.stub.prepare(request, response)
                try await check(placement, audience, policy, expected ?? variation, requests: [request])
            }

            func preload(_ audience: Audience, version: Int, variation: String, draw: [String: String] = [:]) async throws {
                let request = try expectedRequest("X", audience)
                PlacementURLProtocol.stub.prepare(request, try body("X", version, variation, draw))
                switch (kind, audience) {
                case (.flow, .segment):
                    try await Adapty.preloadFlows(placementIds: ["X"])
                case (.onboarding, .segment):
                    try await Adapty.preloadOnboardings(placementIds: ["X"])
                case (.flow, .defaultAudience):
                    try await Adapty.preloadFlowsForDefaultAudience(placementIds: ["X"])
                case (.onboarding, .defaultAudience):
                    try await Adapty.preloadOnboardingsForDefaultAudience(placementIds: ["X"], locale: "en")
                }
                #expect(PlacementURLProtocol.stub.requests == [request])
                #expect(PlacementURLProtocol.stub.profileRequests.isEmpty)
            }

            func preloadGroup(_ ids: [String]) async throws {
                switch kind {
                case .flow: try await Adapty.preloadFlows(placementIds: ids)
                case .onboarding: try await Adapty.preloadOnboardings(placementIds: ids)
                }
            }

            nonisolated func key(_ audience: Audience, placement: String = "X") -> Cache.ItemKey {
                let type: Cache.ItemType = kind == .flow ? .flowVariants : .onboardingVariants
                let scope: Cache.ItemKey.Scope = switch audience {
                case let .segment(id, eligible): .segment(id, eligible: eligible)
                case .defaultAudience: .shared
                }
                return .init(scope: scope, itemType: type, itemId: placement)
            }

            @StorageActor
            func expire(_ audience: Audience) throws {
                let meta = try Cache.Meta(from: key(audience).metaFileURL)
                let past = Date(timeIntervalSince1970: 1)
                try Cache.Meta(
                    key: meta.key, size: meta.size, locale: meta.locale, dataVersion: meta.dataVersion,
                    storedAt: past, lastAccessedAt: past
                ).write()
            }

            @StorageActor
            func checkStoredPlacements(_ first: Audience, _ second: Audience) throws {
                for (audience, version, variation) in [(first, 200, "V1"), (second, 100, "V2")] {
                    let key = key(audience)
                    let meta = try Cache.Meta(from: key.metaFileURL)
                    let data = try Data(contentsOf: key.dataFileURL)
                    let expected = try body("X", version, variation, [:])
                    #expect(meta.key == key)
                    #expect(meta.schemaVersion == 2)
                    #expect(meta.dataVersion == version)
                    #expect(meta.size == data.count)
                    #expect(meta.locale?.id == (kind == .onboarding || key.scope == .shared ? "en" : nil))
                    #expect(meta.lastAccessedAt >= meta.storedAt)
                    #expect(data == expected)
                }
            }

            func readCache(_ audience: Audience, variation: String) async throws {
                PlacementURLProtocol.stub.prepare(nil, nil)
                try await check("X", audience, .returnCacheDataElseLoad, variation, requests: [])
            }

            @StorageActor
            func cacheOnboarding(eligible: Bool, locale: String) throws {
                try Cache.write(
                    body("X", 200, locale, [:]),
                    key: key(.segment("A", eligible)),
                    locale: AdaptyLocale(locale), dataVersion: 200
                )
            }

            func reloadAfterServerError(
                _ audience: Audience, expecting variation: String, status: Int = 500,
                policy: AdaptyPlacementFetchPolicy = .reloadRevalidatingCacheData
            ) async throws {
                let request = try expectedRequest("X", audience)
                PlacementURLProtocol.stub.prepare(request, nil, status: status)
                try await check("X", audience, policy, variation, requests: [request])
            }

            func reloadAssignedVariation(_ audience: Audience, variation: String, version: Int) async throws {
                PlacementURLProtocol.stub.prepare(nil, nil)
                try await check("X", audience, .reloadRevalidatingCacheData, variation, requests: [], assigned: (variation, version))
            }

            private func check(
                _ placement: String, _ audience: Audience, _ policy: AdaptyPlacementFetchPolicy,
                _ expected: String, requests: [PlacementRequest], assigned: (id: String, version: Int)? = nil
            ) async throws {
                let before = try #require(await assignments())
                try #require(before[placement] == assigned?.id)
                if case let .segment(segment, eligible) = audience {
                    try #require(manager.segmentId == segment)
                    try #require(before.isEmpty == eligible)
                }
                let eventCount = await EventsStorage.byPriority[.normal]!.eventsCount
                defer {
                    #expect(PlacementURLProtocol.stub.requests == requests)
                    #expect(PlacementURLProtocol.stub.profileRequests.isEmpty)
                }
                let result: any PlacementContent
                switch (kind, audience) {
                case (.flow, .segment):
                    result = try await Adapty.getFlow(placementId: placement, fetchPolicy: policy)
                case (.onboarding, .segment):
                    result = try await Adapty.getOnboarding(placementId: placement, locale: "en", fetchPolicy: policy)
                case (.flow, .defaultAudience):
                    result = try await Adapty.getFlowForDefaultAudience(placementId: placement, fetchPolicy: policy)
                case (.onboarding, .defaultAudience):
                    let onboarding = try await Adapty.getOnboardingForDefaultAudience(placementId: placement, fetchPolicy: policy)
                    #expect(onboarding.requestLocale == .defaultPlacementLocale)
                    result = onboarding
                }
                #expect(result.variationId == expected, "\(kind) \(audience) \(policy)")
                if let assigned { #expect(result.placement.version == assigned.version) }
                #expect(result.placement.audienceVersionId == "audience-\(expected)")
                if placement == "X" { #expect(await assignments() == before) }
                try await checkAssignmentEvent(after: eventCount, result: result)
            }

            @EventsManagerActor
            private func checkAssignmentEvent(after count: Int, result: any PlacementContent) async throws {
                // The SDK enqueues assignment events in a detached task.
                let storage = EventsStorage.byPriority[.normal]!
                let deadline = Date().addingTimeInterval(5)
                while storage.eventsCount == count, Date() < deadline {
                    try await Task.sleep(duration: .milliseconds(1))
                }
                try #require(storage.eventsCount == count + 1)
                let data = try #require(storage.events?.last)
                let event = try #require(JSONSerialization.jsonObject(with: data) as? [String: Any])
                #expect(event["event_name"] as? String == "\(kind.rawValue)_variation_assigned")
                #expect(event["profile_id"] as? String == profileId)
                #expect(event["variation_id"] as? String == result.variationId)
                #expect(event["placement_audience_version_id"] as? String == result.placement.audienceVersionId)
            }

            func expectedVariationRequest(_ placement: String) -> PlacementRequest {
                let parameters = kind == .flow
                    ? "{\"builder_version\":\"\(Adapty.uiBuilderVersion)\",\"store\":\"app_store\"}"
                    : #"{"locale":"en"}"#
                return PlacementRequest(
                    url: "https://main.invalid/sdk/in-apps/public_live_185/\(kind.rawValue)/variations/\(placement)/\(parameters.md5.hexString)/V1/",
                    profile: profileId
                )
            }

            func fetchAssignedVariation(in segment: String, preloadEligibilityBefore404: Bool? = nil) async throws {
                let request = expectedVariationRequest("X")
                if let eligible = preloadEligibilityBefore404 {
                    // Finish the cache write of a preload started before the draw on Y.
                    let key = key(.segment(segment, eligible))
                    let data = try body("X", 100, "V1", [:])
                    let locale = kind == .flow ? nil : AdaptyLocale("en")
                    PlacementURLProtocol.stub.prepare(request, nil, status: 404) {
                        try await Cache.write(data, key: key, locale: locale, dataVersion: 100)
                    }
                } else {
                    PlacementURLProtocol.stub.prepare(request, try body("X", 100, "V1", [:], single: true))
                }
                try await check("X", .segment(segment, false), .reloadRevalidatingCacheData, "V1", requests: [request], assigned: ("V1", 100))
            }

            func expectedRequest(_ placement: String, _ audience: Audience) throws -> PlacementRequest {
                let path = "/sdk/in-apps/public_live_185/\(kind.rawValue)/variations/\(placement)"
                switch audience {
                case let .segment(segment, eligible):
                    var parameters: [String: Any] = ["segment_hash": segment]
                    if kind == .flow {
                        parameters["store"] = "app_store"
                        parameters["builder_version"] = Adapty.uiBuilderVersion
                        if eligible { parameters["cross_placement_eligibility"] = true }
                    } else {
                        parameters["locale"] = "en"
                        parameters["cross_placement_eligibility"] = eligible
                    }
                    let data = try JSONSerialization.data(withJSONObject: parameters, options: .sortedKeys)
                    let hash = String(decoding: data, as: UTF8.self).md5.hexString
                    return PlacementRequest(
                        url: "https://main.invalid\(path)/\(hash)/",
                        profile: profileId,
                        segment: segment,
                        eligibility: String(eligible)
                    )
                case .defaultAudience:
                    let suffix = kind == .flow ? "app_store/\(Adapty.uiBuilderVersion)" : "en"
                    return PlacementRequest(url: "https://configs.invalid\(path)/\(suffix)/fallback.json")
                }
            }

            @StorageActor
            func fallbackFile(version: Int, variation: String) throws -> FallbackPlacements {
                let url = Cache.rootDirectory.appendingPathComponent("fallback.json")
                let placement = try body("X", version, variation, [:])
                let json = """
                {
                  "meta": {"version": \(Adapty.fallbackFormatVersion), "response_created_at": \(version)},
                  "data": {"X": \(String(decoding: placement, as: UTF8.self))}
                }
                """
                try Data(json.utf8).write(to: url)
                return try FallbackPlacements(fileURL: url)
            }

            nonisolated func body(
                _ placement: String, _ version: Int, _ variation: String, _ draw: [String: String], single: Bool = false
            ) throws -> Data {
                var row: [String: Any] = ["variation_id": variation, "weight": 100]
                if !draw.isEmpty { row["cross_placement_info"] = ["placement_with_variation_map": draw] }
                switch kind {
                case .flow:
                    row["flow_id"] = "flow-\(variation)"
                    row["flow_name"] = variation
                    row["variations"] = []
                case .onboarding:
                    row["onboarding_id"] = "onboarding-\(variation)"
                    row["onboarding_name"] = variation
                    row["onboarding_builder"] = ["config_url": "https://example.invalid/\(variation).json"]
                }
                let info: [String: Any] = [
                    "developer_id": placement, "audience_name": "test", "revision": 1, "ab_test_name": "test",
                    "placement_audience_version_id": "audience-\(variation)",
                ]
                let data: Any = single ? row : [row]
                return try JSONSerialization.data(withJSONObject: [
                    "meta": ["placement": info, "response_created_at": version], "data": data,
                ], options: .sortedKeys)
            }
        }
    }
}

private struct PlacementRequest: Hashable {
    var url: String
    var method: String? = "GET"
    var profile: String?
    var segment: String?
    var eligibility: String?
}

private final class PlacementURLProtocol: URLProtocol {
    static let stub = Stub()

    final class Stub: @unchecked Sendable {
        typealias BeforeReply = @Sendable () async throws -> Void

        private let lock = NSLock()
        private var expected: PlacementRequest?
        private var response: Data?
        private var responses: [PlacementRequest: Data] = [:]
        private var segment = "A"
        private var status = 200
        private var identifyAs: String?
        private var testUser = false
        private var cacheId: UUID?
        private var beforeReply: BeforeReply?
        private var beforeProfileReply: BeforeReply?
        private var pendingReply: (() -> Void)?
        private var recorded: [PlacementRequest] = []
        private var profiles: [String] = []

        var requests: [PlacementRequest] { lock.withLock { recorded } }
        var profileRequests: [String] { lock.withLock { profiles } }
        var fetchedSegment: String { lock.withLock { segment } }
        var nextProfileId: String? { lock.withLock { identifyAs } }
        var isTestUser: Bool { lock.withLock { testUser } }
        var disableCacheId: UUID? { lock.withLock { cacheId } }

        func prepare(
            _ request: PlacementRequest?, _ body: Data?, status: Int = 200,
            responses: [PlacementRequest: Data] = [:], fetchedSegment: String = "A",
            identifyAs: String? = nil, isTestUser: Bool? = nil,
            beforeReply: BeforeReply? = nil, beforeProfileReply: BeforeReply? = nil
        ) {
            lock.withLock {
                recorded = []
                profiles = []
                expected = request
                response = body
                self.responses = responses
                segment = fetchedSegment
                self.beforeProfileReply = beforeProfileReply
                self.status = status
                self.identifyAs = identifyAs
                if let isTestUser { testUser = isTestUser }
                cacheId = nil
                self.beforeReply = beforeReply
            }
        }

        @discardableResult
        func recordProfileRequest(_ method: String) -> BeforeReply? {
            lock.withLock {
                profiles.append(method)
                guard method == "GET" else { return nil }
                defer { beforeProfileReply = nil }
                return beforeProfileReply
            }
        }

        func run(_ action: @escaping BeforeReply, then reply: @escaping () -> Void) {
            lock.withLock { pendingReply = reply }
            Task {
                do { try await action() }
                catch { Issue.record(error) }
                let send = lock.withLock {
                    defer { pendingReply = nil }
                    return pendingReply
                }
                send?()
            }
        }

        func reply(to request: PlacementRequest) -> (Int, Data?, BeforeReply?) {
            lock.withLock {
                var request = request
                if testUser, let query = request.url.range(of: "?disable_cache=") {
                    cacheId = UUID(uuidString: String(request.url[query.upperBound...]))
                    request.url.removeSubrange(query.lowerBound...)
                }
                recorded.append(request)
                if let data = responses[request] { return (200, data, nil) }
                guard request == expected else { return (400, nil, nil) }
                defer { beforeReply = nil }
                return (status, response, beforeReply)
            }
        }
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() {}

    override func startLoading() {
        guard let url = request.url else {
            client?.urlProtocol(self, didFailWithError: URLError(.badURL))
            return
        }
        let profile = request.value(forHTTPHeaderField: "adapty-sdk-profile-id")
        let body: Data?
        var beforeReply: Stub.BeforeReply?
        var status = 200
        var headers = ["Content-Type": "application/json"]
        if let profile, url.path == "/sdk/analytics/profiles/\(profile)" {
            beforeReply = Self.stub.recordProfileRequest(request.httpMethod ?? "")
            let updating = request.httpMethod == "PATCH"
            let profileId = request.httpMethod == "POST" ? Self.stub.nextProfileId ?? profile : profile
            let segment = updating ? "B" : Self.stub.fetchedSegment
            headers["x-response-hash"] = "profile-\(segment)"
            body = Data("""
            {"data":{"attributes":{"profile_id":"\(profileId)","segment_hash":"\(segment)","timestamp":\(segment == "B" ? 2 : 1),"is_test_user":\(Self.stub.isTestUser)}}}
            """.utf8)
        } else if url.path == "/sdk/in-apps/public_live_185/products/app_store" {
            body = Data(#"{"data":[]}"#.utf8)
        } else if url.path == "/sdk/in-apps/profile/cross-placement-info" {
            Self.stub.recordProfileRequest("GET cross-placement-info")
            body = Data(#"{"data":{"placement_with_variation_map":{},"version":1}}"#.utf8)
        } else {
            let actual = PlacementRequest(
                url: url.absoluteString, method: request.httpMethod, profile: profile,
                segment: request.value(forHTTPHeaderField: "adapty-profile-segment-hash"),
                eligibility: request.value(forHTTPHeaderField: "adapty-cross-placement-eligibility")
            )
            (status, body, beforeReply) = Self.stub.reply(to: actual)
        }
        let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers)!
        if let beforeReply {
            Self.stub.run(beforeReply) { self.finish(response, body) }
        } else {
            finish(response, body)
        }
    }

    private func finish(_ response: HTTPURLResponse, _ body: Data?) {
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: body ?? Data("{}".utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
}
