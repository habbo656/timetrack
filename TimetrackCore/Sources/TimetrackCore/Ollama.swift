import Foundation

/// One HTTP exchange with Ollama: implemented with `URLSession` in the app, faked in tests.
public protocol OllamaConnection: Sendable {
    /// Ends when its task is cancelled. Must not follow redirects, since they lead away from the user's address.
    func answer(to request: URLRequest) async throws -> (status: Int, body: Data)
}

/// Why Ollama cannot write Project Summaries.
public enum OllamaProblem: Error, Equatable, Sendable {
    case notReachable
    /// macOS refuses plain HTTP to this address.
    case needsHTTPS
    /// Something else answers there.
    case notOllama
    case noModelSelected
    case modelMissing(String)
}

/// A model that can be called at an address.
public struct OllamaModel: Equatable, Sendable, Identifiable {
    public let name: String
    /// Runs on Ollama's servers, even when called at this Mac.
    public let isInCloud: Bool

    public var id: String { name }

    public init(name: String, isInCloud: Bool) {
        self.name = name
        self.isInCloud = isInCloud
    }
}

/// Ollama's API, as far as Project Summaries need it. Every request goes to the given address and has a timeout.
public struct Ollama: Sendable {
    private let connection: any OllamaConnection
    private let listTimeout: Duration
    private let answerTimeout: Duration

    /// The answer may take minutes, since Ollama first loads the model.
    public init(connection: any OllamaConnection, listTimeout: Duration = .seconds(10), answerTimeout: Duration = .seconds(300)) {
        self.connection = connection
        self.listTimeout = listTimeout
        self.answerTimeout = answerTimeout
    }

    // MARK: Models

    private struct ModelList: Decodable {
        struct Model: Decodable {
            let name: String
            let remote_model: String?
            let remote_host: String?
            let capabilities: [String]?
        }

        let models: [Model]?
    }

    /// The models that can write.
    public func models(at address: OllamaAddress) async throws(OllamaProblem) -> [OllamaModel] {
        let answer: (status: Int, body: Data)
        do {
            answer = try await send(URLRequest(url: address.url.appending(path: "api/tags")), timeout: listTimeout)
        } catch let error as URLError where error.code == .appTransportSecurityRequiresSecureConnection {
            throw .needsHTTPS
        } catch {
            throw .notReachable
        }
        guard answer.status == 200, let list = try? JSONDecoder().decode(ModelList.self, from: answer.body) else { throw .notOllama }
        return (list.models ?? []).filter { $0.capabilities?.contains("completion") ?? true }.map { model in
            // The names of Ollama's own cloud models end like this; one copied to another name is known by its remote host.
            let isNamedCloud = model.name.hasSuffix(":cloud") || model.name.hasSuffix("-cloud")
            let isRemote = [model.remote_model, model.remote_host].contains { $0?.isEmpty == false }
            return OllamaModel(name: model.name, isInCloud: isRemote || isNamedCloud)
        }
    }

    // MARK: Writing

    private struct Chat: Encodable {
        struct Message: Codable {
            let role: String
            let content: String
        }

        /// The JSON schema of `Bullets`.
        struct Format: Encodable {
            struct Properties: Encodable {
                struct List: Encodable {
                    let type = "array"
                    let items = ["type": "string"]
                }

                let bulletPoints = List()
            }

            let type = "object"
            let properties = Properties()
            let required = ["bulletPoints"]
        }

        let model: String
        let messages: [Message]
        let stream = false
        /// Rewording needs no reasoning, which takes many times longer.
        let think = false
        let format = Format()
    }

    private struct Reply: Decodable { let message: Chat.Message }
    private struct Bullets: Decodable { let bulletPoints: [String] }
    struct UnusableAnswer: Error, Equatable { let status: Int }

    /// The counterpart of the guide in the app's `FoundationModelGenerator`. The form is also described in words, since not
    /// every model keeps to the schema.
    private static let form = """
        Each bullet point rewords an activity as a short professional phrase that says what was done, without details the \
        activity does not name; it is never a copy of the activity. Answer only with JSON of this form: \
        {"bulletPoints": ["…", "…"]}
        """

    public func bullets(for request: SummaryRequest, model: String, at address: OllamaAddress) async throws -> [String] {
        var post = URLRequest(url: address.url.appending(path: "api/chat"))
        post.httpMethod = "POST"
        post.setValue("application/json", forHTTPHeaderField: "Content-Type")
        post.httpBody = try JSONEncoder().encode(Chat(model: model, messages: [
            .init(role: "system", content: "\(request.instructions)\n\n\(Self.form)"),
            .init(role: "user", content: request.prompt),
        ]))
        let answer = try await send(post, timeout: answerTimeout)
        guard answer.status == 200, let reply = try? JSONDecoder().decode(Reply.self, from: answer.body),
              let bullets = Self.bullets(in: reply.message.content) else { throw UnusableAnswer(status: answer.status) }
        return bullets
    }

    /// Ollama's cloud does not enforce the schema, so the JSON may be surrounded by text, or be a Markdown list instead.
    /// Any other text, such as a refusal, is no answer.
    private static func bullets(in content: String) -> [String]? {
        if let start = content.firstIndex(of: "{"), let end = content.lastIndex(of: "}"), start < end,
           let answer = try? JSONDecoder().decode(Bullets.self, from: Data(content[start...end].utf8)) {
            return answer.bulletPoints
        }
        let items = content.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { line in ["- ", "* ", "• "].contains { line.hasPrefix($0) } }
            .map { String($0.dropFirst(2)) }
        return items.isEmpty ? nil : items
    }

    // MARK: Sending

    private func send(_ request: URLRequest, timeout: Duration) async throws -> (status: Int, body: Data) {
        var request = request
        // URLSession's own one, 60 seconds by default, counts from the last byte received.
        request.timeoutInterval = Double(timeout.components.seconds) + 1
        return try await withThrowingTaskGroup { [request, connection] group in
            group.addTask { try await connection.answer(to: request) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw URLError(.timedOut)
            }
            defer { group.cancelAll() }
            return try await group.next()!
        }
    }
}

/// Project Summaries from the model the user selected in Ollama.
struct OllamaGenerator: SummaryGenerator {
    let ollama: Ollama
    let address: OllamaAddress
    let model: String?

    private func problem() async -> OllamaProblem? {
        guard let model else { return .noModelSelected }
        do {
            return try await ollama.models(at: address).contains { $0.name == model } ? nil : .modelMissing(model)
        } catch {
            return error
        }
    }

    func availability() async -> SummaryAvailability {
        await problem().map { .unavailable(.ollama($0)) } ?? .available
    }

    /// It is never `preparing`: loading the model is part of its first answer.
    func waitWhilePreparing() async throws {}

    func bullets(for request: SummaryRequest) async throws -> [String] {
        guard let model else { throw OllamaProblem.noModelSelected }
        return try await ollama.bullets(for: request, model: model, at: address)
    }
}
