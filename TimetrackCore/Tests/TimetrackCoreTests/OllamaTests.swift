import Foundation
import Testing
@testable import TimetrackCore // only to name the error of an unusable answer

/// The address of Ollama as the user types it (ticket #161).
struct OllamaAddressTests {
    @Test(arguments: [
        ("http://localhost:11434", "http://localhost:11434"),
        (" http://localhost:11434/ ", "http://localhost:11434"),
        // Without a scheme, as in OLLAMA_HOST: Ollama's port.
        ("localhost", "http://localhost:11434"),
        ("localhost:8080", "http://localhost:8080"),
        ("192.168.1.5", "http://192.168.1.5:11434"),
        ("[::1]:11434", "http://[::1]:11434"),
        // With one, the scheme's.
        ("https://ollama.example.com", "https://ollama.example.com"),
        ("HTTPS://Example.com/ollama/", "https://example.com/ollama"),
    ]) func anAddressIsCompleted(typed: String, address: String) throws {
        #expect(try #require(OllamaAddress(typed)).text == address)
    }

    @Test(arguments: ["", " ", "http://", "ftp://localhost", "http://local host", "localhost:99999", "localhost:0", "localhost:abc",
                      "http://user:secret@localhost", "http://localhost?x=1", "http://localhost#x", "file:///etc"])
    func anInvalidAddressIsRefused(typed: String) {
        #expect(OllamaAddress(typed) == nil)
    }

    @Test(arguments: [("localhost", true), ("LOCALHOST:80", true), ("127.0.0.1", true), ("127.1.2.3", true), ("[::1]", true),
                      ("192.168.1.5", false), ("mac.local", false), ("127.0.0.1.example.com", false), ("localhost.example.com", false),
                      ("https://ollama.com", false)])
    func onlyALoopbackAddressIsThisMac(typed: String, isThisMac: Bool) throws {
        #expect(try #require(OllamaAddress(typed)).isThisMac == isThisMac)
    }
}

/// Stands in for the network and Ollama behind it.
final class FakeOllama: OllamaConnection, @unchecked Sendable {
    private let lock = NSLock()
    private var received: [URLRequest] = []
    /// What each path answers; by default, one installed model that writes "Generated".
    private var answers: [String: @Sendable () async throws -> (status: Int, body: Data)] = [
        "/api/tags": { (200, Data(#"{"models":[{"name":"gemma4:latest"}]}"#.utf8)) },
        "/api/chat": { (200, Data(#"{"message":{"role":"assistant","content":"{\"bulletPoints\":[\"Generated\"]}"}}"#.utf8)) },
    ]

    var requests: [URLRequest] { lock.withLock { received } }
    /// The requests to write a Project Summary.
    var chats: [URLRequest] { requests.filter { $0.url?.lastPathComponent == "chat" } }

    func on(_ path: String, _ answer: @escaping @Sendable () async throws -> (status: Int, body: Data)) {
        lock.withLock { answers[path] = answer }
    }

    func on(_ path: String, _ body: String, status: Int = 200) {
        on(path) { (status, Data(body.utf8)) }
    }

    /// The model's answer to every request.
    func write(_ content: String) throws {
        let body = try JSONEncoder().encode(["message": ["role": "assistant", "content": content]])
        on("/api/chat") { (200, body) }
    }

    func answer(to request: URLRequest) async throws -> (status: Int, body: Data) {
        let answer = lock.withLock {
            received.append(request)
            return request.url.flatMap { url in answers.first { url.path().hasSuffix($0.key) }?.value }
        }
        guard let answer else { throw URLError(.badURL) }
        return try await answer()
    }
}

/// Talking to Ollama, without a running one (ticket #161).
struct OllamaTests {
    let connection = FakeOllama()
    var ollama: Ollama { Ollama(connection: connection, listTimeout: .milliseconds(50), answerTimeout: .milliseconds(50)) }
    let request = SummaryRequest(instructions: "Be brief.", prompt: "<activities>\n- Fix login (90 minutes)\n</activities>")

    func problem() async -> OllamaProblem? {
        do {
            _ = try await ollama.models(at: .default)
            return nil
        } catch { return error }
    }

    @Test func theInstalledModelsAreListedAndThoseInTheCloudMarked() async throws {
        connection.on("/api/tags", """
            {"models": [
              {"name": "qwen4:35b", "size": 1, "capabilities": ["completion", "thinking"]},
              {"name": "gpt-oss:120b-cloud", "remote_model": "gpt-oss:120b", "remote_host": "https://ollama.com:443"},
              {"name": "renamed", "remote_model": "", "remote_host": "https://ollama.com:443"},
              {"name": "gemma4:cloud"},
              {"name": "gemma4:latest", "remote_model": "", "remote_host": ""},
              {"name": "embedder", "capabilities": ["embedding"]}
            ]}
            """)
        let models = try await ollama.models(at: #require(OllamaAddress("https://example.com/ollama")))
        #expect(models == [OllamaModel(name: "qwen4:35b", isInCloud: false), OllamaModel(name: "gpt-oss:120b-cloud", isInCloud: true),
                           OllamaModel(name: "renamed", isInCloud: true), OllamaModel(name: "gemma4:cloud", isInCloud: true),
                           OllamaModel(name: "gemma4:latest", isInCloud: false)])
        #expect(connection.requests.map(\.url?.absoluteString) == ["https://example.com/ollama/api/tags"])
    }

    @Test func withoutAnyModelTheListIsEmpty() async throws {
        connection.on("/api/tags", #"{"models": []}"#)
        #expect(try await ollama.models(at: .default).isEmpty)
        connection.on("/api/tags", #"{"models": null}"#)
        #expect(try await ollama.models(at: .default).isEmpty)
    }

    @Test func whatKeepsOllamaFromAnsweringIsNamed() async {
        connection.on("/api/tags") { throw URLError(.cannotConnectToHost) }
        #expect(await problem() == .notReachable)
        connection.on("/api/tags") { throw URLError(.appTransportSecurityRequiresSecureConnection) }
        #expect(await problem() == .needsHTTPS)
        connection.on("/api/tags", "<html>", status: 200)
        #expect(await problem() == .notOllama)
        connection.on("/api/tags", #"{"models": []}"#, status: 302)
        #expect(await problem() == .notOllama)
    }

    @Test(.timeLimit(.minutes(1))) func aServerThatNeverAnswersIsNotReachable() async {
        connection.on("/api/tags") {
            try await Task.sleep(for: .seconds(3600))
            return (200, Data())
        }
        #expect(await problem() == .notReachable)
    }

    @Test func theModelIsAskedForAListOfBulletPoints() async throws {
        #expect(try await ollama.bullets(for: request, model: "gemma4:latest", at: .default) == ["Generated"])
        let chat = try #require(connection.chats.first)
        #expect(chat.httpMethod == "POST")
        #expect(chat.url?.absoluteString == "http://localhost:11434/api/chat")
        let sent = try #require(chat.httpBody)
        let body = try #require(JSONSerialization.jsonObject(with: sent) as? [String: Any])
        #expect(body["model"] as? String == "gemma4:latest")
        #expect(body["stream"] as? Bool == false)
        #expect(body["think"] as? Bool == false)
        #expect(body["format"] != nil)
        let messages = try #require(body["messages"] as? [[String: String]])
        #expect(messages.map { $0["role"] } == ["system", "user"])
        #expect(messages[0]["content"]?.hasPrefix("Be brief.") == true)
        #expect(messages[1]["content"] == request.prompt)
    }

    /// Ollama's cloud does not enforce the form of the answer.
    @Test(arguments: [
        #"{"bulletPoints": ["One", "Two"]}"#,
        "```json\n{\"bulletPoints\": [\"One\", \"Two\"]}\n```",
        "Here you are: {\"bulletPoints\": [\"One\", \"Two\"]}",
        "Here you are:\n\n- One\n* Two\n",
    ]) func anAnswerInAnotherFormIsRead(content: String) async throws {
        try connection.write(content)
        #expect(try await ollama.bullets(for: request, model: "m", at: .default) == ["One", "Two"])
    }

    @Test(arguments: ["", "I cannot help with that.", #"{"bulletPoints": ["One"#, #"{"points": ["One"]}"#, #"{"bulletPoints": "One"}"#])
    func anUnusableAnswerIsAFailure(content: String) async throws {
        try connection.write(content)
        await #expect(throws: Ollama.UnusableAnswer(status: 200)) { try await ollama.bullets(for: request, model: "m", at: .default) }
    }

    @Test(.timeLimit(.minutes(1))) func anErrorOrNoAnswerIsAFailure() async {
        connection.on("/api/chat", #"{"error": "model 'm' not found"}"#, status: 404)
        await #expect(throws: Ollama.UnusableAnswer(status: 404)) { try await ollama.bullets(for: request, model: "m", at: .default) }
        connection.on("/api/chat") {
            try await Task.sleep(for: .seconds(3600))
            return (200, Data())
        }
        await #expect(throws: URLError(.timedOut)) { try await ollama.bullets(for: request, model: "m", at: .default) }
    }
}
