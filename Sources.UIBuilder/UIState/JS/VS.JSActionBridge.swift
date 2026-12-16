//
//  VS.JSActionBridge.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 14.04.2026.
//

import Foundation
import JavaScriptCore

fileprivate let logging = Log.js

@objc protocol JSActionBridge: JSExport {
    func log(_ params: JSValue)
    func openUrl(_ params: JSValue)
    func userCustomAction(_ params: JSValue)
    func purchaseProduct(_ params: JSValue)
    func webPurchaseProduct(_ params: JSValue)
    func restorePurchases(_ params: JSValue)
    func closeAll()
    func onSelectProduct(_ params: JSValue)
    func openScreen(_ params: JSValue)
    func closeScreen(_ params: JSValue)
    func changeFocus(_ params: JSValue)
    func setTimer(_ params: JSValue)
    func moveScroll(_ params: JSValue)
    func showAppRate()
    func showAlertDialog(_ params: JSValue)
    func showRequestPermission(_ params: JSValue)
    func sendEvents(_ params: JSValue)
    func sendAnalyticsEvent(_ params: JSValue)
    func getVirtualCurrencyBalance(_ params: JSValue) -> [String: UInt]?
    func getVirtualCurrencyBalances() -> [String: [String: UInt]]
}

extension VS.JSActionDispatcher: JSActionBridge {
    func log(_ params: JSValue) {
        if params.isObject, let dict = params.toDictionary() {
            log(dict)
        } else if let message = params.toString() {
            log(["message": message])
        } else {
            log(nil)
        }
    }

    func openUrl(_ params: JSValue) {
        openUrl(params.isObject ? params.toDictionary() : nil)
    }

    func userCustomAction(_ params: JSValue) {
        userCustomAction(params.isObject ? (params.toDictionary() as? [String: any Sendable]) : nil)
    }

    func purchaseProduct(_ params: JSValue) {
        guard params.isObject else {
            logging.error(#"SDK.purchaseProduct: parameter must be object"#)
            return
        }
        purchaseProduct(
            params.toDictionary(),
            callback: VS.JSAction(from: params.forProperty("callback"))
        )
    }

    func webPurchaseProduct(_ params: JSValue) {
        guard params.isObject else {
            logging.error(#"SDK.webPurchaseProduct: parameter must be object"#)
            return
        }
        webPurchaseProduct(
            params.toDictionary(),
            callback: VS.JSAction(from: params.forProperty("callback"))
        )
    }

    func restorePurchases(_ params: JSValue) {
        var callback: VS.JSAction?
        if params.isObject  {
            callback = VS.JSAction(from: params.forProperty("callback"))
        }
        restorePurchases(
            callback: callback
        )
    }

    func onSelectProduct(_ params: JSValue) {
        onSelectProduct(params.isObject ? params.toDictionary() : nil)
    }

    func openScreen(_ params: JSValue) {
        openScreen(params.isObject ? params.toDictionary() : nil)
    }

    func closeScreen(_ params: JSValue) {
        closeScreen(params.isObject ? params.toDictionary() : nil)
    }

    func changeFocus(_ params: JSValue) {
        changeFocus(params.isObject ? params.toDictionary() : nil)
    }

    func setTimer(_ params: JSValue) {
        guard params.isObject else {
            logging.error(#"SDK.setTimer: parameter must be object"#)
            return
        }
        setTimer(
            params.toDictionary(),
            callback: VS.JSAction(from: params.forProperty("callback"))
        )
    }

    func moveScroll(_ params: JSValue) {
        moveScroll(params.isObject ? params.toDictionary() : nil)
    }

    func showAlertDialog(_ params: JSValue) {
        guard params.isObject else {
            logging.error(#"SDK.showAlertDialog: parameter must be object"#)
            return
        }
        showAlertDialog(
            params.toDictionary(),
            callback: VS.JSAction(from: params.forProperty("callback"))
        )
    }

    func showRequestPermission(_ params: JSValue) {
        guard params.isObject else {
            logging.error(#"SDK.showRequestPermission: parameter must be object"#)
            return
        }
        showRequestPermission(
            params.toDictionary(),
            callback: VS.JSAction(from: params.forProperty("callback"))
        )
    }

    func sendEvents(_ params: JSValue) {
        sendEvents(params.isObject ? params.toDictionary() : nil)
    }

    func sendAnalyticsEvent(_ params: JSValue) {
        sendAnalyticsEvent(params.isObject ? (params.toDictionary() as? [String: any Sendable]) : nil)
    }

    func getVirtualCurrencyBalance(_ params: JSValue) -> [String: UInt]? {
        guard params.isObject else {
            logging.error(#"SDK.getVirtualCurrencyBalance: parameter must be object"#)
            return nil
        }

        guard let value = params.forProperty("currency"), value.isString, let currency = value.toString() else {
            logging.error(#"SDK.getVirtualCurrencyBalance: required parameter "currency" is missing"#)
            return nil
        }

        guard let available = profileCache.virtualCurrencies?[currency] else {
            Log.viewState.debug("SDK.getVirtualCurrencyBalance(\(currency)) = undefined")
            return nil
        }
        Log.viewState.debug("SDK.getVirtualCurrencyBalance(\(currency)) = \(available)")
        return ["available": available]
    }

    func getVirtualCurrencyBalances() -> [String: [String: UInt]] {
        let available = profileCache.virtualCurrencies ?? [:]
        Log.viewState.debug("SDK.getVirtualCurrencyBalances() = \(available.sortedLogDescription)")
        return available.mapValues { ["available": $0] }
    }
}
