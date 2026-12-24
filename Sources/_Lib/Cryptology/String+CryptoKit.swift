//
//  String+CryptoKit.swift
//  AdaptySDK
//
//  Created by Aleksei Valiano on 04.07.2025
//

import CryptoKit
import Foundation

extension String {
    @inlinable
    var md5: Insecure.MD5.Digest {
        Insecure.MD5.hash(data: Data(utf8))
    }

    @inlinable
    var sha256: SHA256.Digest {
        var string = self
        return string.withUTF8 {
            SHA256.hash(data: $0)
        }
    }
}

extension Digest {
    @inlinable
    var hexString: String {
        let digits = Array("0123456789abcdef".utf8)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(Self.byteCount * 2)
        for byte in self {
            bytes.append(digits[Int(byte >> 4)])
            bytes.append(digits[Int(byte & 15)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
