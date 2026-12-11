//
//  AdaptyUITextView.swift
//
//
//  Created by Aleksey Goncharov on 2.4.24..
//

#if canImport(UIKit)

import SwiftUI

struct AdaptyUITextView: View {
    @EnvironmentObject
    private var assetsViewModel: AdaptyUIAssetsViewModel
    @EnvironmentObject
    private var stateViewModel: AdaptyUIStateViewModel
    @EnvironmentObject
    private var productsViewModel: AdaptyUIProductsViewModel
    @EnvironmentObject
    private var customTagResolverViewModel: AdaptyUITagResolverViewModel
    @ObservedObject
    private var remoteImages = AdaptyUIRichTextRemoteImages.shared

    private var text: VC.Text

    @Environment(\.colorScheme)
    private var colorScheme: ColorScheme
    @Environment(\.adaptyScreenInstance)
    private var screen: VS.ScreenInstance
    @Environment(\.adaptyShowsDebugPlaceholders)
    private var showsDebugPlaceholders: Bool

    init(_ text: VC.Text) {
        self.text = text
    }

    var body: some View {
        let (richText, tagValues, productInfo) = assetsViewModel.resolvedText(
            text.value,
            screen: screen,
            productsInfoProvider: productsViewModel
        )

        let defaultFontAsset = assetsViewModel.cache.cachedAsset(
            text.defaultTextAttributes?.fontAssetId,
            mode: colorScheme.toVCMode,
            screen: screen
        ).asFontAsset

        let baseFont = defaultFontAsset?.font ?? .adaptyDefaultFont
        let font = text.defaultTextAttributes?.size.map { baseFont.withSize(CGFloat($0)) } ?? baseFont
        let lineHeight = (text.defaultTextAttributes?.lineHeight ?? defaultFontAsset?.defaultLineHeight).map { CGFloat($0) }

        switch productInfo {
        case .notApplicable:
            richText
                .convertToSwiftUIText(
                    defaultAttributes: text.defaultTextAttributes,
                    assetsCache: assetsViewModel.cache,
                    stateViewModel: stateViewModel,
                    tagValues: tagValues,
                    internalTagResolver: nil,
                    customTagResolver: customTagResolverViewModel,
                    productInfo: nil,
                    colorScheme: colorScheme,
                    screen: screen,
                    showsDebugPlaceholders: showsDebugPlaceholders
                )
                .multilineTextAlignment(text.horizontalAlign)
                .lineLimit(text.maxRows)
                .minimumScaleFactor(text.overflowMode.contains(.scale) ? 0.1 : 1.0)
                .lineHeightMultiple(lineHeight, font: font)
        case .notFound:
            richText
                .convertToSwiftUIText(
                    defaultAttributes: text.defaultTextAttributes,
                    assetsCache: assetsViewModel.cache,
                    stateViewModel: stateViewModel,
                    tagValues: tagValues,
                    internalTagResolver: nil,
                    customTagResolver: customTagResolverViewModel,
                    productInfo: nil,
                    colorScheme: colorScheme,
                    screen: screen,
                    placeholder: true,
                    showsDebugPlaceholders: showsDebugPlaceholders
                )
                .multilineTextAlignment(text.horizontalAlign)
                .lineLimit(text.maxRows)
                .minimumScaleFactor(text.overflowMode.contains(.scale) ? 0.1 : 1.0)
                .lineHeightMultiple(lineHeight, font: font)
                .redacted(reason: .placeholder)
        case let .found(productInfoModel):
            richText
                .convertToSwiftUIText(
                    defaultAttributes: text.defaultTextAttributes,
                    assetsCache: assetsViewModel.cache,
                    stateViewModel: stateViewModel,
                    tagValues: tagValues,
                    internalTagResolver: nil,
                    customTagResolver: customTagResolverViewModel,
                    productInfo: productInfoModel,
                    colorScheme: colorScheme,
                    screen: screen,
                    showsDebugPlaceholders: showsDebugPlaceholders
                )
                .multilineTextAlignment(text.horizontalAlign)
                .lineLimit(text.maxRows)
                .minimumScaleFactor(text.overflowMode.contains(.scale) ? 0.1 : 1.0)
                .lineHeightMultiple(lineHeight, font: font)
        }
    }
}

extension AdaptyUIBuilder {
    enum RichTextError: Error {
        case tagReplacementNotFound
    }
}

/// Resolves a single rich text tag to its replacement string.
///
/// Shared by the `Text` renderer and by the plain string form used to expose
/// element strings to custom elements, so both apply the same resolution order:
/// internal resolver, virtual currency tags, app tag resolver, tag values of the
/// string reference, product tags.
@MainActor
func richTextTagReplacement(
    tag: String,
    converter: AdaptyUITagValueConverter?,
    stateViewModel: AdaptyUIStateViewModel,
    tagValues: [String: AdaptyUIConfiguration.StringReference.TagValue]?,
    internalTagResolver: AdaptyUIInternalTagResolver?,
    customTagResolver: AdaptyUITagResolver,
    productInfo: ProductResolver?,
    screen: VS.ScreenInstance,
    showsDebugPlaceholders: Bool
) throws -> String {
    if let anyValue = internalTagResolver?(tag),
       let convertedValue = converter?.toString(anyValue)
    {
        return convertedValue
    }

    // Virtual currency tags are resolved by the SDK alone: the app's tag resolver is not
    // asked, and a missing balance goes straight to the string's fallback.
    if let virtualCurrencyTag = VirtualCurrencyTag(tag) {
        let balances = AdaptyUIProfileState.shared.virtualCurrencies
        let value: Int? = switch virtualCurrencyTag.field {
        case .available: balances?[virtualCurrencyTag.currency]
        case nil: nil
        }
        if let value {
            return converter?.toString(value) ?? String(value)
        }
        let reason = if virtualCurrencyTag.field == nil {
            "unknown field"
        } else if balances == nil {
            "virtual currencies unknown"
        } else {
            "no such virtual currency"
        }
        Log.ui.debug("#\(stateViewModel.logId)# tag \(tag) unresolved: \(reason)")

        guard showsDebugPlaceholders else {
            throw AdaptyUIBuilder.RichTextError.tagReplacementNotFound
        }
        return "<tag:\(tag)>"
    }

    if let customTagResult = customTagResolver.replacement(for: tag) {
        return customTagResult
    }

    if let tagValue = tagValues?[tag] {
        return switch tagValue {
        case let .value(value):
            value
        case let .variable(variable):
            stateViewModel.getTagValue(
                variable,
                converter: converter,
                defaultValue: showsDebugPlaceholders ? "<var:\(variable.path.joined(separator: "."))}>" : "",
                screen: screen
            )
        }
    }

    if let productTag = TextProductTag(rawValue: tag),
       let productTagResult = productInfo?.value(byTag: productTag)
    {
        return switch productTagResult {
        case .notApplicable: ""
        case let .value(string): string
        }
    }

    guard showsDebugPlaceholders else {
        throw AdaptyUIBuilder.RichTextError.tagReplacementNotFound
    }

    return "<tag:\(tag)>"
}

@MainActor
extension [VC.RichText.Item] {
    /// Whole rich text as one `AttributedString`.
    ///
    /// Mirrors `convertToSwiftUITextThrowingError` for everything except inline
    /// images: SwiftUI `Text` does not render attachments carried by an
    /// `AttributedString` on any iOS version, so images are carried as
    /// `NSTextAttachment` on a `U+FFFC` run. A host rendering into `UILabel` or
    /// `UITextView` draws them; SwiftUI `Text` silently drops them.
    func convertToAttributedStringThrowingError(
        assetsCache: AdaptyUIAssetsCache,
        stateViewModel: AdaptyUIStateViewModel,
        tagValues: [String: AdaptyUIConfiguration.StringReference.TagValue]?,
        internalTagResolver: AdaptyUIInternalTagResolver?,
        customTagResolver: AdaptyUITagResolver,
        productInfo: ProductResolver?,
        colorScheme: ColorScheme,
        screen: VS.ScreenInstance,
        showsDebugPlaceholders: Bool,
        fallbackColor: Color? = nil,
        fallbackFont: Font? = nil
    ) throws -> AttributedString {
        try reduce(into: AttributedString()) { partialResult, item in
            switch item {
            case .unknown:
                break
            case let .text(value, attr, action):
                partialResult += AttributedString.createFrom(
                    value: value,
                    link: action?.asURL,
                    attributes: attr,
                    assetsCache: assetsCache,
                    colorScheme: colorScheme,
                    fallbackColor: fallbackColor,
                    fallbackFont: fallbackFont
                )
            case let .tag(value, attr, converter, action):
                let replacement = try richTextTagReplacement(
                    tag: value,
                    converter: converter,
                    stateViewModel: stateViewModel,
                    tagValues: tagValues,
                    internalTagResolver: internalTagResolver,
                    customTagResolver: customTagResolver,
                    productInfo: productInfo,
                    screen: screen,
                    showsDebugPlaceholders: showsDebugPlaceholders
                )
                partialResult += AttributedString.createFrom(
                    value: replacement,
                    link: action?.asURL,
                    attributes: attr,
                    assetsCache: assetsCache,
                    colorScheme: colorScheme,
                    fallbackColor: fallbackColor,
                    fallbackFont: fallbackFont
                )
            case let .image(value, attr):
                guard let run = AttributedString.attachmentRun(
                    asset: value,
                    attributes: attr,
                    assetsCache: assetsCache,
                    colorScheme: colorScheme,
                    screen: screen
                ) else { return }
                partialResult += run
            }
        }
    }
}

@MainActor
extension [VC.RichText.Item] {
    func convertToSwiftUITextThrowingError(
        assetsCache: AdaptyUIAssetsCache,
        stateViewModel: AdaptyUIStateViewModel,
        tagValues: [String: AdaptyUIConfiguration.StringReference.TagValue]?,
        internalTagResolver: AdaptyUIInternalTagResolver?,
        customTagResolver: AdaptyUITagResolver,
        productInfo: ProductResolver?,
        colorScheme: ColorScheme,
        screen: VS.ScreenInstance,
        showsDebugPlaceholders: Bool
    ) throws -> Text {
        try reduce(Text("")) {
            partialResult,
            item in
            switch item {
            case .unknown:
                return partialResult
            case let .text(value, attr, action):
                return partialResult + Text(
                    AttributedString.createFrom(
                        value: value,
                        link: action?.asURL,
                        attributes: attr,
                        assetsCache: assetsCache,
                        colorScheme: colorScheme
                    )
                )
            case let .tag(value, attr, converter, action):
                let tagReplacementResult = try richTextTagReplacement(
                    tag: value,
                    converter: converter,
                    stateViewModel: stateViewModel,
                    tagValues: tagValues,
                    internalTagResolver: internalTagResolver,
                    customTagResolver: customTagResolver,
                    productInfo: productInfo,
                    screen: screen,
                    showsDebugPlaceholders: showsDebugPlaceholders
                )

                return partialResult + Text(
                    AttributedString.createFrom(
                        value: tagReplacementResult,
                        link: action?.asURL,
                        attributes: attr,
                        assetsCache: assetsCache,
                        colorScheme: colorScheme
                    )
                )
            case let .image(value, attr):
                let imageResolvedAsset = assetsCache.cachedAsset(
                    value,
                    mode: colorScheme.toVCMode,
                    screen: screen
                ).asImageAsset

                let fontResolvedAsset = assetsCache.cachedAsset(
                    attr?.fontAssetId,
                    mode: colorScheme.toVCMode
                ).asFontAsset

                let tintResolvedAsset = assetsCache.cachedAsset(
                    attr?.imageTintColor,
                    mode: colorScheme.toVCMode
                ).asColorAsset?.uiColor

                guard let uiImage = imageResolvedAsset?.textAttachmentImage(
                    font: fontResolvedAsset?.font ?? .adaptyDefaultFont
                ) else {
                    return partialResult
                }

                if let tint = tintResolvedAsset {
                    return partialResult + Text(
                        Image(uiImage: uiImage)
                            .renderingMode(.template)
                    ).foregroundColor(Color(tint))
                } else {
                    return partialResult + Text(
                        Image(uiImage: uiImage)
                    )
                }
            }
        }
    }
}

@MainActor
extension VC.RichText {
    /// `AttributedString` form, mirroring `convertToSwiftUIText` including the
    /// fallback. `nil` when neither the items nor the fallback resolve.
    func convertToAttributedString(
        defaultAttributes: VC.TextAttributes?,
        assetsCache: AdaptyUIAssetsCache,
        stateViewModel: AdaptyUIStateViewModel,
        tagValues: [String: AdaptyUIConfiguration.StringReference.TagValue]?,
        internalTagResolver: AdaptyUIInternalTagResolver?,
        customTagResolver: AdaptyUITagResolver,
        productInfo: ProductResolver?,
        colorScheme: ColorScheme,
        screen: VS.ScreenInstance,
        showsDebugPlaceholders: Bool,
        fallbackColor: Color? = nil,
        fallbackFont: Font? = nil
    ) -> AttributedString? {
        let resolvedAttributes = assetsCache.resolveDataBinding(defaultAttributes, screen)

        func convert(_ items: [Item]) throws -> AttributedString {
            try items
                .apply(defaultAttributes: resolvedAttributes)
                .convertToAttributedStringThrowingError(
                    assetsCache: assetsCache,
                    stateViewModel: stateViewModel,
                    tagValues: tagValues,
                    internalTagResolver: internalTagResolver,
                    customTagResolver: customTagResolver,
                    productInfo: productInfo,
                    colorScheme: colorScheme,
                    screen: screen,
                    showsDebugPlaceholders: showsDebugPlaceholders,
                    fallbackColor: fallbackColor,
                    fallbackFont: fallbackFont
                )
        }

        if let result = try? convert(items) { return result }
        guard let fallback else { return nil }
        return try? convert(fallback)
    }
}

@MainActor
extension VC.RichText {
    func convertToSwiftUIText(
        defaultAttributes: VC.TextAttributes?,
        assetsCache: AdaptyUIAssetsCache,
        stateViewModel: AdaptyUIStateViewModel,
        tagValues: [String: AdaptyUIConfiguration.StringReference.TagValue]?,
        internalTagResolver: AdaptyUIInternalTagResolver?,
        customTagResolver: AdaptyUITagResolver,
        productInfo: ProductResolver?,
        colorScheme: ColorScheme,
        screen: VS.ScreenInstance,
        placeholder: Bool = false,
        showsDebugPlaceholders: Bool = false
    ) -> Text {
        if placeholder {
            let reducedString = items.reduce("") { partialResult, item in
                switch item {
                case let .text(value, _, _):
                    partialResult + value
                case let .tag(value, _, _, _):
                    partialResult + value
                default:
                    partialResult
                }
            }
            return Text(reducedString)
        } else {
            let result: Text

            let defaultAttributes = assetsCache.resolveDataBinding(defaultAttributes, screen)

            do {
                result = try items
                    .apply(defaultAttributes: defaultAttributes)
                    .convertToSwiftUITextThrowingError(
                        assetsCache: assetsCache,
                        stateViewModel: stateViewModel,
                        tagValues: tagValues,
                        internalTagResolver: internalTagResolver,
                        customTagResolver: customTagResolver,
                        productInfo: productInfo,
                        colorScheme: colorScheme,
                        screen: screen,
                        showsDebugPlaceholders: showsDebugPlaceholders
                    )
            } catch {
                if let fallback, let fallbackText = try? fallback
                    .apply(defaultAttributes: defaultAttributes)
                    .convertToSwiftUITextThrowingError(
                        assetsCache: assetsCache,
                        stateViewModel: stateViewModel,
                        tagValues: tagValues,
                        internalTagResolver: internalTagResolver,
                        customTagResolver: customTagResolver,
                        productInfo: productInfo,
                        colorScheme: colorScheme,
                        screen: screen,
                        showsDebugPlaceholders: showsDebugPlaceholders
                    )
                {
                    Log.ui.debug("#\(stateViewModel.logId)# text rendered from its fallback")
                    result = fallbackText
                } else {
                    Log.ui.debug("#\(stateViewModel.logId)# text rendered empty: \(fallback == nil ? "no fallback" : "fallback unresolved too")")
                    result = Text("")
                }
            }

            return result
        }
    }
}

extension UIImage {
    func imageWith(newSize: CGSize) -> UIImage {
        let image = UIGraphicsImageRenderer(size: newSize).image { _ in
            draw(in: CGRect(origin: .zero, size: newSize))
        }

        return image.withRenderingMode(renderingMode)
    }
}

@MainActor
extension AttributedString {
    static func createFrom(
        value: String,
        link: URL?,
        attributes: VC.RichText.Attributes?,
        assetsCache: AdaptyUIAssetsCache,
        colorScheme: ColorScheme,
        fallbackColor: Color? = nil,
        fallbackFont: Font? = nil
    ) -> AttributedString {
        let foregroundColorAsset = assetsCache.cachedAsset(
            attributes?.txtColor,
            mode: colorScheme.toVCMode
        ).asColorAsset

        let fontAsset = assetsCache.cachedAsset(
            attributes?.fontAssetId,
            mode: colorScheme.toVCMode
        ).asFontAsset

        var result = AttributedString(value)

        if let color = foregroundColorAsset?.uiColor ?? fontAsset?.defaultColor.uiColor {
            result.foregroundColor = color
        } else if let fallbackColor {
            // Kept as `Color`, not converted to `UIColor`, so `.primary` stays adaptive.
            result.foregroundColor = fallbackColor
        } else {
            result.foregroundColor = .adaptyDefaultTextColor
        }

        if fontAsset == nil, attributes?.size == nil, let fallbackFont {
            result.font = fallbackFont
        } else {
            let baseFont = fontAsset?.font ?? .adaptyDefaultFont
            if let size = attributes?.size, CGFloat(size) != baseFont.pointSize {
                result.font = baseFont.withSize(size)
            } else {
                result.font = baseFont
            }
        }

        if let backgroundColor = assetsCache.cachedAsset(
            attributes?.background,
            mode: colorScheme.toVCMode
        ).asColorAsset?.uiColor {
            result.backgroundColor = backgroundColor
        }

        if attributes?.strike ?? false {
            result.strikethroughStyle = .single
        }

        if attributes?.underline ?? false {
            result.underlineStyle = .single
        }

        if let letterSpacing = attributes?.letterSpacing ?? fontAsset?.defaultLetterSpacing {
            result.kern = CGFloat(letterSpacing)
        }

        result.link = link

        return result
    }
}

@MainActor
extension AttributedString {
    /// A single `U+FFFC` run carrying the inline image as an `NSTextAttachment`.
    ///
    /// The image is pre-scaled to the cap height of the surrounding font, as on
    /// the `Text` path, and pre-tinted: `tintColor` does not reach attachments,
    /// so the bitmap has to carry the colour itself.
    static func attachmentRun(
        asset: VC.AssetReference,
        attributes: VC.RichText.Attributes?,
        assetsCache: AdaptyUIAssetsCache,
        colorScheme: ColorScheme,
        screen: VS.ScreenInstance
    ) -> AttributedString? {
        let imageAsset = assetsCache.cachedAsset(
            asset,
            mode: colorScheme.toVCMode,
            screen: screen
        ).asImageAsset

        let fontAsset = assetsCache.cachedAsset(
            attributes?.fontAssetId,
            mode: colorScheme.toVCMode
        ).asFontAsset

        guard var image = imageAsset?.textAttachmentImage(
            font: fontAsset?.font ?? .adaptyDefaultFont
        ) else { return nil }

        if let tint = assetsCache.cachedAsset(
            attributes?.imageTintColor,
            mode: colorScheme.toVCMode
        ).asColorAsset?.uiColor {
            image = image.withTintColor(tint, renderingMode: .alwaysOriginal)
        }

        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = CGRect(origin: .zero, size: image.size)

        var run = AttributedString("\u{FFFC}")
        run.attachment = attachment
        return run
    }
}

@MainActor
extension AdaptyUIResolvedImageAsset {
    private var uiImage: UIImage? {
        switch self {
        case let .image(image):
            image
        case let .remote(url, preview):
            AdaptyUIRichTextRemoteImages.shared.image(url) ?? preview
        }
    }

    func textAttachmentImage(
        font: UIFont
    ) -> UIImage? {
        guard let image = uiImage else { return nil }

        let size = CGSize(
            width: image.size.width * font.capHeight / image.size.height,
            height: font.capHeight
        )

        return image.imageWith(newSize: size)
    }
}

/// Remote images of rich text. `Text` takes an image when it is built, so an image missing from the
/// memory cache is loaded into `MediaCache`, and the texts are built again when it arrives.
@MainActor
final class AdaptyUIRichTextRemoteImages: ObservableObject {
    static let shared = AdaptyUIRichTextRemoteImages()

    private var loading = Set<URL>()

    /// The image from the memory cache; `nil` starts loading it.
    func image(_ url: URL) -> UIImage? {
        if let image = MediaCache.cache.retrieveImageInMemoryCache(forKey: url.cacheKey) {
            return image
        }
        load(url)
        return nil
    }

    private func load(_ url: URL) {
        guard loading.insert(url).inserted else { return }
        Task {
            defer { loading.remove(url) }
            guard (try? await KingfisherManager.shared.retrieveImage(
                with: url,
                options: [.targetCache(MediaCache.cache), .downloader(MediaCache.downloader)]
            )) != nil else { return }
            objectWillChange.send()
        }
    }
}

#endif
