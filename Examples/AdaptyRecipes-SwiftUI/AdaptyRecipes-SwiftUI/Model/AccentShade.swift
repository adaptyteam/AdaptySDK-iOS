//
//  AccentShade.swift
//  AdaptyRecipes-SwiftUI
//
//  The color maths: hex colors, the accent for text and controls, and contrast.
//

import SwiftUI
import UIKit

extension Color {
    /// The accent for text and controls: the brand color, lighter in the dark appearance.
    static let accentForeground = Color(UIColor { traits in
        let shade = AccentShade.foreground(for: AccentShade.hex(of: UIColor(DemoContent.accentColor)), dark: traits.userInterfaceStyle == .dark)
        return UIColor(Color(hex: shade))
    })

    /// Muted text, like the minutes and the lock: readable on a projector.
    static let mutedForeground = Color(uiColor: .mutedForeground)

    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }
}

extension UIColor {
    /// The system secondary color is about 3.4:1 on white, too faint on a projector. The dark appearance keeps it.
    static let mutedForeground = UIColor { traits in
        traits.userInterfaceStyle == .dark ? .secondaryLabel : UIColor(Color(hex: AccentShade.mutedLight))
    }
}

/// Keeps text in the accent color readable: a dark brand color gets lighter in the dark appearance.
enum AccentShade {
    /// The lightest dark background the accent text sits on: a grouped list cell.
    static let darkCell: UInt32 = 0x2C2C2E
    /// Muted text in the light appearance: 7.4:1 on white.
    static let mutedLight: UInt32 = 0x4D5852

    static func foreground(for hex: UInt32, dark: Bool) -> UInt32 {
        guard dark else { return hex }
        var shade = hex
        var amount = 0.0
        // Mixes in white until the text reaches the WCAG AA contrast on the dark cell background.
        while contrast(shade, darkCell) < 4.5, amount < 1 {
            amount += 0.05
            shade = mix(hex, with: 0xFFFFFF, amount: amount)
        }
        return shade
    }

    static func mix(_ hex: UInt32, with other: UInt32, amount: Double) -> UInt32 {
        func channel(_ shift: UInt32) -> UInt32 {
            let a = Double((hex >> shift) & 0xFF), b = Double((other >> shift) & 0xFF)
            return UInt32((a + (b - a) * amount).rounded()) << shift
        }
        return channel(16) | channel(8) | channel(0)
    }

    /// The sRGB value of a color, as 0xRRGGBB.
    static func hex(of color: UIColor) -> UInt32 {
        var (red, green, blue, alpha): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.resolvedColor(with: UITraitCollection(userInterfaceStyle: .light)).getRed(&red, green: &green, blue: &blue, alpha: &alpha)
        func byte(_ value: CGFloat) -> UInt32 { UInt32((min(max(value, 0), 1) * 255).rounded()) }
        return byte(red) << 16 | byte(green) << 8 | byte(blue)
    }

    /// WCAG contrast ratio of two colors, from 1 to 21.
    static func contrast(_ first: UInt32, _ second: UInt32) -> Double {
        let (a, b) = (luminance(first), luminance(second))
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func luminance(_ hex: UInt32) -> Double {
        func channel(_ shift: UInt32) -> Double {
            let value = Double((hex >> shift) & 0xFF) / 255
            return value <= 0.03928 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }
}
