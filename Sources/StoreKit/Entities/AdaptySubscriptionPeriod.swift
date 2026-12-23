//
//  AdaptySubscriptionPeriod.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 20.10.2022.
//

import Foundation

public struct AdaptySubscriptionPeriod: Sendable, Hashable {
    /// A unit of time that a subscription period is specified in.
    public let unit: Unit

    /// A number of period units.
    public let numberOfUnits: Int

    package init(_ numberOfUnits: Int, _ unit: Unit) {
        self.unit = unit
        self.numberOfUnits = numberOfUnits
    }

}

public extension AdaptySubscriptionPeriod {
    var normalize: AdaptySubscriptionPeriod {
        switch unit {
        case .day where numberOfUnits.isMultiple(of: 7):
            .init(numberOfUnits / 7, .week)
        case .month where numberOfUnits.isMultiple(of: 12):
            .init(numberOfUnits / 12, .year)
        default:
            self
        }
    }
}

package extension AdaptySubscriptionPeriod {
    /// `price` paid for this period `repeatCount` times, per one `target` unit, not rounded.
    /// A month is 30 days; a year is 365 days, 52 weeks or 12 months.
    func price(_ price: Decimal, per target: Unit, repeatCount: Int = 1) -> Decimal? {
        guard let (numerator, denominator) = unit.length(in: target), numberOfUnits > 0, repeatCount > 0 else { return nil }
        // `Decimal`, not `Int`: a product of three counts can overflow.
        return price * Decimal(denominator) / (Decimal(numerator) * Decimal(numberOfUnits) * Decimal(repeatCount))
    }
}

private extension AdaptySubscriptionPeriod.Unit {
    /// One `self` measured in `target`, as an exact fraction: `Double` turns $30 a month into $7.000000001 a week.
    func length(in target: Self) -> (numerator: Int, denominator: Int)? {
        switch (self, target) {
        case (.day, .day), (.week, .week), (.month, .month), (.year, .year): (1, 1)
        case (.day, .week): (1, 7)
        case (.day, .month): (1, 30)
        case (.day, .year): (1, 365)
        case (.week, .day): (7, 1)
        case (.week, .month): (7, 30)
        case (.week, .year): (1, 52)
        case (.month, .day): (30, 1)
        case (.month, .week): (30, 7)
        case (.month, .year): (1, 12)
        case (.year, .day): (365, 1)
        case (.year, .week): (52, 1)
        case (.year, .month): (12, 1)
        default: nil
        }
    }
}

extension AdaptySubscriptionPeriod: CustomStringConvertible {
    public var description: String {
        "\(numberOfUnits) \(unit)"
    }
}

extension AdaptySubscriptionPeriod: Codable {
    enum CodingKeys: String, CodingKey {
        case unit
        case numberOfUnits = "number_of_units"
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            container.decode(Int.self, forKey: .numberOfUnits),
            container.decode(Unit.self, forKey: .unit)
        )
    }
}
