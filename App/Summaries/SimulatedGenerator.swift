import TimetrackCore

/// Simulates the language model for `--summarize`, so snapshots show each state reproducibly.
struct SimulatedGenerator: SummaryGenerator {
    enum State: String {
        /// Not simulated: the app uses `FoundationModelGenerator`.
        case model
        case available, preparing, off, ineligible, failing
    }

    struct Failure: Error {}

    let state: State

    func availability() async -> SummaryAvailability {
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
