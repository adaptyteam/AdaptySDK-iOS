//
//  SlotProjection.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

@_spi(AdaptyCustomElementsHosting) import AdaptyUIBuilder
import AdaptyLogger
import SwiftUI
import UIKit

/// Declared keys and current values of one element, read synchronously on main.
@MainActor
protocol SlotContextSource {
    var payloadString: String? { get }
    var isEnabled: Bool { get }
    var stringKeys: [String] { get }
    var bindingKeys: [String] { get }
    var assetKeys: [String] { get }
    func string(_ key: String) -> String?
    func binding(_ key: String) -> Any?
    func asset(_ key: String) -> SlotAssetV1
}

@MainActor
private struct UIBuilderContextSource: SlotContextSource {
    let context: AdaptyUICustomElementContext

    var payloadString: String? { context.payloadJsonString }
    var isEnabled: Bool { context.isEnabled }
    var stringKeys: [String] { context.stringKeys }
    var bindingKeys: [String] { context.bindingKeys }
    var assetKeys: [String] { context.assetKeys }

    func string(_ key: String) -> String? {
        context.attributedString(key).map { String($0.characters) }
    }

    func binding(_ key: String) -> Any? {
        context.variableJSONValue(byKey: key)
    }

    // The context gives no raw kind: an asset kind UIBuilder does not know reads as missing.
    func asset(_ key: String) -> SlotAssetV1 {
        guard let asset = context.asset(key) else {
            Log.plugin.debug("custom element asset \(key) is unresolved or of a kind UIBuilder does not know; projected as missing")
            return .missing
        }
        return SlotProjection.asset(asset)
    }
}

/// The plugin's portable projection of native element state; no native object is retained.
enum SlotProjection {
    // Engine values nested deeper than this become null.
    static let maxDepth = 128
    // Nodes copied per binding value; the rest become null (a guard against huge shared graphs).
    static let maxNodes = 10000

    @MainActor
    static func context(_ context: AdaptyUICustomElementContext) -> SlotContextV1 {
        self.context(UIBuilderContextSource(context: context))
    }

    @MainActor
    static func context(_ source: some SlotContextSource) -> SlotContextV1 {
        var strings = [String: String?]()
        for key in source.stringKeys {
            strings[key] = .some(source.string(key))
        }
        var bindings = [String: SlotJSON]()
        for key in source.bindingKeys {
            bindings[key] = json(source.binding(key))
        }
        var assets = [String: SlotAssetV1]()
        for key in source.assetKeys {
            assets[key] = source.asset(key)
        }
        return SlotContextV1(
            payload: source.payloadString,
            strings: strings,
            bindings: bindings,
            assets: assets,
            isEnabled: source.isEnabled
        )
    }

    /// Deep copy of an engine value; non-finite numbers and unknown types become null.
    static func json(_ value: Any?) -> SlotJSON {
        var walk = Walk()
        return json(value, depth: 0, walk: &walk)
    }

    /// Containers on the current path (kept alive, so an identity cannot be reused while walking)
    /// and the nodes left for this value.
    private struct Walk {
        var path: [AnyObject] = []
        var onPath: Set<ObjectIdentifier> = []
        var budget = SlotProjection.maxNodes
    }

    private static func json(_ value: Any?, depth: Int, walk: inout Walk) -> SlotJSON {
        guard depth <= maxDepth, walk.budget > 0, let value = unwrapped(value) else { return .null }
        walk.budget -= 1
        switch value {
        case is NSNull:
            return .null
        case let value as String:
            return .string(value)
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() { return .bool(value.boolValue) }
            let number = value.doubleValue
            return number.isFinite ? .number(number + 0) : .null
        case let items as [Any]:
            return enter(value, &walk) { walk in
                var result = [SlotJSON]()
                result.reserveCapacity(items.count)
                for item in items {
                    result.append(json(item, depth: depth + 1, walk: &walk))
                }
                return .array(result)
            }
        case let items as [AnyHashable: Any]:
            return enter(value, &walk) { walk in
                var fields = [String: SlotJSON](minimumCapacity: items.count)
                for (key, item) in items {
                    fields[key.base as? String ?? "\(key.base)"] = json(item, depth: depth + 1, walk: &walk)
                }
                return .object(fields)
            }
        default:
            return .null
        }
    }

    /// A container object already on the path is a back-reference: null. A shared, non-cyclic
    /// container is copied at each place it appears. Swift value collections cannot form cycles.
    private static func enter(_ value: Any, _ walk: inout Walk, _ body: (inout Walk) -> SlotJSON) -> SlotJSON {
        guard type(of: value) is AnyClass else { return body(&walk) }
        let object = value as AnyObject
        let id = ObjectIdentifier(object)
        guard walk.onPath.insert(id).inserted else { return .null }
        walk.path.append(object)
        defer {
            walk.path.removeLast()
            walk.onPath.remove(id)
        }
        return body(&walk)
    }

    // An Optional boxed in Any (e.g. an element of [Any?]) is unwrapped.
    private static func unwrapped(_ value: Any?) -> Any? {
        guard let value else { return nil }
        let mirror = Mirror(reflecting: value)
        guard mirror.displayStyle == .optional else { return value }
        return mirror.children.first.flatMap { unwrapped($0.value) }
    }

    static func asset(_ asset: AdaptyUIAsset?) -> SlotAssetV1 {
        switch asset {
        case nil:
            .missing
        case let .color(color)?:
            rgba(UIColor(color)).map(SlotAssetV1.color) ?? .unsupported
        case let .image(.remote(url, _))?, let .image(.file(url))?:
            .image(url: url.absoluteString)
        case .image(.uiImage)?, .video?, .gradient?, .font?, .data?:
            .unsupported
        }
    }

    /// `#RRGGBBAA`, sRGB components rounded and clamped.
    static func rgba(_ color: UIColor) -> String? {
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0, alpha: CGFloat = 0
        guard color.getRed(&red, green: &green, blue: &blue, alpha: &alpha) else { return nil }
        func byte(_ component: CGFloat) -> Int {
            Int((min(max(component, 0), 1) * 255).rounded())
        }
        return String(format: "#%02X%02X%02X%02X", byte(red), byte(green), byte(blue), byte(alpha))
    }

    /// Points as they are; a maximum only for a bounded offer (a bounded offer without one becomes 0).
    static func offer(_ offer: AdaptySlotOffer) -> SlotOfferV1 {
        SlotOfferV1(
            token: offer.token,
            kind: offer.kind,
            maxWidth: offer.kind == .bounded ? dimension(offer.maxWidthPoints) ?? 0 : nil,
            proposedHeight: dimension(offer.proposedHeightPoints),
            widthSource: offer.widthSource,
            heightPolicy: offer.heightPolicy,
            direction: offer.direction == .rightToLeft ? .rtl : .ltr
        )
    }

    private static func dimension(_ value: CGFloat?) -> Double? {
        guard let value, value.isFinite else { return nil }
        return max(0, Double(value)) + 0
    }
}

/// Published state of one hosted attachment. `contentVersion` grows only when the projected context
/// changes; offer and visibility changes keep it.
@MainActor
final class SlotOccurrence {
    let handle: String
    let customType: String
    let customId: String
    private(set) var contentVersion: Int64 = 1
    private(set) var context: SlotContextV1
    private(set) var offer: SlotOfferV1?
    private(set) var visibility: AdaptySlotVisibility

    init(handle: String, customType: String, customId: String, context: SlotContextV1, visibility: AdaptySlotVisibility) {
        self.handle = handle
        self.customType = customType
        self.customId = customId
        self.context = context
        self.visibility = visibility
    }

    /// `true` when the values changed (the version was bumped).
    @discardableResult
    func updateContext(_ context: SlotContextV1) -> Bool {
        guard context != self.context else { return false }
        self.context = context
        contentVersion += 1
        return true
    }

    @discardableResult
    func updateOffer(_ offer: SlotOfferV1?) -> Bool {
        guard offer != self.offer else { return false }
        self.offer = offer
        return true
    }

    @discardableResult
    func updateVisibility(_ visibility: AdaptySlotVisibility) -> Bool {
        guard visibility != self.visibility else { return false }
        self.visibility = visibility
        return true
    }

    var record: SlotRecordV1 {
        SlotRecordV1(
            handle: handle,
            customType: customType,
            customId: customId,
            contentVersion: contentVersion,
            context: context,
            offer: offer,
            visibility: visibility
        )
    }
}

#endif
