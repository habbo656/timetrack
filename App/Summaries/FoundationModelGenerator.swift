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
