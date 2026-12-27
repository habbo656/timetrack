import Foundation
import Testing
import TimetrackCore

/// The labels of the Timeline's hour gutter (ticket #28).
struct HourFormatTests {
    /// `hourCycle` stands for the system's 12/24-hour setting; `nil` keeps the region's own.
    func labels(_ identifier: String, _ hourCycle: Locale.HourCycle? = nil) -> [String] {
        var components = Locale.Components(identifier: identifier)
        if let hourCycle { components.hourCycle = hourCycle }
        let locale = Locale(components: components)
        // ICU separates "2" and "PM" by a narrow no-break space.
        return [0, 12, 14].map { HourFormat.text(hour: $0, locale: locale).replacing("\u{202F}", with: " ") }
    }

    @Test func a12HourClockShowsOnlyTheHour() {
        #expect(labels("en_US") == ["12 AM", "12 PM", "2 PM"])
    }

    @Test func a24HourClockShowsTheShortTime() {
        #expect(labels("de_DE") == ["0:00", "12:00", "14:00"])
    }

    @Test func theClockSettingDecidesNotTheLanguage() {
        #expect(labels("de_DE", .oneToTwelve) == ["12 AM", "12 PM", "2 PM"])
        #expect(labels("en_US", .zeroToTwentyThree) == ["00:00", "12:00", "14:00"])
    }
}
