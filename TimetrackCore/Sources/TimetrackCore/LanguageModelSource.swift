import Foundation

/// Where the language model that writes Project Summaries runs (docs/adr/0017).
public enum LanguageModelSource: String, CaseIterable, Sendable {
    case appleIntelligence = "apple-intelligence", ollama
}

/// Changed through the `Summarizer`, since that may end a run.
extension ProjectBook {
    /// Default Apple Intelligence.
    public var languageModelSource: LanguageModelSource {
        storedSettings?.languageModelSource.flatMap(LanguageModelSource.init) ?? .appleIntelligence
    }

    func setLanguageModelSource(_ source: LanguageModelSource) throws {
        settingsForChange.languageModelSource = source.rawValue
        try save()
    }

    /// Default this Mac.
    public var ollamaAddress: OllamaAddress {
        storedSettings?.ollamaAddress.flatMap(OllamaAddress.init) ?? .default
    }

    func setOllamaAddress(_ address: OllamaAddress) throws {
        settingsForChange.ollamaAddress = address.text
        try save()
    }

    /// The name of the model to use in Ollama; `nil` until the user selects one.
    public var ollamaModel: String? {
        storedSettings?.ollamaModel
    }

    func setOllamaModel(_ name: String?) throws {
        settingsForChange.ollamaModel = name
        try save()
    }
}
