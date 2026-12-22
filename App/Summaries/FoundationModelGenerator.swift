import Foundation
import FoundationModels
import TimetrackCore

/// Project Summaries from the on-device Apple Foundation Model (Seam B of spec #5).
struct FoundationModelGenerator: SummaryGenerator {
    /// Guided generation, so a refusal is an error instead of a text that would be stored as a bullet point.
    @Generable
    struct Answer {
        @Guide(description: "The bullet points, without list markers")
        var bulletPoints: [String]
    }

    var availability: SummaryAvailability {
        switch SystemLanguageModel.default.availability {
        case .available: .available
        case .unavailable(.modelNotReady): .preparing
        case .unavailable(.appleIntelligenceNotEnabled): .unavailable(.appleIntelligenceOff)
        case .unavailable(.deviceNotEligible): .unavailable(.deviceNotEligible)
        case .unavailable: .unavailable(.deviceNotEligible)
        }
    }

    func waitWhilePreparing() async throws {
        while availability == .preparing { try await Task.sleep(for: .seconds(2)) }
    }

    /// A session of its own for each summary: earlier ones must not influence it.
    func bullets(for request: SummaryRequest) async throws -> [String] {
        let session = LanguageModelSession(instructions: request.instructions)
        return try await session.respond(to: request.prompt, generating: Answer.self).content.bulletPoints
    }
}

/// Simulates the language model for `--summarize`, so snapshots show each state reproducibly.
struct SimulatedGenerator: SummaryGenerator {
    enum State: String {
        /// Not simulated: the app uses `FoundationModelGenerator`.
        case model
        case available, preparing, off, ineligible, failing
    }

    struct Failure: Error {}

    let state: State

    var availability: SummaryAvailability {
        switch state {
        case .model, .available, .failing: .available
        case .preparing: .preparing
        case .off: .unavailable(.appleIntelligenceOff)
        case .ineligible: .unavailable(.deviceNotEligible)
        }
    }

    func waitWhilePreparing() async throws {
        while true { try await Task.sleep(for: .seconds(60)) }
    }

    func bullets(for request: SummaryRequest) async throws -> [String] {
        if state == .failing { throw Failure() }
        return ["Simulated summary"]
    }
}
