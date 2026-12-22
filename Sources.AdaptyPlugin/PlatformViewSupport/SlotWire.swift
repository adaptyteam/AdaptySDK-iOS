//
//  SlotWire.swift
//  AdaptyPlugin
//

#if canImport(UIKit)

import Foundation

// Experimental custom elements wire v1 (cross_platform.yaml: SlotSetV1 and the adapty_ui_*custom_element*
// requests). Explicit snake_case keys; required-nullable fields are always written (JSON null), additive
// fields are ignored on decode, and encode checks the same invariants as decode.

// MARK: - Errors

/// Malformed wire data, or a value that breaks a wire invariant.
struct SlotWireError: Error, Equatable, CustomStringConvertible {
    enum Reason: String, Sendable {
        /// Not JSON, trailing data, NaN.
        case malformed
        case missingField
        /// A JSON type other than the one the field requires.
        case wrongType
        case notInteger
        case counterOutOfRange
        case invalidHandle
        case duplicateHandle
        /// `epoch: null` with a version other than 0 or with slots.
        case preHostState
        case invalidDimension
        case nonFiniteNumber
        /// Unknown enum string, asset type, method or event id.
        case unknownValue
    }

    let reason: Reason
    let detail: String

    init(_ reason: Reason, _ detail: String) {
        self.reason = reason
        self.detail = detail
    }

    var description: String { "\(reason.rawValue): \(detail)" }
}

// MARK: - DTOs

/// Any JSON value with finite numbers. Integers above 2^53−1 lose precision (JS numbers).
indirect enum SlotJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([SlotJSON])
    case object([String: SlotJSON])
}

/// `missing`: declared but not resolved (JSON null); `unsupported`: a kind wire v1 cannot carry.
enum SlotAssetV1: Equatable, Sendable {
    /// `#RRGGBBAA`.
    case color(String)
    case image(url: String)
    case unsupported
    case missing
}

/// Projected element context; declared keys only.
struct SlotContextV1: Equatable, Sendable {
    let payload: String?
    let strings: [String: String?]
    let bindings: [String: SlotJSON]
    let assets: [String: SlotAssetV1]
    let isEnabled: Bool

    init(
        payload: String?,
        strings: [String: String?],
        bindings: [String: SlotJSON],
        assets: [String: SlotAssetV1],
        isEnabled: Bool
    ) {
        self.payload = payload
        self.strings = strings
        self.bindings = bindings
        self.assets = assets
        self.isEnabled = isEnabled
    }
}

enum SlotDirectionV1: String, Sendable {
    case ltr, rtl
}

/// `maxWidth` in points; `nil` when the width is unlimited or not offered yet.
struct SlotOfferV1: Equatable, Sendable {
    let token: Int64
    let maxWidth: Double?
    let direction: SlotDirectionV1

    init(token: Int64, maxWidth: Double?, direction: SlotDirectionV1) {
        self.token = token
        self.maxWidth = maxWidth
        self.direction = direction
    }
}

struct SlotRecordV1: Equatable, Sendable {
    let handle: String
    let customType: String
    let customId: String
    let contentVersion: Int64
    let context: SlotContextV1
    let offer: SlotOfferV1?

    init(
        handle: String,
        customType: String,
        customId: String,
        contentVersion: Int64,
        context: SlotContextV1,
        offer: SlotOfferV1?
    ) {
        self.handle = handle
        self.customType = customType
        self.customId = customId
        self.contentVersion = contentVersion
        self.context = context
        self.offer = offer
    }
}

/// All active slots of one embedded view, ordered by (`epoch`, `version`); `epoch == nil` only before the first host.
struct SlotSetV1: Equatable, Sendable {
    let viewId: String
    let epoch: Int64?
    let version: Int64
    let slots: [SlotRecordV1]

    init(viewId: String, epoch: Int64?, version: Int64, slots: [SlotRecordV1]) {
        self.viewId = viewId
        self.epoch = epoch
        self.version = version
        self.slots = slots
    }

    /// Orders after `other` by (epoch, version); a nil epoch orders below every epoch.
    func supersedes(_ other: SlotSetV1) -> Bool {
        switch (epoch, other.epoch) {
        case (nil, _): false
        case (.some, nil): true
        case let (mine?, theirs?): mine == theirs ? version > other.version : mine > theirs
        }
    }
}

/// One attachment of one host incarnation.
@_spi(AdaptyCustomElementsHosting)
public struct SlotKey: Hashable, Sendable {
    public let epoch: Int64
    public let handle: String

    public init(epoch: Int64, handle: String) {
        self.epoch = epoch
        self.handle = handle
    }
}

struct SlotSetChangedEventV1: Equatable, Sendable {
    let subscriptionId: String
    let snapshot: SlotSetV1

    init(subscriptionId: String, snapshot: SlotSetV1) {
        self.subscriptionId = subscriptionId
        self.snapshot = snapshot
    }
}

struct SlotSubscribeRequestV1: Equatable, Sendable {
    let viewId: String
    let subscriptionId: String

    init(viewId: String, subscriptionId: String) {
        self.viewId = viewId
        self.subscriptionId = subscriptionId
    }
}

struct SlotSubscribeReplyV1: Equatable, Sendable {
    let subscriptionId: String
    let snapshot: SlotSetV1

    init(subscriptionId: String, snapshot: SlotSetV1) {
        self.subscriptionId = subscriptionId
        self.snapshot = snapshot
    }
}

/// The reply is plain `true`.
struct SlotUnsubscribeRequestV1: Equatable, Sendable {
    let subscriptionId: String

    init(subscriptionId: String) {
        self.subscriptionId = subscriptionId
    }
}

struct SlotSendRequestV1: Equatable, Sendable {
    let viewId: String
    let key: SlotKey
    let payload: [String: SlotJSON]

    init(viewId: String, key: SlotKey, payload: [String: SlotJSON]) {
        self.viewId = viewId
        self.key = key
        self.payload = payload
    }
}

struct SlotSurrenderRequestV1: Equatable, Sendable {
    let viewId: String
    let key: SlotKey

    init(viewId: String, key: SlotKey) {
        self.viewId = viewId
        self.key = key
    }
}

// MARK: - Codec entry points

enum SlotWire {
    static let protocolVersion = 1
    static let maxCounter: Int64 = 9_007_199_254_740_991

    static let methodSubscribe = "adapty_ui_subscribe_custom_elements"
    static let methodUnsubscribe = "adapty_ui_unsubscribe_custom_elements"
    static let methodSend = "adapty_ui_send_custom_element_message"
    static let methodSurrender = "adapty_ui_surrender_custom_element"
    static let eventChanged = "flow_view_custom_elements_changed"

    /// `^[A-Za-z0-9_-]{1,64}$`
    static func isValidHandle(_ handle: String) -> Bool {
        let bytes = handle.utf8
        guard (1 ... 64).contains(bytes.count) else { return false }
        return bytes.allSatisfy { byte in
            switch byte {
            case UInt8(ascii: "A") ... UInt8(ascii: "Z"), UInt8(ascii: "a") ... UInt8(ascii: "z"),
                 UInt8(ascii: "0") ... UInt8(ascii: "9"), UInt8(ascii: "_"), UInt8(ascii: "-"):
                true
            default:
                false
            }
        }
    }

    /// Strict decode of a whole document (no NaN, no trailing data); every failure is a `SlotWireError`.
    static func decode<T: Decodable>(_ type: T.Type, from data: Data) throws(SlotWireError) -> T {
        do {
            return try JSONDecoder().decode(type, from: data)
        } catch let error as SlotWireError {
            throw error
        } catch let error as DecodingError {
            throw SlotWireError(error)
        } catch {
            throw SlotWireError(.malformed, "\(error)")
        }
    }

    /// Sorted keys; JSON null members are kept.
    static func encode(_ value: some Encodable) throws(SlotWireError) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            return try encoder.encode(value)
        } catch let error as SlotWireError {
            throw error
        } catch {
            throw SlotWireError(.malformed, "\(error)")
        }
    }
}

extension SlotWireError {
    init(_ error: DecodingError) {
        func path(_ context: DecodingError.Context) -> String {
            context.codingPath.map(\.stringValue).joined(separator: ".")
        }
        switch error {
        case let .keyNotFound(key, context):
            self.init(.missingField, ([path(context)] + [key.stringValue]).filter { !$0.isEmpty }.joined(separator: "."))
        case let .typeMismatch(_, context), let .valueNotFound(_, context):
            self.init(.wrongType, "\(path(context)): \(context.debugDescription)")
        case let .dataCorrupted(context):
            self.init(.malformed, "\(path(context)): \(context.debugDescription)")
        @unknown default:
            self.init(.malformed, "\(error)")
        }
    }
}

// MARK: - Validation

extension SlotSetV1 {
    func validate() throws(SlotWireError) {
        if let epoch { try SlotWire.checkCounter(epoch, "epoch") }
        try SlotWire.checkCounter(version, "version")
        if epoch == nil, version != 0 || !slots.isEmpty {
            throw SlotWireError(.preHostState, "epoch null requires version 0 and no slots")
        }
        var handles = Set<String>()
        for slot in slots {
            try slot.validate()
            guard handles.insert(slot.handle).inserted else {
                throw SlotWireError(.duplicateHandle, slot.handle)
            }
        }
    }
}

extension SlotRecordV1 {
    func validate() throws(SlotWireError) {
        try SlotWire.checkHandle(handle)
        try SlotWire.checkCounter(contentVersion, "content_version")
        try offer?.validate()
    }
}

extension SlotOfferV1 {
    func validate() throws(SlotWireError) {
        try SlotWire.checkCounter(token, "token")
        if let maxWidth { try SlotWire.checkDimension(maxWidth, "max_width") }
    }
}

extension SlotKey {
    func validate() throws(SlotWireError) {
        try SlotWire.checkCounter(epoch, "epoch")
        try SlotWire.checkHandle(handle)
    }
}

extension SlotWire {
    static func checkCounter(_ value: Int64, _ name: String) throws(SlotWireError) {
        guard (0 ... maxCounter).contains(value) else {
            throw SlotWireError(.counterOutOfRange, "\(name) out of range: \(value)")
        }
    }

    static func checkHandle(_ handle: String) throws(SlotWireError) {
        guard isValidHandle(handle) else { throw SlotWireError(.invalidHandle, handle) }
    }

    static func checkDimension(_ value: Double, _ name: String) throws(SlotWireError) {
        guard value.isFinite, value >= 0 else {
            throw SlotWireError(.invalidDimension, "\(name) must be a finite non-negative number")
        }
    }
}

// MARK: - Coding helpers

struct SlotDynamicKey: CodingKey {
    let stringValue: String
    var intValue: Int? { nil }

    init(_ stringValue: String) { self.stringValue = stringValue }
    init?(stringValue: String) { self.stringValue = stringValue }
    init?(intValue _: Int) { return nil }
}

extension KeyedDecodingContainer {
    func required(_ key: Key) throws(SlotWireError) {
        guard contains(key) else { throw SlotWireError(.missingField, key.stringValue) }
    }

    /// Required key whose value may be JSON null.
    func isNull(_ key: Key) throws -> Bool {
        try required(key)
        return try decodeNil(forKey: key)
    }

    func requiredNullable<T: Decodable>(_ type: T.Type, forKey key: Key) throws -> T? {
        try isNull(key) ? nil : decode(type, forKey: key)
    }

    /// Non-negative integer ≤ 2^53−1: rejects 1.5, "3", true and negatives.
    func counter(_ key: Key) throws -> Int64 {
        try required(key)
        if let value = try? decode(Int64.self, forKey: key) {
            try SlotWire.checkCounter(value, key.stringValue)
            return value
        }
        if let value = try? decode(Double.self, forKey: key), value.isFinite, value.rounded() == value {
            throw SlotWireError(.counterOutOfRange, "\(key.stringValue) out of range: \(value)")
        }
        throw SlotWireError(.notInteger, "\(key.stringValue) must be an integer")
    }

    func nullableCounter(_ key: Key) throws -> Int64? {
        try isNull(key) ? nil : counter(key)
    }

    func dimension(_ key: Key) throws -> Double {
        let value = try decode(Double.self, forKey: key)
        try SlotWire.checkDimension(value, key.stringValue)
        return value + 0
    }

    func wireEnum<T>(_ key: Key, _ name: String, _ parse: (String) -> T?) throws -> T {
        try required(key)
        let raw = try decode(String.self, forKey: key)
        guard let value = parse(raw) else { throw SlotWireError(.unknownValue, "\(name) \(raw)") }
        return value
    }

    /// The method may travel next to the arguments; when present it must match.
    func checkMethod(_ key: Key, _ method: String) throws {
        guard contains(key), try !decodeNil(forKey: key) else { return }
        let value = try decode(String.self, forKey: key)
        guard value == method else { throw SlotWireError(.unknownValue, "unexpected method \(value)") }
    }

    func map<T>(_ key: Key, _ value: (KeyedDecodingContainer<SlotDynamicKey>, SlotDynamicKey) throws -> T) throws -> [String: T] {
        try required(key)
        let nested = try nestedContainer(keyedBy: SlotDynamicKey.self, forKey: key)
        var result = [String: T](minimumCapacity: nested.allKeys.count)
        for item in nested.allKeys {
            result[item.stringValue] = try value(nested, item)
        }
        return result
    }
}

extension KeyedEncodingContainer {
    mutating func encode(_ value: (some Encodable)?, orNullForKey key: Key) throws {
        if let value { try encode(value, forKey: key) } else { try encodeNil(forKey: key) }
    }

    mutating func encodeMap<T>(_ map: [String: T], forKey key: Key, _ body: (inout KeyedEncodingContainer<SlotDynamicKey>, SlotDynamicKey, T) throws -> Void) throws {
        var nested = nestedContainer(keyedBy: SlotDynamicKey.self, forKey: key)
        for (name, value) in map {
            try body(&nested, SlotDynamicKey(name), value)
        }
    }
}

// MARK: - Codable

extension SlotJSON: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            guard value.isFinite else { throw SlotWireError(.nonFiniteNumber, "non-finite number") }
            self = .number(value + 0)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([SlotJSON].self) {
            self = .array(value)
        } else {
            let object = try decoder.container(keyedBy: SlotDynamicKey.self)
            var fields = [String: SlotJSON](minimumCapacity: object.allKeys.count)
            for key in object.allKeys {
                fields[key.stringValue] = try object.decode(SlotJSON.self, forKey: key)
            }
            self = .object(fields)
        }
    }

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .null:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        case let .bool(value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case let .number(value):
            guard value.isFinite else { throw SlotWireError(.nonFiniteNumber, "non-finite number") }
            var container = encoder.singleValueContainer()
            // Integral values within ±(2^53−1) without a fraction; -0 becomes 0.
            if value.rounded() == value, abs(value) <= Double(SlotWire.maxCounter) {
                try container.encode(Int64(value))
            } else {
                try container.encode(value)
            }
        case let .string(value):
            var container = encoder.singleValueContainer()
            try container.encode(value)
        case let .array(values):
            var container = encoder.unkeyedContainer()
            for value in values {
                try container.encode(value)
            }
        case let .object(fields):
            var container = encoder.container(keyedBy: SlotDynamicKey.self)
            for (key, value) in fields {
                try container.encode(value, forKey: SlotDynamicKey(key))
            }
        }
    }
}

extension SlotAssetV1: Codable {
    private enum CodingKeys: String, CodingKey {
        case type, value, url
    }

    init(from decoder: any Decoder) throws {
        if try decoder.singleValueContainer().decodeNil() {
            self = .missing
            return
        }
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try container.required(.type)
        switch try container.decode(String.self, forKey: .type) {
        case "color":
            try container.required(.value)
            self = try .color(container.decode(String.self, forKey: .value))
        case "image":
            try container.required(.url)
            self = try .image(url: container.decode(String.self, forKey: .url))
        case "unsupported":
            self = .unsupported
        case let type:
            throw SlotWireError(.unknownValue, "asset type \(type)")
        }
    }

    func encode(to encoder: any Encoder) throws {
        switch self {
        case .missing:
            var container = encoder.singleValueContainer()
            try container.encodeNil()
        case let .color(value):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("color", forKey: .type)
            try container.encode(value, forKey: .value)
        case let .image(url):
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("image", forKey: .type)
            try container.encode(url, forKey: .url)
        case .unsupported:
            var container = encoder.container(keyedBy: CodingKeys.self)
            try container.encode("unsupported", forKey: .type)
        }
    }
}

extension SlotContextV1: Codable {
    private enum CodingKeys: String, CodingKey {
        case payload, strings, bindings, assets
        case isEnabled = "is_enabled"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        payload = try container.requiredNullable(String.self, forKey: .payload)
        strings = try container.map(.strings) { nested, key in
            try nested.decodeNil(forKey: key) ? String?.none : nested.decode(String.self, forKey: key)
        }
        bindings = try container.map(.bindings) { nested, key in
            try nested.decode(SlotJSON.self, forKey: key)
        }
        assets = try container.map(.assets) { nested, key in
            try nested.decodeNil(forKey: key) ? .missing : nested.decode(SlotAssetV1.self, forKey: key)
        }
        try container.required(.isEnabled)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(payload, orNullForKey: .payload)
        try container.encodeMap(strings, forKey: .strings) { nested, key, value in
            try nested.encode(value, orNullForKey: key)
        }
        try container.encodeMap(bindings, forKey: .bindings) { nested, key, value in
            try nested.encode(value, forKey: key)
        }
        try container.encodeMap(assets, forKey: .assets) { nested, key, value in
            if value == .missing { try nested.encodeNil(forKey: key) } else { try nested.encode(value, forKey: key) }
        }
        try container.encode(isEnabled, forKey: .isEnabled)
    }
}

extension SlotOfferV1: Codable {
    private enum CodingKeys: String, CodingKey {
        case token
        case maxWidth = "max_width"
        case direction
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        token = try container.counter(.token)
        maxWidth = try container.isNull(.maxWidth) ? nil : container.dimension(.maxWidth)
        direction = try container.wireEnum(.direction, "direction", SlotDirectionV1.init(rawValue:))
        try validate()
    }

    func encode(to encoder: any Encoder) throws {
        try validate()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(token, forKey: .token)
        try container.encode(maxWidth.map { $0 + 0 }, orNullForKey: .maxWidth)
        try container.encode(direction.rawValue, forKey: .direction)
    }
}

extension SlotRecordV1: Codable {
    private enum CodingKeys: String, CodingKey {
        case handle
        case customType = "custom_type"
        case customId = "custom_id"
        case contentVersion = "content_version"
        case context, offer
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try container.required(.handle)
        handle = try container.decode(String.self, forKey: .handle)
        try container.required(.customType)
        customType = try container.decode(String.self, forKey: .customType)
        try container.required(.customId)
        customId = try container.decode(String.self, forKey: .customId)
        contentVersion = try container.counter(.contentVersion)
        try container.required(.context)
        context = try container.decode(SlotContextV1.self, forKey: .context)
        offer = try container.requiredNullable(SlotOfferV1.self, forKey: .offer)
        try validate()
    }

    func encode(to encoder: any Encoder) throws {
        try validate()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(handle, forKey: .handle)
        try container.encode(customType, forKey: .customType)
        try container.encode(customId, forKey: .customId)
        try container.encode(contentVersion, forKey: .contentVersion)
        try container.encode(context, forKey: .context)
        try container.encode(offer, orNullForKey: .offer)
    }
}

extension SlotSetV1: Codable {
    private enum CodingKeys: String, CodingKey {
        case viewId = "view_id"
        case epoch, version, slots
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try container.required(.viewId)
        viewId = try container.decode(String.self, forKey: .viewId)
        epoch = try container.nullableCounter(.epoch)
        version = try container.counter(.version)
        try container.required(.slots)
        slots = try container.decode([SlotRecordV1].self, forKey: .slots)
        try validate()
    }

    func encode(to encoder: any Encoder) throws {
        try validate()
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(viewId, forKey: .viewId)
        try container.encode(epoch, orNullForKey: .epoch)
        try container.encode(version, forKey: .version)
        try container.encode(slots, forKey: .slots)
    }
}

private enum SlotMessageKeys: String, CodingKey {
    case id, method
    case viewId = "view_id"
    case subscriptionId = "subscription_id"
    case snapshot, epoch, handle, payload
}

fileprivate extension KeyedDecodingContainer where Key == SlotMessageKeys {
    func string(_ key: Key) throws -> String {
        try required(key)
        return try decode(String.self, forKey: key)
    }

    func slotKey() throws -> SlotKey {
        let key = try SlotKey(epoch: counter(.epoch), handle: string(.handle))
        try key.validate()
        return key
    }
}

extension SlotSetChangedEventV1: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: SlotMessageKeys.self)
        let id = try container.string(.id)
        guard id == SlotWire.eventChanged else { throw SlotWireError(.unknownValue, "unexpected event id \(id)") }
        subscriptionId = try container.string(.subscriptionId)
        try container.required(.snapshot)
        snapshot = try container.decode(SlotSetV1.self, forKey: .snapshot)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: SlotMessageKeys.self)
        try container.encode(SlotWire.eventChanged, forKey: .id)
        try container.encode(subscriptionId, forKey: .subscriptionId)
        try container.encode(snapshot, forKey: .snapshot)
    }
}

extension SlotSubscribeRequestV1: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: SlotMessageKeys.self)
        try container.checkMethod(.method, SlotWire.methodSubscribe)
        viewId = try container.string(.viewId)
        subscriptionId = try container.string(.subscriptionId)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: SlotMessageKeys.self)
        try container.encode(SlotWire.methodSubscribe, forKey: .method)
        try container.encode(viewId, forKey: .viewId)
        try container.encode(subscriptionId, forKey: .subscriptionId)
    }
}

extension SlotSubscribeReplyV1: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: SlotMessageKeys.self)
        subscriptionId = try container.string(.subscriptionId)
        try container.required(.snapshot)
        snapshot = try container.decode(SlotSetV1.self, forKey: .snapshot)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: SlotMessageKeys.self)
        try container.encode(subscriptionId, forKey: .subscriptionId)
        try container.encode(snapshot, forKey: .snapshot)
    }
}

extension SlotUnsubscribeRequestV1: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: SlotMessageKeys.self)
        try container.checkMethod(.method, SlotWire.methodUnsubscribe)
        subscriptionId = try container.string(.subscriptionId)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: SlotMessageKeys.self)
        try container.encode(SlotWire.methodUnsubscribe, forKey: .method)
        try container.encode(subscriptionId, forKey: .subscriptionId)
    }
}

extension SlotSendRequestV1: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: SlotMessageKeys.self)
        try container.checkMethod(.method, SlotWire.methodSend)
        viewId = try container.string(.viewId)
        key = try container.slotKey()
        payload = try container.map(.payload) { nested, key in
            try nested.decode(SlotJSON.self, forKey: key)
        }
    }

    func encode(to encoder: any Encoder) throws {
        try key.validate()
        var container = encoder.container(keyedBy: SlotMessageKeys.self)
        try container.encode(SlotWire.methodSend, forKey: .method)
        try container.encode(viewId, forKey: .viewId)
        try container.encode(key.epoch, forKey: .epoch)
        try container.encode(key.handle, forKey: .handle)
        try container.encode(SlotJSON.object(payload), forKey: .payload)
    }
}

extension SlotSurrenderRequestV1: Codable {
    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: SlotMessageKeys.self)
        try container.checkMethod(.method, SlotWire.methodSurrender)
        viewId = try container.string(.viewId)
        key = try container.slotKey()
    }

    func encode(to encoder: any Encoder) throws {
        try key.validate()
        var container = encoder.container(keyedBy: SlotMessageKeys.self)
        try container.encode(SlotWire.methodSurrender, forKey: .method)
        try container.encode(viewId, forKey: .viewId)
        try container.encode(key.epoch, forKey: .epoch)
        try container.encode(key.handle, forKey: .handle)
    }
}

#endif
