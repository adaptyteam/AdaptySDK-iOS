//
//  VS.JSState+setInfo.swift
//  AdaptyUIBulder
//
//  Created by Aleksei Valiano on 04.05.2026.
//

import Foundation
import JavaScriptCore

extension VS.JSState {
    @inlinable
    static func setEnvironmentInfo(_ config: AdaptyUIConfiguration, _ startPayload: [String: any Sendable]?, in context: JSContext) {

        let environment = config.environment.values.merging([
            "platform": AdaptyUISchema.platform,
            "schemaVersion": AdaptyUISchema.formatVersion,
            "localizationId": config.localizationId,
            "localizationDirection": config.isRightToLeft ? "rtl" : "ltr",
            "deviceVendor": "Apple"
        ]) { old, _ in old }

        let env = JSValue.safeConvert(from: environment, context: context)

        if let startPayload {
            env.setValue(JSValue.safeConvert(from: startPayload, context: context), forProperty: "startPayload")
        }

        let global: JSValue = context.globalObject

        let objectClass = context.objectForKeyedSubscript("Object")
        objectClass?.invokeMethod("freeze", withArguments: [env])

        if let objectClass, let descriptor = JSValue(newObjectIn: context) {
            descriptor.setValue(env, forProperty: "value")
            descriptor.setValue(false, forProperty: "writable")
            descriptor.setValue(false, forProperty: "configurable")
            descriptor.setValue(false, forProperty: "enumerable")
            objectClass.invokeMethod("defineProperty", withArguments: [global, "SDKEnv", descriptor])
        }
    }

    @inlinable
    static func setProductInfo(_ products: [VC.FlowInfo.ProductInfo], final: Bool, in context: JSContext) {
        guard products.isNotEmpty else { return }
        let global: JSValue = context.globalObject

        let byId = Dictionary(products.map { ($0.id, $0.values) }, uniquingKeysWith: { first, _ in first })
        let products = JSValue.safeConvert(from: byId, context: context)

        let objectClass = context.objectForKeyedSubscript("Object")
        objectClass?.invokeMethod("freeze", withArguments: [products])

        if let objectClass, let descriptor = JSValue(newObjectIn: context) {
            descriptor.setValue(products, forProperty: "value")
            descriptor.setValue(false, forProperty: "writable")
            descriptor.setValue(!final, forProperty: "configurable")
            descriptor.setValue(false, forProperty: "enumerable")
            objectClass.invokeMethod("defineProperty", withArguments: [global, "SDKProducts", descriptor])
        }
    }
}
