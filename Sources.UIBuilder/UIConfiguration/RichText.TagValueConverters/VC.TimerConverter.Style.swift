//
//  VC.TimerConverter.Style.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 08.12.2026.
//

extension VC.TimerConverter {
    enum Style {
        case days
        case hours
        case minutes
        case seconds
        case deciseconds
        case centiseconds
        case milliseconds

        case totalDays
        case totalHours
        case totalMinutes
        case totalSeconds
        case totalMilliseconds
    }
}

extension VC.TimerConverter.Style {
    var updatesPerSecond: Int {
        switch self {
        case .deciseconds: 10
        case .centiseconds: 100
        case .milliseconds, .totalMilliseconds: 120
        default: 1
        }
    }
}
