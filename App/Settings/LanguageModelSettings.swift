import AppKit
import Observation
import SwiftUI
import TimetrackCore

/// The choice of the language model for Project Summaries, and what Ollama offers. It lives as long as the app, so that an
/// address that is not valid yet is still there when Settings are opened again.
@MainActor
@Observable
final class LanguageModelSettings {
    var source: LanguageModelSource {
        get { storedSource }
        set {
            store.attempt { try store.summarizer.setLanguageModelSource(newValue) }
            storedSource = store.projectBook.languageModelSource
            refresh()
        }
    }
    /// The name of the model in Ollama.
    var model: String? {
        get { storedModel }
        set {
            store.attempt { try store.summarizer.setOllamaModel(newValue) }
            storedModel = store.projectBook.ollamaModel
        }
    }
    /// As typed; used only once it is committed, since half an address may be another computer's.
    var addressText: String {
        didSet { if addressText != oldValue { isAddressInvalid = false } }
    }
    private(set) var isAddressInvalid = false
    /// The models at the address; `nil` while unknown.
    private(set) var models: [OllamaModel]?
    /// Why they are unknown.
    private(set) var problem: OllamaProblem?
    private(set) var isLoading = false

    private var storedSource: LanguageModelSource
    private var storedModel: String?
    private var address: OllamaAddress
    @ObservationIgnored private unowned let store: AppStore
    @ObservationIgnored private var loading: Task<Void, Never>?

    init(store: AppStore) {
        self.store = store
        storedSource = store.projectBook.languageModelSource
        storedModel = store.projectBook.ollamaModel
        address = store.projectBook.ollamaAddress
        addressText = store.projectBook.ollamaAddress.text
    }

    private var isOllamaUsed: Bool { source == .ollama && store.summarizesWithModel }

    /// The computer that Activities are sent to, unless it is this Mac.
    var remoteHost: String? { isOllamaUsed && !address.isThisMac ? address.host : nil }
    /// Whether the selected model runs on Ollama's servers.
    var sendsToCloud: Bool { isOllamaUsed && models?.first { $0.name == model }?.isInCloud == true }
    var isOnThisMac: Bool { address.isThisMac }

    /// Stores the typed address if it is valid, and asks there for the models.
    func commitAddress() {
        let previous = address
        guard storeAddress(), address != previous else { return }
        models = nil
        problem = nil
        refresh()
    }

    /// Returns whether the typed address is the stored one now. Contacts nobody, for quitting.
    func storeAddress() -> Bool {
        guard let typed = OllamaAddress(addressText) else {
            isAddressInvalid = true
            return false
        }
        if typed != address {
            let isStored = store.attempt { try store.summarizer.setOllamaAddress(typed) }
            guard isStored else { return false }
            address = typed
        }
        addressText = typed.text
        return true
    }

    /// Asks Ollama for its models, if it is in use.
    func refresh() {
        loading?.cancel()
        guard isOllamaUsed else {
            (models, problem, isLoading) = (nil, nil, false)
            return
        }
        isLoading = true
        loading = Task { [address, ollama = store.summarizer.ollama] in
            var found: [OllamaModel]?, failure: OllamaProblem?
            do throws(OllamaProblem) { found = try await ollama.models(at: address) } catch { failure = error }
            guard !Task.isCancelled else { return }
            (models, problem, isLoading) = (found, failure, false)
        }
    }

    /// Returns once the last `refresh` is done.
    func refreshed() async { await loading?.value }
}

/// Settings' controls for it, within the section on Project Summaries.
struct LanguageModelRows: View {
    @Bindable var settings: LanguageModelSettings
    @FocusState private var isAddressFocused: Bool
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Picker("Language Model", selection: $settings.source) {
            Text(verbatim: "Apple Intelligence").tag(LanguageModelSource.appleIntelligence)
            Text(verbatim: "Ollama").tag(LanguageModelSource.ollama)
        }
        .onAppear { settings.refresh() }
        // Ollama may have been started, or a model installed, meanwhile. Only for Settings: they keep their content while closed.
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.didBecomeKeyNotification)) { notification in
            if Self.isSettings(notification) {
                settings.refresh()
            } else if isAddressFocused {
                // Going on in another window of the app, e.g. to "Summarize". Another app may be where the address is copied from.
                settings.commitAddress()
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSWindow.willCloseNotification)) { notification in
            if Self.isSettings(notification), isAddressFocused { settings.commitAddress() }
        }
        if settings.source == .ollama {
            TextField("Ollama Address", text: $settings.addressText, prompt: Text(verbatim: OllamaAddress.default.text))
                .foregroundStyle(isEnabled ? .primary : .tertiary)
                .focused($isAddressFocused)
                .onSubmit { settings.commitAddress() }
                .onChange(of: isAddressFocused) { if !isAddressFocused { settings.commitAddress() } }
            if isEnabled, settings.isAddressInvalid {
                Notice(text: String(localized: "This is not a valid address, so it is not used. Enter it like http://localhost:11434.",
                                    comment: "Notice under the address of Ollama"))
            }
            // Also under an invalid one, since the last valid one stays in use.
            if isEnabled, let host = settings.remoteHost {
                Notice(text: String(localized: "To summarize them, Timetrack sends your Activities to another computer: \(host).",
                                    comment: "Notice under the address of Ollama; the value is the name of a computer"))
            }
            Picker(selection: $settings.model) {
                if settings.model == nil { Text("Select a model").tag(String?.none) }
                if let model = settings.model, settings.models?.contains(where: { $0.name == model }) != true {
                    // Missing for certain only once Ollama has answered.
                    (settings.models == nil ? Text(verbatim: model) : Text("\(model) (not installed)")).tag(String?.some(model))
                }
                ForEach(settings.models ?? []) { model in
                    (model.isInCloud ? Text("\(model.name) (cloud)") : Text(verbatim: model.name)).tag(String?.some(model.name))
                }
            } label: {
                HStack {
                    Text("Ollama Model")
                    if settings.isLoading { ProgressView().controlSize(.small) }
                }
            }
            if isEnabled, let modelNotice {
                HStack {
                    Notice(text: modelNotice)
                    if !settings.sendsToCloud {
                        Spacer()
                        Button("Try Again") { settings.refresh() }.disabled(settings.isLoading)
                    }
                }
            }
        }
    }

    private static func isSettings(_ notification: Notification) -> Bool {
        (notification.object as? NSWindow)?.frameAutosaveName == SettingsView.windowName
    }

    private var modelNotice: String? {
        if settings.sendsToCloud {
            return String(localized: "This model runs in the cloud: your Activities are sent to Ollama's servers.",
                          comment: "Notice under the selected model")
        }
        if let problem = settings.problem { return Self.text(problem, isOnThisMac: settings.isOnThisMac) }
        guard settings.models?.isEmpty == true else { return nil }
        return String(localized: "Ollama has no models yet. Install one with Ollama first.", comment: "Notice under the list of models")
    }

    private static func text(_ problem: OllamaProblem, isOnThisMac: Bool) -> String? {
        switch problem {
        case .notReachable where isOnThisMac:
            String(localized: "Ollama cannot be reached. Check that it is running on this Mac.", comment: "Notice under the list of models")
        case .notReachable:
            String(localized: "Ollama cannot be reached. Check that it is running there, and that Timetrack is allowed in System Settings › Privacy & Security › Local Network.",
                   comment: "Notice under the list of models")
        case .needsHTTPS:
            String(localized: "macOS allows http:// only for this Mac and the local network. Enter an address that starts with https://.",
                   comment: "Notice under the list of models")
        case .notOllama:
            String(localized: "Ollama does not answer at this address, but something else does.", comment: "Notice under the list of models")
        case .noModelSelected, .modelMissing: nil
        }
    }
}

/// A notice that VoiceOver speaks when it appears.
private struct Notice: View {
    let text: String

    var body: some View {
        NoticeLabel(text: text)
            .fixedSize(horizontal: false, vertical: true)
            .onChange(of: text, initial: true) { VoiceOver.announce(text) }
    }
}
