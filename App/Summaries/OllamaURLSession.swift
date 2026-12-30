import Foundation
import TimetrackCore

/// The app's only network connection (docs/adr/0017).
struct OllamaURLSession: OllamaConnection {
    /// A redirect could send Activities to an address the user did not choose.
    private final class NoRedirects: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    /// Keeps nothing on disk: no cache, no cookies.
    private static let session = URLSession(configuration: .ephemeral)

    func answer(to request: URLRequest) async throws -> (status: Int, body: Data) {
        let (body, response) = try await Self.session.data(for: request, delegate: NoRedirects())
        guard let response = response as? HTTPURLResponse else { throw URLError(.badServerResponse) }
        return (response.statusCode, body)
    }
}
