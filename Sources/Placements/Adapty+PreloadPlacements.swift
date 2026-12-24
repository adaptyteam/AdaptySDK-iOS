//
//  Adapty+PreloadPlacements.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 17.06.2026.
//

import AdaptyUIBuilder
import Foundation

private let log = Log.default

public extension Adapty {
    nonisolated static func preloadFlows(
        placementIds: [String],
        loadTimeout: TimeInterval? = nil
    ) async throws(AdaptyError) {
        let placementIds = Set(placementIds.compactMap {
            let placementId = $0.trimmed
            return placementId.isEmpty ? nil : placementId
        })
        let loadTimeout = (loadTimeout.map(AdaptyDuration.seconds) ?? .defaultLoadPlacementTimeout).allowedLoadPlacementTimeout

        let logParams: EventParameters = [
            "placement_ids": placementIds,
        ]

        return try await withActivatedSDK(methodName: .preloadFlows, logParams: logParams) { sdk throws(AdaptyError) in
            try await sdk.preloadPlacements(
                AdaptyFlow.self,
                placementIds: placementIds,
                loadTimeout: loadTimeout
            )
        }
    }

    nonisolated static func preloadOnboardings(
        placementIds: [String],
        locale: String? = nil,
        loadTimeout: TimeInterval? = nil
    ) async throws(AdaptyError) {
        let placementIds = Set(placementIds.compactMap {
            let placementId = $0.trimmed
            return placementId.isEmpty ? nil : placementId
        })
        let locale = locale.trimmed.nonEmptyOrNil.map { AdaptyLocale($0) } ?? .defaultPlacementLocale
        let loadTimeout = (loadTimeout.map(AdaptyDuration.seconds) ?? .defaultLoadPlacementTimeout).allowedLoadPlacementTimeout

        let logParams: EventParameters = [
            "placement_ids": placementIds,
            "locale": locale,
        ]

        return try await withActivatedSDK(methodName: .preloadOnboardings, logParams: logParams) { sdk throws(AdaptyError) in
            try await sdk.preloadPlacements(
                AdaptyOnboarding.self,
                placementIds: placementIds,
                locale: locale,
                loadTimeout: loadTimeout
            )
        }
    }

    private func preloadPlacements(
        _ type: (some PlacementContent).Type,
        placementIds: Set<String>,
        locale: AdaptyLocale? = nil,
        loadTimeout: AdaptyDuration
    ) async throws(AdaptyError) {
        guard placementIds.isNotEmpty else { return }

        var (userId, isTestUser) = {
            let manager = profileManager
            return (
                userId: manager?.userId ?? profileStorage.userId,
                isTestUser: manager?.isTestUser ?? false
            )
        }()

        let preloaded: [String: HTTPError?]
        let startTaskTime = AdaptyContinuousClock.now

        do {
            preloaded = try await withThrowingTimeout(max(loadTimeout - .milliseconds(500), .milliseconds(500))) {
                let (createdUserId, createdIsTestUser) = try await { @AdaptyActor in
                    let manager = try await self.createdProfileManager
                    return (
                        manager.userId,
                        manager.isTestUser
                    )
                }()

                if createdUserId.isNotEqualProfileId(userId) {
                    log.verbose("preloadPlacements: profile changed from \(userId) to \(createdUserId)")
                    userId = createdUserId
                }

                isTestUser = createdIsTestUser

                return try await self.preloadBackendPlacementsWithRepeatWrongSegmentId(
                    type,
                    placementIds,
                    locale,
                    userId,
                    isTestUser
                )
            }
        } catch is TimeoutError {
            preloaded = [:]
        } catch let error as AdaptyError {
            throw error
        } catch {
            throw .unknown(error)
        }

        let placementIdsForDefaultAudience = placementIds
            .filter { placementId in
                switch preloaded[placementId] {
                case nil: true
                case .some(nil): false
                case let .some(error?): Backend.canUseFallbackServer(error)
                }
            }

        var preloadedForDefaultAudience: [String: HTTPError?] = [:]
        if placementIdsForDefaultAudience.isNotEmpty {
            preloadedForDefaultAudience = await preloadBackendPlacementsForDefaultAudience(
                type,
                httpFallbackSession,
                Set(placementIdsForDefaultAudience),
                locale,
                userId,
                isTestUser,
                max(loadTimeout - (AdaptyContinuousClock.now - startTaskTime), .milliseconds(500))
            )
        }

        let errors = preloaded.merging(preloadedForDefaultAudience, uniquingKeysWith: { _, other in
            other
        }).compactMapValues { $0?.asAdaptyError }

        if errors.isNotEmpty {
            throw PreloadPlacementsError(errors).asAdaptyError
        }
    }

    private func preloadBackendPlacementsWithRepeatWrongSegmentId(
        _ type: (some PlacementContent).Type,
        _ placementIds: Set<String>,
        _ locale: AdaptyLocale?,
        _ userId: AdaptyUserId,
        _ isTestUser: Bool
    ) async throws -> [String: HTTPError?] {
        guard placementIds.isNotEmpty else { return [:] }

        var results = try await preloadBackendPlacements(
            type,
            placementIds,
            locale,
            userId,
            isTestUser
        )

        repeat {
            let rejectedSegments = results.values.compactMap { result -> String? in
                guard let error = result.error, Backend.wrongProfileSegmentId(error) else { return nil }
                return result.audienceCriteria?.segmentId
            }

            guard !rejectedSegments.isEmpty else { break }
            let manager = try profileManager(withProfileId: userId).orThrows()
            var currentSegmentId = manager.segmentId
            if rejectedSegments.contains(currentSegmentId) {
                _ = await manager.fetchProfile()
                currentSegmentId = try profileManager(withProfileId: userId).orThrows().segmentId
                guard !rejectedSegments.contains(currentSegmentId) else { break }
            }

            let outdatedIds = Self.outdatedPreloadPlacementIds(results, currentSegmentId: currentSegmentId)
            log.verbose("preloadPlacements: current segmentId = \(currentSegmentId), reloading \(outdatedIds.count) placement(s)")

            let reloaded = try await preloadBackendPlacements(
                type,
                outdatedIds,
                locale,
                userId,
                isTestUser
            )

            results.merge(reloaded) { _, new in new }

        } while !Task.isCancelled

        return results.mapValues { $0.error }
    }

    nonisolated internal static func outdatedPreloadPlacementIds(
        _ results: [String: (audienceCriteria: AdaptyPlacement.AudienceCriteria?, error: HTTPError?)],
        currentSegmentId: String
    ) -> Set<String> {
        Set(results.compactMap { placementId, result in
            guard let criteria = result.audienceCriteria, criteria.segmentId != currentSegmentId else { return nil }
            return placementId
        })
    }

    private func preloadBackendPlacements(
        _ type: (some PlacementContent).Type,
        _ placementIds: Set<String>,
        _ locale: AdaptyLocale?,
        _ userId: AdaptyUserId,
        _ isTestUser: Bool
    ) async throws -> [String: (audienceCriteria: AdaptyPlacement.AudienceCriteria?, error: HTTPError?)] {
        guard placementIds.isNotEmpty else { return [:] }

        let session = httpSession
        let apiKeyPrefix = apiKeyPrefix

        return try await withThrowingTaskGroup(
            of: (placementId: String, audienceCriteria: AdaptyPlacement.AudienceCriteria?, error: HTTPError?).self
        ) { group in
            let crossPlacementState = await CrossPlacementStorage.state(for: userId)
            let crossPlacementEligible = crossPlacementState?.canParticipateInABTest ?? false
            for placementId in placementIds {
                if let variationId = crossPlacementState?.variationId(placementId: placementId) {
                    group.addTask {
                        do throws(HTTPError) {
                            try await session.preloadPlacement(
                                type,
                                apiKeyPrefix: apiKeyPrefix,
                                userId: userId,
                                placementId: placementId,
                                variationId: variationId,
                                locale: locale,
                                disableServerCache: isTestUser
                            )
                            return (placementId, nil, nil)
                        } catch {
                            return (placementId, nil, error)
                        }
                    }
                } else {
                    group.addTask { @AdaptyActor @Sendable in
                        let audienceCriteria = AdaptyPlacement.AudienceCriteria(
                            segmentId: try self.profileManager(withProfileId: userId).orThrows().segmentId,
                            crossPlacementEligible: crossPlacementEligible
                        )
                        do throws(HTTPError) {
                            try await session.preloadPlacementVariations(
                                type,
                                apiKeyPrefix: apiKeyPrefix,
                                userId: userId,
                                placementId: placementId,
                                locale: locale,
                                audienceCriteria: audienceCriteria,
                                disableServerCache: isTestUser
                            )
                            return (placementId, audienceCriteria, nil)
                        } catch {
                            return (placementId, audienceCriteria, error)
                        }
                    }
                }
            }

            var result = [String: (AdaptyPlacement.AudienceCriteria?, HTTPError?)]()
            result.reserveCapacity(placementIds.count)
            for try await (placementId, audienceCriteria, error) in group {
                result[placementId] = (audienceCriteria, error)
            }
            return result
        }
    }
}
