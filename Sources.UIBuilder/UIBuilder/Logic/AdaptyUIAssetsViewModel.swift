//
//  AdaptyUIAssetsViewModel.swift
//  AdaptyUIBuilder
//
//  Created by Alexey Goncharov on 1/16/25.
//

#if canImport(UIKit)

import Combine
import SwiftUI
import UIKit

@MainActor
package class AdaptyUIAssetsViewModel: ObservableObject {
    let logId: String
    let assetsResolver: AdaptyUIAssetsResolver
    let cache: AdaptyUIAssetsCache
    let stateHolder: AdaptyUIStateHolder

    private var cancellables = Set<AnyCancellable>()

    package init(
        logId: String,
        assetsResolver: AdaptyUIAssetsResolver,
        stateHolder: AdaptyUIStateHolder
    ) {
        self.logId = logId
        self.assetsResolver = assetsResolver
        self.stateHolder = stateHolder
        cache = AdaptyUIAssetsCache(
            stateHolder: stateHolder,
            customAssetsResolver: assetsResolver
        )

        stateHolder.objectWillChange
            .sink { [weak self] _ in
                self?.objectWillChange.send()
            }
            .store(in: &cancellables)
    }

    func resolvedAsset(
        _ ref: AdaptyUIConfiguration.AssetReference?,
        mode: VC.Mode,
        screen: VS.ScreenInstance
    ) -> AdaptyUICachedAsset {
        cache.cachedAsset(ref, mode: mode, screen: screen)
    }

    // MARK: - Strings Assets Logic

    enum ProductInfoContainer {
        case notApplicable
        case notFound
        case found(ProductResolver)
    }

    func resolvedText(
        _ ref: VC.StringReference,
        screen: VS.ScreenInstance,
        productsInfoProvider: ProductsInfoProvider?
    ) -> (
        richText: VC.RichText,
        tagValues: [String: AdaptyUIConfiguration.StringReference.TagValue]?,
        productInfo: ProductInfoContainer
    ) {
        switch ref {
        case let .stringId(stringId, tagValues):
            let text = try? stateHolder.current.richText(stringId)
            return (
                richText: text ?? .empty,
                tagValues: tagValues,
                productInfo: .notApplicable
            )
        case let .variable(variable):
            if let stringId = try? stateHolder.current.getValue(
                String.self,
                variable: variable,
                screenInstance: screen
            ) {
                let text = try? stateHolder.current.richText(stringId)
                return (
                    richText: text ?? .empty,
                    tagValues: nil,
                    productInfo: .notApplicable
                )
            } else {
                return (
                    richText: .empty,
                    tagValues: nil,
                    productInfo: .notApplicable
                )
            }
        case let .product(product):
            switch product {
            case let .id(productId, sufix):
                let productResolver = productsInfoProvider?.productInfo(by: productId)
                let text = try? stateHolder.current.richText(
                    adaptyProductId: productId,
                    billingPlan: productResolver?.billingPlan,
                    paymentMode: productResolver?.paymentMode,
                    suffix: sufix
                )
                return (
                    richText: text ?? .empty,
                    tagValues: nil,
                    productInfo: productResolver.map { .found($0) } ?? .notFound
                )
            case let .variable(variable, sufix):
                guard let productId = try? stateHolder.current.getValue(
                    String.self,
                    variable: variable,
                    screenInstance: screen
                ) else {
                    let text = try? stateHolder.current.richTextForNonSelectedProduct(suffix: sufix)
                    return (
                        richText: text ?? .empty,
                        tagValues: nil,
                        productInfo: .notApplicable
                    )
                }

                let productResolver = productsInfoProvider?.productInfo(by: productId)
                let text = try? stateHolder.current.richText(
                    adaptyProductId: productId,
                    billingPlan: productResolver?.billingPlan,
                    paymentMode: productResolver?.paymentMode,
                    suffix: sufix
                )
                return (
                    richText: text ?? .empty,
                    tagValues: nil,
                    productInfo: productResolver.map { .found($0) } ?? .notFound
                )
            }
        }
    }

    /// The whole localized string for `stringId` as plain text, for places that
    /// cannot show attributes: alert dialogs, URLs.
    ///
    /// Tags go through the same resolution as text elements, attributes are
    /// dropped. There is no product, so product tags never resolve and the
    /// string takes its localization fallback. `nil` when the id is not
    /// localized or neither the string nor its fallback resolves.
    func plainText(
        _ stringId: VC.StringIdentifier,
        screen: VS.ScreenInstance,
        stateViewModel: AdaptyUIStateViewModel,
        customTagResolver: AdaptyUITagResolver,
        showsDebugPlaceholders: Bool
    ) -> String? {
        let (richText, tagValues, _) = resolvedText(
            .stringId(stringId, nil),
            screen: screen,
            productsInfoProvider: nil
        )

        guard !richText.isEmpty, let attributed = richText.convertToAttributedString(
            defaultAttributes: nil,
            assetsCache: cache,
            stateViewModel: stateViewModel,
            tagValues: tagValues,
            internalTagResolver: nil,
            customTagResolver: customTagResolver,
            productInfo: nil,
            colorScheme: .light, // attributes are dropped, the scheme picks nothing
            screen: screen,
            showsDebugPlaceholders: showsDebugPlaceholders
        ) else { return nil }

        // Inline images come as attachment runs on U+FFFC, which plain text cannot carry.
        return String(attributed.characters).replacingOccurrences(of: "\u{FFFC}", with: "")
    }

    // MARK: - Video Player Logic

    /// Every video element has a player of its own. Screens that show the same video are mounted
    /// together during a transition, and a shared player would obey both of them.
    struct PlayerKey: Hashable {
        let navigatorId: VC.NavigatorIdentifier
        /// `nil` for an element of the navigator itself: it belongs to no screen.
        let screenInstanceId: String?
        /// Index in the elements of the screen or, without a screen, of the navigator.
        let elementIndex: VC.ElementIndex
        let videoId: String
        /// Another screen may be opened under the same instance id.
        let playback: VC.Playback
    }

    private var playerManagers = [PlayerKey: AdaptyUIVideoPlayerManager]()

    package func prepareForReuse() {
        Log.ui.verbose("#\(logId)# prepareForReuse")
        playerManagers.removeAll()
    }

    func getOrCreatePlayerManager(
        for video: AdaptyUIResolvedVideoAsset,
        key: PlayerKey,
        onPlayToEnd: (() -> Void)?
    ) -> AdaptyUIVideoPlayerManager {
        if let manager = playerManagers[key] {
            manager.onPlayToEnd = onPlayToEnd
            return manager
        }

        let manager = AdaptyUIVideoPlayerManager(
            asset: video.asset,
            playback: key.playback
        )
        manager.onPlayToEnd = onPlayToEnd

        playerManagers[key] = manager

        return manager
    }
}

#endif

