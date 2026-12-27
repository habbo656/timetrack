import Foundation

/// Full hours of the day, as the Timeline labels them.
public enum HourFormat {
    /// "2 PM" with a 12-hour clock, "14:00" with a 24-hour clock. No single format gives both: the hour alone reads
    /// "14 Uhr" in German, the short time "2:00 PM" in US English.
    public static func text(hour: Int, locale: Locale = .autoupdatingCurrent) -> String {
        // In GMT, so that no change to or from daylight saving time shifts an hour.
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        let date = Date(timeIntervalSinceReferenceDate: Double(hour) * 3600)
        let style = switch locale.hourCycle {
        case .oneToTwelve, .zeroToEleven:
            Date.FormatStyle(locale: locale, calendar: calendar, timeZone: .gmt).hour()
        default:
            Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: .gmt)
        }
        return date.formatted(style)
    }
}
