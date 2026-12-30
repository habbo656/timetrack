import AppKit
import AuthenticationServices
import Security
import TimetrackCore

extension MicrosoftCalendar {
    /// The real one; `nil` while the app has no registration with Microsoft.
    static func forApp() -> MicrosoftCalendar? {
        guard !registeredClientID.isEmpty else { return nil }
        // Leaves nothing of the calendar in a cache on the disk.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 20
        let session = URLSession(configuration: configuration), signInPage = SignInPage()
        return MicrosoftCalendar(clientID: registeredClientID, secret: KeychainSecret(account: "microsoft"),
                                 send: { try await session.data(for: $0) },
                                 authorize: { url throws(CalendarError) in try await signInPage.open(url) })
    }
}

/// Shows Microsoft's page in the user's browser, so that the app never sees the password.
@MainActor
private final class SignInPage: NSObject, ASWebAuthenticationPresentationContextProviding {
    private var session: ASWebAuthenticationSession?

    func open(_ url: URL) async throws(CalendarError) -> URL {
        let result = await withCheckedContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callback: .customScheme(MicrosoftCalendar.callbackScheme),
                                                     completionHandler: Self.completion(continuation))
            session.presentationContextProvider = self
            self.session = session
            // When it cannot start, it calls the handler as well.
            session.start()
        }
        session = nil
        return try result.get()
    }

    /// Not on the main actor: the system calls it on a thread of its own.
    private nonisolated static func completion(
        _ continuation: CheckedContinuation<Result<URL, CalendarError>, Never>) -> @Sendable (URL?, (any Error)?) -> Void {
        { url, error in
            if let url { return continuation.resume(returning: .success(url)) }
            let isCancelled = (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin
            continuation.resume(returning: .failure(isCancelled ? .cancelled : .unreachable))
        }
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        NSApp.keyWindow ?? NSApp.windows.first { $0.isVisible } ?? ASPresentationAnchor()
    }
}

/// One secret in the login keychain. The data protection keychain needs a Team ID, which an ad-hoc signed app does not
/// have; so after an update macOS may ask the user to allow the access again (docs/adr/0016).
private struct KeychainSecret: SecretStore, Sendable {
    struct Failure: Error { let status: OSStatus }

    let account: String

    // Not on the main thread, which would stand still while macOS asks the user.
    func load() async -> String? { await Task.detached { read() }.value }
    func save(_ secret: String) async throws { try await Task.detached { try write(secret) }.value }

    private nonisolated var item: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "de.habbo656.timetrack.calendar", kSecAttrAccount: account]
    }

    private nonisolated func read() -> String? {
        var result: CFTypeRef?
        let status = SecItemCopyMatching(item.merging([kSecReturnData: true]) { $1 } as CFDictionary, &result)
        if status != errSecSuccess, status != errSecItemNotFound { NSLog("Timetrack: cannot read the calendar's sign-in: \(status)") }
        return (result as? Data).map { String(decoding: $0, as: UTF8.self) }
    }

    private nonisolated func write(_ secret: String) throws {
        let data = [kSecValueData: Data(secret.utf8)] as [CFString: Any]
        var status = SecItemUpdate(item as CFDictionary, data as CFDictionary)
        if status == errSecItemNotFound {
            let label = [kSecAttrLabel: "Timetrack Calendar"] as [CFString: Any]
            status = SecItemAdd(item.merging(data) { $1 }.merging(label) { $1 } as CFDictionary, nil)
        }
        if status != errSecSuccess { throw Failure(status: status) }
    }

    func delete() throws {
        let status = SecItemDelete(item as CFDictionary)
        if status != errSecSuccess, status != errSecItemNotFound { throw Failure(status: status) }
    }
}
