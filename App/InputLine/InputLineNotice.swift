import Foundation
import TimetrackMockData

extension InputLineError {
    /// The inline notice for this error; `nil` for an empty line.
    var notice: String? {
        switch self {
        case .empty: nil
        case let .unknownProject(name):
            String(localized: "No Project named “@\(name)”.", comment: "Input line notice for an unknown @Project")
        case .multipleProjects:
            String(localized: "Use only one @Project.", comment: "Input line notice for several @Projects")
        case .missingDescription:
            String(localized: "Type a description for the Activity.", comment: "Input line notice when only @Project was typed")
        }
    }
}
