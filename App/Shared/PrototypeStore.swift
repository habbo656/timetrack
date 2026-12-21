import Foundation
import Observation
import TimetrackMockData

/// The prototype's mock state, shared by the menu bar and all windows; it lasts until the app quits.
/// Phase 2 replaces it with TimetrackCore.
@MainActor
@Observable
final class PrototypeStore {
    var data: MockDataSet {
        didSet {
            changedAt = LaunchOptions.now
            onChange?()
        }
    }
    var settings: MockSettings {
        didSet { onChange?() }
    }
    /// The moment of the last change to `data`; an open Report shows the running Time Entry as of then.
    private(set) var changedAt = LaunchOptions.now

    @ObservationIgnored var onChange: (() -> Void)?
    /// Asked before the Report edits tracked time; `false` refuses (an Away Time dialog is waiting for its answer).
    @ObservationIgnored var mayEdit: () -> Bool = { true }

    init(data: MockDataSet) {
        self.data = data
        settings = MockSettings()
        if let display = LaunchOptions.menuBarDisplay { settings.menuBarDisplay = display }
    }
}
