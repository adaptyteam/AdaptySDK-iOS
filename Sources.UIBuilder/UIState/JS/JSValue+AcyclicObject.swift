//
//  JSValue+AcyclicObject.swift
//  AdaptyUIBuilder
//

import Foundation
import JavaScriptCore

extension JSValue {
    /// `toObject()` that ARC can release. For `x.self = x` JavaScriptCore builds collections that own
    /// each other and would outlive every read; such a value is copied and its original taken apart.
    func toAcyclicObject() -> Any? {
        // The collections are made by this call, nobody else holds them.
        CyclicObjectCopy.replacing(toObject())
    }
}

/// Copy of a cyclic value: a back-reference to a collection on the current path becomes null, a
/// shared collection is copied at each place. The limits are those of the plugin's `SlotProjection`.
struct CyclicObjectCopy {
    static let maxDepth = 128
    static let maxNodes = 10000

    private var onPath: Set<ObjectIdentifier> = []
    private var budget = maxNodes

    /// `object` itself without a cycle, otherwise its copy; the collections of a cyclic `object` are emptied.
    static func replacing(_ object: Any?) -> Any? {
        guard let root = collection(object), let collections = collectionsIfCyclic(from: root) else { return object }
        defer { collections.forEach(removeItems) }
        var copy = CyclicObjectCopy()
        return copy.make(root, depth: 0)
    }

    private mutating func make(_ value: Any, depth: Int) -> Any {
        guard depth <= Self.maxDepth, budget > 0 else { return NSNull() }
        budget -= 1
        guard let source = Self.collection(value) else { return value }
        let id = ObjectIdentifier(source)
        guard onPath.insert(id).inserted else { return NSNull() }
        defer { onPath.remove(id) }

        if let items = source as? NSArray {
            let result = NSMutableArray(capacity: items.count)
            for item in items { result.add(make(item, depth: depth + 1)) }
            return result
        }
        let result = NSMutableDictionary()
        for (key, item) in source as? NSDictionary ?? [:] { result[key] = make(item, depth: depth + 1) }
        return result
    }

    private static func collection(_ value: Any?) -> NSObject? {
        value as? NSMutableDictionary ?? value as? NSMutableArray
    }

    /// All collections reachable from `root`, or `nil` without a cycle. Not recursive: a linked
    /// list of a script can be long.
    private static func collectionsIfCyclic(from root: NSObject) -> [NSObject]? {
        var found = [root]
        // `true` while the collection is on the current path.
        var onPath = [ObjectIdentifier(root): true]
        var stack = [(node: root, rest: nested(in: root))]
        var isCyclic = false
        while let node = stack.last?.node {
            guard let next = stack[stack.count - 1].rest.popLast() else {
                onPath[ObjectIdentifier(node)] = false
                stack.removeLast()
                continue
            }
            let id = ObjectIdentifier(next)
            if let isOnPath = onPath[id] {
                isCyclic = isCyclic || isOnPath
            } else {
                onPath[id] = true
                found.append(next)
                stack.append((next, nested(in: next)))
            }
        }
        return isCyclic ? found : nil
    }

    private static func removeItems(of collection: NSObject) {
        (collection as? NSMutableDictionary)?.removeAllObjects()
        (collection as? NSMutableArray)?.removeAllObjects()
    }

    private static func nested(in collection: NSObject) -> [NSObject] {
        let items = (collection as? NSDictionary)?.allValues ?? (collection as? NSArray).map(Array.init) ?? []
        return items.compactMap(Self.collection)
    }
}
