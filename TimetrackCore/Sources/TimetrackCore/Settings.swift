import Foundation
import SwiftData

/// The user's settings, one record in the store like all other data (docs/adr/0001). Settings not stored
/// here yet are still the prototype's and last until quit.
@Model
final class StoredSettings {
    /// How the menu bar shows tracking, as the app's raw value; `nil`: the default.
    var menuBarDisplay: String?

    init() {}
}

extension ProjectBook {
    /// How the menu bar shows tracking, as the app last stored it; `nil` until then.
    public var menuBarDisplay: String? {
        storedSettings?.menuBarDisplay
    }

    public func setMenuBarDisplay(_ display: String) throws {
        let settings = storedSettings ?? {
            let settings = StoredSettings()
            context.insert(settings)
            return settings
        }()
        settings.menuBarDisplay = display
        try save()
    }

    private var storedSettings: StoredSettings? {
        (try? context.fetch(FetchDescriptor<StoredSettings>()))?.first
    }
}
