//
//  PlacementContent+Cache.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 24.05.2026.
//

import Foundation

extension Cache.ItemKey.Scope {
    init(_ audienceCriteria: AdaptyPlacement.AudienceCriteria?) {
        self = if let audienceCriteria {
           .segment(audienceCriteria.segmentId, eligible: audienceCriteria.crossPlacementEligible)
        } else {
            .shared
        }
    }
}

extension Cache {
    @inlinable
    static func readPlacement<Content: PlacementContent>(
        _ type: Content.Type,
        placementId: String,
        segmentId: String?,
        locale: AdaptyLocale?,
        fetchPolicy: AdaptyPlacementFetchPolicy,
        for userId: AdaptyUserId,
        useFallbackFile fallbackFile: FallbackPlacements? = nil
    ) -> AdaptyPlacement.Draw<Content>? {
        let crossPlacementState = CrossPlacementStorage.state(for: userId)
        if let variationId = crossPlacementState?.variationId(placementId: placementId) {
            return Cache.findPlacementVariation(
                type,
                placementId: placementId,
                variationId: variationId,
                withLocale: locale,
                for: userId,
                inSegmentId: segmentId,
                useFallbackFile: fallbackFile
            )
        } else {
            let audienceCriteria = segmentId.map { AdaptyPlacement.AudienceCriteria(
                segmentId: $0,
                crossPlacementEligible: crossPlacementState?.canParticipateInABTest == true
            )}
            return Cache.readPlacementWithUnknownVariation(
                type,
                placementId: placementId,
                audienceCriteria: audienceCriteria,
                crossPlacementEligible: audienceCriteria.crossPlacementEligible,
                withLocale: locale,
                fetchPolicy: fetchPolicy,
                for: userId,
                useFallbackFile: fallbackFile
            )
        }
    }

    private static func readPlacementWithUnknownVariation<Content: PlacementContent>(
        _ type: Content.Type,
        placementId: String,
        audienceCriteria: AdaptyPlacement.AudienceCriteria?,
        crossPlacementEligible: Bool,
        withLocale locale: AdaptyLocale?,
        fetchPolicy: AdaptyPlacementFetchPolicy,
        for userId: AdaptyUserId,
        useFallbackFile fallbackFile: FallbackPlacements? = nil
    ) -> AdaptyPlacement.Draw<Content>? {
        let jsonDecoder = JSONDecoder()
        Backend.configure(jsonDecoder: jsonDecoder)

        var draw: AdaptyPlacement.Draw<Content>? = Cache.read(
            Content.cacheKey(placementId: placementId, for: audienceCriteria),
            accept: Content.shouldUseExisting(with: fetchPolicy, locale: locale),
            decode: { _, data in
                do {
                    return try jsonDecoder.decodePlacementVariations(
                        crossPlacementEligible: crossPlacementEligible,
                        variationId: nil,
                        withUserId: userId,
                        withRequestLocale: locale,
                        from: data
                    )
                } catch {
                    if case .notFoundVariationId = error as? PlacementDecodingError {
                        throw Cache.DecodeRejected(underlying: error)
                    }
                    throw error
                }
            }
        )

        if let fallbackFile, audienceCriteria == nil {
            draw = Cache.readFallbackPlacement(
                type,
                than: draw,
                placementId: placementId,
                withVariationId: nil,
                requestLocale: locale,
                for: userId,
                fallbackFile: fallbackFile
            )
        }

        guard let draw else { return nil }

        if !CrossPlacementStorage.set(draw: draw) {
            Log.verboseCrosABDrawResult(
                draw: draw,
                variationId: nil,
                crossPlacmentState: CrossPlacementStorage.state(for: userId)
            )
        }

        return draw
    }

    static func findPlacement<Content: PlacementContent>(
        _ type: Content.Type,
        placementId: String,
        withLocale locale: AdaptyLocale?,
        for userId: AdaptyUserId,
        inSegmentId segmentId: String?,
        crossPlacementEligible: Bool
    ) -> AdaptyPlacement.Draw<Content>?  {
        var crossPlacementEligible = crossPlacementEligible
        let audiences: [AdaptyPlacement.AudienceCriteria?]
        if let segmentId {
            audiences = [
                .init(segmentId: segmentId, crossPlacementEligible: crossPlacementEligible),
                .init(segmentId: segmentId, crossPlacementEligible: !crossPlacementEligible),
                .defaultAudience
            ]
        } else {
            crossPlacementEligible = false
            audiences = [
                .defaultAudience
            ]
        }

        var draw: AdaptyPlacement.Draw<Content>?

        for audience in audiences {

            draw = Cache.readPlacementWithUnknownVariation(
                type,
                placementId: placementId,
                audienceCriteria: audience,
                crossPlacementEligible: crossPlacementEligible,
                withLocale: locale,
                fetchPolicy: .returnCacheDataElseLoad,
                for: userId
            )

            crossPlacementEligible = false
            if draw != nil { break }
        }

        // TODO: Consider fallback to another segment.
        return draw
    }

    static func findPlacementVariation<Content: PlacementContent>(
        _ type: Content.Type,
        placementId: String,
        variationId: String,
        withLocale locale: AdaptyLocale?,
        for userId: AdaptyUserId,
        inSegmentId segmentId: String?,
        useFallbackFile fallbackFile: FallbackPlacements? = nil
    ) -> AdaptyPlacement.Draw<Content>? {
        let jsonDecoder = JSONDecoder()
        Backend.configure(jsonDecoder: jsonDecoder)

        var draw: AdaptyPlacement.Draw<Content>?
        let accept = Content.shouldUseExisting(with: .returnCacheDataElseLoad, locale: locale)

        draw = Cache.read(
            Content.cacheKey(variationId: variationId),
            accept: accept,
            decode: { _, data in
                try jsonDecoder.decodePlacement(
                    withUserId: userId,
                    withRequestLocale: locale,
                    from: data
                )
            }
        )

        if draw == nil {
            let audiences: [AdaptyPlacement.AudienceCriteria?] = if let segmentId {
                [
                    .init(segmentId: segmentId, crossPlacementEligible: true),
                    .init(segmentId: segmentId, crossPlacementEligible: false),
                    .defaultAudience
                ]
            } else {
                [
                    .defaultAudience
                ]
            }

            for audience in audiences {
                 let key = Content.cacheKey(placementId: placementId, for: audience)

                 draw = Cache.read(key, accept: accept) { _, data in
                     do {
                         return try jsonDecoder.decodePlacementVariations(
                             crossPlacementEligible: false,
                             variationId: variationId,
                             withUserId: userId,
                             withRequestLocale: locale,
                             from: data
                         )
                     } catch where error as? PlacementDecodingError == .notFoundVariationId {
                         throw Cache.DecodeRejected(underlying: error)
                     }
                 }

                 if draw != nil { break }
             }
        }

        // TODO: Consider looking up the assigned variationId in other segments for the same placement.

        guard let fallbackFile else { return draw }

        return Cache.readFallbackPlacement(
            type,
            than: draw,
            placementId: placementId,
            withVariationId: variationId,
            requestLocale: locale,
            for: userId,
            fallbackFile: fallbackFile
        )
    }

    private static func readFallbackPlacement<Content: PlacementContent>(
        _ type: Content.Type,
        than cachedDraw: AdaptyPlacement.Draw<Content>?,
        placementId: String,
        withVariationId variationId: String?,
        requestLocale: AdaptyLocale?,
        for userId: AdaptyUserId,
        fallbackFile: FallbackPlacements
    ) -> AdaptyPlacement.Draw<Content>? {
        if let cachedDraw,
           cachedDraw.content.placement.version >= fallbackFile.version {
            return cachedDraw
        }

        return (try? fallbackFile.getPlacement(
            type,
            byPlacementId: placementId,
            withVariationId: variationId,
            userId: userId,
            requestLocale: requestLocale
        )) ?? cachedDraw
    }

}
