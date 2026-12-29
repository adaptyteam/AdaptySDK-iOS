//
//  AdaptyUICustomElementContext.swift
//  AdaptyAddonKit
//

#if canImport(UIKit)

import Foundation
import SwiftUI

/// Access from the view of a custom element to the payload of that element and
/// to the flow around it.
///
/// Every channel is optional: a missing identifier yields a missing value, so
/// the app can tell an absent payload from an empty one and substitute its own
/// content. Values are read on every view build and always reflect the current
/// state of the flow.
///
/// The SDK implements it. An app or an addon only uses it, so new members can be added.
@MainActor
public protocol AdaptyUICustomElementContext {
    // MARK: - Assets

    /// Asset declared under `id` in the `assets` of the element, or the one the
    /// app substituted for it through `AdaptyUIAssetsResolver`.
    func asset(_ id: String) -> AdaptyUIAsset?

    /// View rendering the image declared under `id` in the `assets` of the
    /// element. Uses the media cache of the SDK and shows the preview of a
    /// remote image as a placeholder until the image is available.
    ///
    /// The image is resizable and imposes no aspect of its own: apply
    /// `.scaledToFit()`, `.aspectRatio(contentMode:)` or a frame on top, exactly
    /// as for any SwiftUI image.
    func imageView(_ id: String) -> AnyView?

    // MARK: - Strings

    /// Localized string declared under `id` in the `strings` of the element,
    /// with tag values substituted and formatting preserved: color, font,
    /// background, strikethrough, underline, kerning and links.
    ///
    /// For the plain text alone use `String(value.characters)`.
    ///
    /// Text with no color in the configuration takes `fallbackColor`, and text
    /// with neither a font nor a size takes `fallbackFont`. Without them, such
    /// text is black at 15 pt, which suits the light background of a paywall but
    /// not a background of the app: pass `.primary` to follow the color scheme
    /// of the app.
    ///
    /// A link that runs an action of the flow is carried as a URL and runs when
    /// SwiftUI opens it through the `openURL` of the environment. Setting your
    /// own `openURL` around a `Text` showing this string makes your handler
    /// receive those URLs instead, and the action does not run; render the
    /// string with `textView(_:)` in that case.
    ///
    /// - Note: Inline images are carried as `NSTextAttachment` runs. A host
    ///   rendering this into `UILabel` or `UITextView` draws them; SwiftUI
    ///   `Text` drops attachments on every iOS version, so render the string
    ///   with `textView(_:)` when the configuration uses inline images.
    func attributedString(_ id: String, fallbackColor: Color?, fallbackFont: Font?) -> AttributedString?

    /// View rendering the localized string declared under `id` in the `strings`
    /// of the element, keeping its formatting, fonts and locale.
    ///
    /// Links of the string that run an action of the flow keep working when the
    /// app sets its own `openURL` around this view.
    func textView(_ id: String) -> AnyView?

    // MARK: - Bindings and properties

    /// Returns the current value of the variable for the key passed to `byKey`,
    /// converted to the requested type.
    /// Supported types are Bool, Int32, UInt32, Double, String and arrays of
    /// these types.
    /// Returns nil if the value is missing, cannot be converted or an error occurs.
    /// Errors are written to the log.
    func variableValue<T>(_: T.Type, byKey id: String) -> T?

    /// `payload` of the element as it is in the configuration.
    var payloadJsonString: String? { get }

    // MARK: - Messages

    /// Sends a message from this element to the flow.
    ///
    /// The script receives it as an SDK event carrying the screen instance, the
    /// `custom_id` and `custom_type` of this element and the arguments, and
    /// decides what to do with it — set a variable, fire flow events, anything
    /// else.
    ///
    /// Arguments cross into JavaScript as JSON: a string and a boolean stay
    /// themselves, every number becomes a JS number, `nil` and `NSNull` become
    /// `null`, arrays and nested dictionaries are carried through, and a value
    /// of any other type becomes `null`.
    func sendMessage(_ arguments: [String: any Sendable])

    // MARK: - Services of the SDK

    /// Returns the bytes of the file at `url` as they are: from the media cache
    /// or, when they are not there yet, from the network, keeping them in the
    /// cache for the next time.
    ///
    /// Simultaneous requests of one `url`, including the preload of a flow,
    /// share one download. Cancelling a request does not cancel the download. A
    /// failure is not remembered: the next request tries again. A file URL is
    /// read in place and is not cached.
    ///
    /// `AdaptyUIBuilder.clearMediaCache()` removes the bytes together with the images.
    func fetchData(_ url: URL) async throws -> Data

    /// View to put behind the content, as `onFirstAppearOnScreen(in:perform:)` does.
    func firstAppearOnScreenProbe(perform action: @escaping @MainActor () -> Void) -> AnyView
}

public extension AdaptyUICustomElementContext {
    func attributedString(_ id: String, fallbackColor: Color? = nil) -> AttributedString? {
        attributedString(id, fallbackColor: fallbackColor, fallbackFont: nil)
    }

    func attributedString(_ id: String, fallbackFont: Font?) -> AttributedString? {
        attributedString(id, fallbackColor: nil, fallbackFont: fallbackFont)
    }

    var payloadJsonData: Data? { payloadJsonString?.data(using: .utf8) }

    var payloadDictionary: [String: Any]? {
        guard let data = payloadJsonData,
              let dictionary = try? JSONSerialization.jsonObject(with: data, options: []) as? [String: Any]
        else { return nil }
        return dictionary
    }
}

public extension View {
    /// Calls `action` once, when half of the view can be seen for the first time. For a view
    /// larger than the screen, or than the container that clips it, that is half of the space it has.
    ///
    /// Unlike `onAppear`, which SwiftUI calls as soon as the view is created, this one waits
    /// while the view is on a pager page that is not shown yet or only peeks out, is scrolled
    /// off the screen, or is hidden or transparent. For a custom element that plays something on its own.
    ///
    /// A view that SwiftUI creates anew, such as one with another `id`, calls `action` again.
    func onFirstAppearOnScreen(
        in context: any AdaptyUICustomElementContext,
        perform action: @escaping @MainActor () -> Void
    ) -> some View {
        background(context.firstAppearOnScreenProbe(perform: action))
    }
}

#endif
