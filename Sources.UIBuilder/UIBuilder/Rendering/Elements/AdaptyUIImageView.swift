//
//  AdaptyUIImageView.swift
//
//
//  Created by Aleksey Goncharov on 2.4.24..
//

#if canImport(UIKit)

import SwiftUI
import UIKit

extension View {
    @ViewBuilder
    func aspectRatio(_ aspect: VC.AspectRatio, limitWidth: Bool) -> some View {
        switch aspect {
        case .fit:
            aspectRatio(contentMode: .fit)
        case .fill:
            if limitWidth {
                // Takes the image's aspect on an axis without a proposal, where a
                // `GeometryReader` has no length of its own.
                if #available(iOS 16.0, macOS 13.0, visionOS 1.0, *) {
                    AdaptyUIAspectFillLayout(anchor: .top) {
                        aspectRatio(contentMode: .fill)
                    }
                } else {
                    GeometryReader { proxy in
                        self
                            .aspectRatio(contentMode: .fill)
                            .frame(maxWidth: proxy.size.width)
                    }
                }
            } else {
                aspectRatio(contentMode: .fill)
            }
        case .stretch:
            self
        }
    }
}

@MainActor
struct AdaptyUIImageView: View {
    enum InitializationMode {
        case unresolvedAsset(VC.Image)
        case resolvedAsset(AdaptyUIResolvedAsset)
        case resolvedImageAsset(
            asset: AdaptyUIResolvedImageAsset,
            aspect: VC.AspectRatio,
            tint: AdaptyUIResolvedColorAsset?
        )
    }

    private var initializtion: InitializationMode

    init(
        _ initializtion: InitializationMode
    ) {
        self.initializtion = initializtion
    }

    @Environment(\.colorScheme)
    private var colorScheme: ColorScheme
    @Environment(\.adaptyScreenInstance)
    private var screen: VS.ScreenInstance
    @EnvironmentObject
    private var assetsViewModel: AdaptyUIAssetsViewModel
    @EnvironmentObject
    private var flowViewModel: AdaptyUIFlowViewModel

    @ViewBuilder
    private func rasterImage(
        _ uiImage: UIImage?,
        aspect: VC.AspectRatio,
        tint: AdaptyUIResolvedColorAsset?,
        limitWidth: Bool,
        playback: VC.Playback? = nil
    ) -> some View {
        if let uiImage {
            AdaptyUIResizableImage(uiImage: uiImage, tint: tint, playback: playback)
                .aspectRatio(aspect, limitWidth: limitWidth)
        } else {
            EmptyView()
        }
    }

    @ViewBuilder
    private func resolvedImageAssetBody(
        asset: AdaptyUIResolvedImageAsset,
        aspect: VC.AspectRatio,
        tint: AdaptyUIResolvedColorAsset?,
        playback: VC.Playback? = nil
    ) -> some View {
        switch asset {
        case .image(let image):
            rasterImage(
                image,
                aspect: aspect,
                tint: tint,
                limitWidth: true,
                playback: playback
            )
        case .remote(let url, let preview):
            // The preview is always static: it gets no playback.
            RemoteImage(
                url: url,
                placeholder: {
                    if let preview {
                        rasterImage(
                            preview,
                            aspect: aspect,
                            tint: tint,
                            limitWidth: false
                        )
                    } else {
                        EmptyView()
                    }
                },
                onSuccess: { hit in
                    Log.ui.verbose("IMG load success, cache: \(hit), url: \(url)")
                },
                onFailure: { error in
                    Log.ui.verbose("IMG load error, \(error), url: \(url)")
                }
            )
            .resizable()
            .tinted(tint)
            .playback(playback)
            .aspectRatio(aspect, limitWidth: true)
        }
    }

    @ViewBuilder
    private func resolvedAssetBody(
        imageAsset: AdaptyUIResolvedImageAsset?,
        aspect: VC.AspectRatio,
        tintAsset: AdaptyUIResolvedColorAsset?,
        playback: VC.Playback? = nil
    ) -> some View {
        if let imageAsset {
            resolvedImageAssetBody(
                asset: imageAsset,
                aspect: aspect,
                tint: tintAsset,
                playback: playback
            )
        } else {
            Rectangle()
                .onAppear {
                    flowViewModel.reportDidReceiveError(
                        .wrongAssetType("Expected image")
                    )
                }
        }
    }

    var body: some View {
        switch initializtion {
        case .unresolvedAsset(let image):
            let imageAsset = assetsViewModel.resolvedAsset(
                image.asset,
                mode: colorScheme.toVCMode,
                screen: screen
            ).asImageAsset

            let tintAsset = assetsViewModel.resolvedAsset(
                image.tint,
                mode: colorScheme.toVCMode,
                screen: screen
            ).asColorAsset

            resolvedAssetBody(
                imageAsset: imageAsset,
                aspect: image.aspect,
                tintAsset: tintAsset,
                playback: image.playback
            )
        case .resolvedAsset(let imageAsset):
            resolvedAssetBody(
                imageAsset: imageAsset.asImageAsset,
                aspect: .fill,
                tintAsset: nil
            )
        case .resolvedImageAsset(let asset, let aspect, let tint):
            resolvedImageAssetBody(
                asset: asset,
                aspect: aspect,
                tint: tint
            )
        }
    }
}

#endif
