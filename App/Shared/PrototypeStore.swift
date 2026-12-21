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
            refresh()
            onChange?()
        }
    }
    var settings: MockSettings {
        didSet { onChange?() }
    }
    /// The moment `data` last changed or the Report was brought back; an open Report shows the running
    /// Time Entry as of then.
    private(set) var refreshedAt = LaunchOptions.now

    @ObservationIgnored var onChange: (() -> Void)?
    /// Asked before the Report edits tracked time; `false` refuses (an Away Time dialog is waiting for its answer).
    @ObservationIgnored var requestEdit: () -> Bool = { true }

    init(data: MockDataSet) {
        self.data = data
        settings = MockSettings()
        if let display = LaunchOptions.menuBarDisplay { settings.menuBarDisplay = display }
    }

    func refresh() {
        refreshedAt = LaunchOptions.now
    }
}
