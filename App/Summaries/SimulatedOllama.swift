import Foundation
import TimetrackCore

/// Simulates Ollama for isolated runs and tests, which send nothing over the network.
struct SimulatedOllama: OllamaConnection {
    enum State: String {
        /// Not simulated: the app uses `OllamaURLSession`.
        case real
        case reachable, cloud, unreachable
        case noModels = "no-models"
    }

    static let localModel = "gemma4:latest"
    static let cloudModel = "gpt-oss:120b-cloud"

    let state: State

    func answer(to request: URLRequest) async throws -> (status: Int, body: Data) {
        guard state != .unreachable else { throw URLError(.cannotConnectToHost) }
        let body = switch request.url?.lastPathComponent {
        case "tags" where state == .noModels: #"{"models": []}"#
        case "tags":
            """
            {"models": [{"name": "\(Self.localModel)"},
                        {"name": "\(Self.cloudModel)", "remote_model": "gpt-oss:120b", "remote_host": "https://ollama.com:443"}]}
            """
        default: #"{"message": {"role": "assistant", "content": "{\"bulletPoints\": [\"Simulated summary by Ollama\"]}"}}"#
        }
        return (200, Data(body.utf8))
    }
}
