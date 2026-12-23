//
//  VS.JSState.swift
//  AdaptyUIBulder
//
//  Created by Aleksei Valiano on 15.12.2025.
//

import Foundation
import JavaScriptCore

fileprivate let log = Log.viewState

extension VS {
    final class JSState: ObservableObject {
        private let context: JSContext
        private let actionDispatcher: JSActionDispatcher
        private var sdkEventHandler: JSValue?
        init(
            name: String,
            configuration: AdaptyUIConfiguration,
            profileCache: ProfileCache,
            actionHandler: AdaptyUIActionHandler?,
            isInspectable: Bool
        ) {
            context = JSContext()!

            context.name = name
            if isInspectable, #available(iOS 16.4, macOS 13.3, *) {
                context.isInspectable = true
            }

            actionDispatcher = JSActionDispatcher(
                actionHandler,
                configuration,
                profileCache
            )

            context.exceptionHandler = actionDispatcher.jsExceptionHandler

            context.globalObject.setValue(actionDispatcher, forProperty: "SDK")
        }
    }
}

extension VS.JSState {
    func setEnvironmentConstants(_ config: AdaptyUIConfiguration, _ startPayload: [String: any Sendable]?) {
        Self.setEnvironmentConstants(config, startPayload, in: context)
        Self.setProductConstants(config.environment.flow.products, final: false, in: context)
    }

    func setProductConstants(_ products: [VC.FlowConstants.ProductConstants], final: Bool = true) {
        Self.setProductConstants(products, final: final, in: context)
    }

    func sendSDKEvent(_ event: VS.SDKEvent) {
        let handler: JSValue
        if let cachedHandler = sdkEventHandler {
            handler = cachedHandler
        } else {
            let name = "handleSDKEvent"
            let parent: JSValue = context.globalObject

            guard let value = parent.objectForKeyedSubscript(name), !value.isUndefined else {
                log.warn("fail send event (\(event.debugString)), not found JS method: \(name)")
                return
            }

            guard
                let functionType = context.objectForKeyedSubscript("Function"),
                value.isInstance(of: functionType)
            else {
                log.warn("fail send event (\(event.debugString)), JS property is not method: \(name)")
                return
            }

            sdkEventHandler = value
            handler = value
        }

        let jsEvent = event.toJSValue(in: context)

        context.exception = nil
        _ = handler.call(withArguments: [jsEvent as Any])

        if let exception = context.exception {
            log.warn("fail send event (\(event.debugString)), JS exception: \(exception)")
            context.exception = nil
            return
        }

        log.debug("did send sdk event \(event.debugString)")

        objectWillChange.send()
    }

    func evaluateScripts(
        _ scripts: [String]
    ) {
        sdkEventHandler = nil
        let script = scripts.filter { !$0.isEmpty }.joined(separator: "\n")
        context.evaluateScript(script)
        // Script callbacks may have cached a handler before evaluation finished.
        sdkEventHandler = nil
        objectWillChange.send()
    }

    private func findObject(
        path: [String],
        createIfNeeded: Bool = false
    ) throws(VS.Error) -> JSValue {
        var current: JSValue = context.globalObject
        guard !path.isEmpty else { return current }

        var index = 0

        while index < path.count {
            let component = path[index]
            guard let value = current.objectForKeyedSubscript(component) else {
                throw .jsObjectNotFound(path.joined(separator: "."))
            }
            guard !value.isUndefined else {
                print("not found \(component) index \(index)")
                break
            }
            guard value.isObject else {
                throw .jsObjectNotFound(path.joined(separator: "."))
            }
            current = value
            index += 1
        }

        guard index < path.count else { return current }
        guard createIfNeeded else {
            throw .jsObjectNotFound(path.joined(separator: "."))
        }

        while index < path.count {
            let component = path[index]
            print("create \(component) index \(index)")

            guard let empty = JSValue(newObjectIn: context) else {
                throw .jsObjectNotFound(path.joined(separator: "."))
            }
            current.setValue(empty, forProperty: component)
            current = empty
            index += 1
        }

        return current
    }

    func getValue(
        variable: VC.Variable,
        screenInstance: VS.ScreenInstance
    ) throws(VS.Error) -> JSValue {
        let path = variable.pathWithScreenContext(screenInstance.contextPath)
        let name = path.last
        let parent = try findObject(path: path.dropLast())

        let result: JSValue

        if let name {
            guard let value = parent.objectForKeyedSubscript(name) else {
                throw .jsObjectNotFound(path.joined(separator: "."))
            }
            result = value
        } else {
            result = parent
        }

        log.debug("get variable \(path.joined(separator: ".")) = \(result)")

        guard let converter = variable.converter else {
            return result
        }

        do {
            let converted = try converter.readValue(result, in: context)
            log.debug("convert to value: \(converted)")

            return converted
        } catch {
            log.error("convert \(path.joined(separator: ".")) = \(result) error: \(error) with \(converter)")
            throw error
        }
    }

    private func invokeMethod<T: JSValueRepresentable>(
        _: T.Type,
        path: [String],
        args functionArguments: [any JSValueConvertable] = []
    ) throws(VS.Error) -> T? {
        guard let name = path.last else { throw .jsPathToObjectIsEmpty }

        let parent = try findObject(path: path.dropLast())

        guard parent.hasProperty(name) else {
            throw .jsMethodNotFound(path.joined(separator: "."))
        }

        let value: JSValue? = parent.invokeMethod(
            name,
            withArguments: functionArguments.map { $0.toJSValue(in: context) }
        )

        if let value = T.fromJSValue(value) {
            log.debug(
                "method called \(path.joined(separator: ".")) -> \(String(describing: value))"
            )
            return value
        } else {
            log.debug("method called \(path.joined(separator: "."))")
            return nil
        }
    }

    private func invokeMethod<T: JSValueRepresentable>(
        _: T.Type,
        function: JSValue,
        args functionArguments: [any JSValueConvertable] = []
    ) throws(VS.Error) -> T? {
        let value: JSValue? = function.call(
            withArguments: functionArguments.map { $0.toJSValue(in: context) }
        )

        let name = function.forProperty("name")?.toString() ?? ""
        if let value = T.fromJSValue(value) {
            log.debug(
                "callback \(name) -> \(String(describing: value))"
            )
            return value
        } else {
            log.debug("callback \(name)")
            return nil
        }
    }

    func setValue(
        variable: VC.Variable,
        value: some JSValueConvertable,
        screenInstance: VS.ScreenInstance
    ) throws(VS.Error) {
        guard let convertor = variable.converter else {
            try setValueWithoutConverter(variable: variable, value: value, screenInstance: screenInstance)
            return
        }

        let converted = try convertor.writeValue(value, in: context)
        log.debug("convert \(value) to: \(converted)")
        try setValueWithoutConverter(variable: variable, value: converted, screenInstance: screenInstance)
    }

    private func setValueWithoutConverter(
        variable: VC.Variable,
        value: some JSValueConvertable,
        screenInstance: VS.ScreenInstance
    ) throws(VS.Error) {
        let path = variable.pathWithScreenContext(screenInstance.contextPath)
        guard let name = path.last, path.count > 0 else { throw .jsPathToObjectIsEmpty }

        var setter = path
        setter[setter.count - 1] = variable.setter ?? ("set" + name.capitalizedFirst)

        do {
            let object = VS.SetterParameters(screenInstance: screenInstance, name: name, value: value)
            _ = try invokeMethod(Bool.self, path: setter, args: [object])
            objectWillChange.send()
            return
        } catch {
            switch error {
            case .jsMethodNotFound, .jsObjectNotFound:
                guard variable.setter == nil else {
                    log.warn("not found setter \(setter.joined(separator: "."))")
                    throw error
                }
            default:
                throw error
            }
        }

//        let before = self.debug(path: "", filter: .withoutFunction)
        let parent = try findObject(path: path.dropLast(), createIfNeeded: true)

        parent.setValue(value.toJSValue(in: context), forProperty: name)
//        let after = self.debug(path: "", filter: .withoutFunction)
        log.debug("set variable \(path.joined(separator: ".")) = \(value)")
        objectWillChange.send()
    }

    func execute(
        action: VS.JSAction,
        response: some JSValueConvertable
    ) throws(VS.Error) {
        _ = try invokeMethod(
            Bool.self,
            function: action.callback,
            args: [response]
        )

        objectWillChange.send()
    }

    func execute(
        actions: [VC.Action],
        params: [String: any JSValueConvertable]?,
        screenInstance: VS.ScreenInstance
    ) throws(VS.Error) {
        guard !actions.isEmpty else { return }

        for action in actions {
            var mergedParams = action.params ?? [:]

            if let params {
                for (key, value) in params {
                    mergedParams[key] = VC.Value(value)
                }
            }

            if let sdkMethod = action.sdkMethod,
               actionDispatcher.fastExecute(sdkMethod, params: mergedParams) { continue }

            let object = VS.ActionParameters(
                screenInstance: screenInstance,
                params: mergedParams
            )
            _ = try invokeMethod(
                Bool.self,
                path: action.pathWithScreenContext(screenInstance.contextPath),
                args: [object]
            )
        }

        objectWillChange.send()
    }
}

private extension String {
    var capitalizedFirst: String {
        guard let first else { return self }
        return first.uppercased() + dropFirst()
    }
}

// MARK: - Debug

extension VS.JSState {
    func debug(
        path: String,
        filter: VS.DebugFilter
    ) -> String {
        let path = if path.isEmpty { "globalThis" } else { path }

        let script =
            switch filter {
            case .withoutFunction:
                "JSON.stringify(\(path), null, 2)"
            case .withFunctionName:
                "JSON.stringify(\(path), (k, v) => typeof v === 'function' ? `function` : v , 2)"
            case .withFunctionCode:
                "JSON.stringify(\(path), (k, v) => typeof v === 'function' ? v.toString() : v , 2)"
            }

        let result = context.evaluateScript(script)
        return "\(path): \(result?.toString(), default: "unknown")"
    }

    func debug(
        variable: VC.Variable,
        screenInstance: VS.ScreenInstance?,
        filter: VS.DebugFilter
    ) -> String {
        let path: [String] =
            if let screenInstance {
                variable.pathWithScreenContext(screenInstance.contextPath)
            } else {
                variable.path
            }
        return debug(path: path.joined(separator: "."), filter: filter)
    }
}
