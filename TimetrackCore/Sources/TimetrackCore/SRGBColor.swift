import Foundation

/// An opaque sRGB colour, for the contrast of text on a Project's colour as WCAG 2 defines it.
public struct SRGBColor: Equatable, Sendable {
    public static let black = SRGBColor(red: 0, green: 0, blue: 0)
    public static let white = SRGBColor(red: 1, green: 1, blue: 1)

    /// 0...1.
    public let red, green, blue: Double

    public init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// What this colour looks like with `opacity` over a background.
    public func over(_ background: SRGBColor, opacity: Double) -> SRGBColor {
        func mix(_ channel: KeyPath<SRGBColor, Double>) -> Double {
            self[keyPath: channel] * opacity + background[keyPath: channel] * (1 - opacity)
        }
        return SRGBColor(red: mix(\.red), green: mix(\.green), blue: mix(\.blue))
    }

    /// Black or white, whichever stands out more. At least 4.5:1 (WCAG AA) on every colour: where both are equal, it is 4.58:1.
    public var textColor: SRGBColor {
        contrast(to: .white) >= contrast(to: .black) ? .white : .black
    }

    /// From 1 (equal luminance) to 21 (black and white).
    public func contrast(to other: SRGBColor) -> Double {
        let luminances = [luminance, other.luminance]
        return (luminances.max()! + 0.05) / (luminances.min()! + 0.05)
    }

    private var luminance: Double {
        func linear(_ channel: Double) -> Double {
            channel <= 0.04045 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }
}
