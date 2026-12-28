import Foundation

extension Calendar {
    /// The calendar the app and the widgets count Days and Weeks with: Monday is the first weekday, matching the Report's
    /// Week. It follows the Mac's time zone, as the date formats and pickers do; otherwise Days would shift against them when
    /// the zone changes while the app runs.
    public static var timetrack: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .autoupdatingCurrent
        calendar.firstWeekday = 2
        calendar.minimumDaysInFirstWeek = 4
        return calendar
    }
}
