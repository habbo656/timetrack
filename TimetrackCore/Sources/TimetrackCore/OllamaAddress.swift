import Foundation
import Network

/// Where Ollama answers (docs/adr/0017).
public struct OllamaAddress: Equatable, Sendable {
    public static let `default` = OllamaAddress("http://localhost:11434")!

    /// Without a slash at the end.
    public let url: URL
    public let host: String

    public var text: String { url.absoluteString }

    /// `nil` for what is no address. Without a scheme it means HTTP and Ollama's port, as in Ollama's own OLLAMA_HOST.
    public init?(_ typed: String) {
        let typed = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasScheme = typed.contains("://")
        guard var parts = URLComponents(string: hasScheme ? typed : "http://\(typed)", encodingInvalidCharacters: false),
              let scheme = parts.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = parts.host?.lowercased(), !host.isEmpty,
              // Signing in is not supported.
              parts.user == nil, parts.password == nil, parts.query == nil, parts.fragment == nil,
              parts.port.map({ (1...65535).contains($0) }) ?? true else { return nil }
        parts.scheme = scheme
        parts.host = host
        if !hasScheme, parts.port == nil { parts.port = 11434 }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let url = parts.url else { return nil }
        self.url = url
        self.host = host.trimmingCharacters(in: ["[", "]"])
    }

    /// Whether what is sent there stays on this Mac.
    public var isThisMac: Bool {
        host == "localhost" || IPv4Address(host)?.rawValue.first == 127 || IPv6Address(host)?.isLoopback == true
    }
}
