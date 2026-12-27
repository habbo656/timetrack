import Foundation

/// Where a click on a widget leads: the app opens for these URLs (scheme in `project.yml`).
enum WidgetLink: String {
    case inputLine = "timetrack://input-line"
    case today = "timetrack://today"

    var url: URL { URL(string: rawValue)! }

    init?(url: URL) { self.init(rawValue: url.absoluteString) }
}
