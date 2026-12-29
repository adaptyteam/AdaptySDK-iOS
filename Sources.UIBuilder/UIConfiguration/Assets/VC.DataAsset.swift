//
//  VC.DataAsset.swift
//  AdaptyUIBuilder
//
//  Created by Aleksei Valiano on 31.08.2026.
//

import Foundation

extension VC {
    public struct DataAsset: Sendable, Hashable {
        public let url: URL?
        public let value: Data?
        public let customId: String?
        public let format: String
    }
}
