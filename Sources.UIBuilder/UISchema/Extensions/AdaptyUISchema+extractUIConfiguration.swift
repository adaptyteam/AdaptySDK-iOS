//
//  AdaptyUISchema+extractUIConfiguration.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 15.09.2025.
//

import Foundation

extension AdaptyUIConfiguration {
    public init (
        from schema: AdaptyUISchema,
        id: String,
        withLocaleId localeId: LocaleId,
        environment: EnvironmentInfo
    ) throws {
        self = try Schema.ConfigurationBuilder(
            id: id,
            source: schema,
            withLocaleId: localeId
        ).localize(
            environment: environment
        )
    }
}
