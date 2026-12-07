//
//  VC.TimerConverter.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 20.04.2026.
//

import Foundation

extension VC {
    struct TimerConverter: AdaptyUITagValueConverter {
        let converter: VC.NumberConverter
        let style: Style

        func toString(_ value: Any) -> String? {
            switch value {
            case is Bool:
                nil
            case let value as NSNumber:
                converter.toString(
                    integer: toInteger(timeinterval: value.doubleValue)
                )
            default:
                nil
            }
        }

        func withLocale(_ locale: Locale) -> Self {
            .init(
                converter: converter.withLocale(locale),
                style: style
            )
        }
    }
}

private extension VC.TimerConverter {
    func toInteger(timeinterval: TimeInterval) -> Int {
        let timeinterval = min(max(0, timeinterval), 1e15)
        return switch style {
        case .days:
            Int(timeinterval) / 86400
        case .hours:
            Int(timeinterval) % 86400 / 3600
        case .minutes:
            Int(timeinterval) % 3600 / 60
        case .seconds:
            Int(timeinterval) % 60
        case .deciseconds:
            Int(timeinterval * 10) % 10
        case .centiseconds:
            Int(timeinterval * 100) % 100
        case .milliseconds:
            Int(timeinterval * 1000) % 1000
        case .totalDays:
            Int(timeinterval / 86400)
        case .totalHours:
            Int(timeinterval / 3600)
        case .totalMinutes:
            Int(timeinterval / 60)
        case .totalSeconds:
            Int(timeinterval)
        case .totalMilliseconds:
            Int(timeinterval * 1000)
        }
    }
}
