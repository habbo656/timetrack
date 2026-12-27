import Testing
import TimetrackCore

/// The text colour on Timeline blocks (ticket #103).
struct SRGBColorTests {
    func color(_ hex: UInt32) -> SRGBColor {
        SRGBColor(red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    @Test(arguments: [(0x84CC16, 1.98), (0xF59E0B, 2.15), (0x14B8A6, 2.49), (0x10B981, 2.54),
                      (0xEC4899, 3.53), (0x3B82F6, 3.68), (0xEF4444, 3.76), (0x8B5CF6, 4.23), (0xFFFFFF, 1), (0x000000, 21)])
    func contrastToWhiteFollowsWCAG(hex: UInt32, expected: Double) {
        #expect(abs(color(hex).contrast(to: .white) - expected) < 0.01)
        #expect(color(hex).contrast(to: .white) == SRGBColor.white.contrast(to: color(hex)))
    }

    @Test func opacityMixesWithTheBackground() {
        #expect(SRGBColor.black.over(.white, opacity: 0.75) == SRGBColor(red: 0.25, green: 0.25, blue: 0.25))
        #expect(color(0x3B82F6).over(.white, opacity: 1) == color(0x3B82F6))
    }

    @Test func textIsDarkOnLightColoursAndLightOnDarkOnes() {
        #expect(color(0x84CC16).textColor == .black)
        #expect(color(0x1E3A8A).textColor == .white)
        // The same colour, translucent over a dark window.
        #expect(color(0x3B82F6).textColor == .black)
        #expect(color(0x3B82F6).over(color(0x1E1E1E), opacity: 0.8).textColor == .white)
    }

    @Test func textReachesWCAGAAOnEveryColour() {
        let steps = stride(from: 0.0, through: 1, by: 1.0 / 32)
        let lowest = steps.flatMap { red in
            steps.flatMap { green in
                steps.map { blue in
                    let color = SRGBColor(red: red, green: green, blue: blue)
                    return color.contrast(to: color.textColor)
                }
            }
        }.min()!
        #expect(lowest >= 4.5)
    }
}
