import CryptoKit
import Foundation
import Testing
@testable import TimetrackCore

/// Reading a Microsoft 365 calendar (#3) from scripted answers: Microsoft's sign-in page, its servers and the Keychain are replaced.
@MainActor
final class MicrosoftCalendarTests {
    final class Secret: SecretStore {
        var value: String?
        var isBroken = false
        func load() -> String? { value }
        func save(_ secret: String) throws { if isBroken { throw DiskFull() } else { value = secret } }
        func delete() throws { if isBroken { throw DiskFull() } else { value = nil } }
    }

    private let secret = Secret()
    private var requests: [URLRequest] = []
    private var answers: [(status: Int, body: String)] = []
    /// Happens while a request is on its way.
    private var whileAnswering: (() -> Void)?
    /// The page Microsoft opens for the user.
    private var page: URL?
    /// What it hands back; `nil`: the user closes it. "STATE" becomes the one of the request.
    private var callback: String? = "code=the-code&state=STATE"
    private lazy var calendar = MicrosoftCalendar(clientID: "client", secret: secret) { [unowned self] request in
        requests.append(request)
        whileAnswering?()
        guard !answers.isEmpty else { throw URLError(.notConnectedToInternet) }
        let answer = answers.removeFirst()
        return (Data(answer.body.utf8), HTTPURLResponse(url: request.url!, statusCode: answer.status, httpVersion: nil, headerFields: nil)!)
    } authorize: { [unowned self] url throws(CalendarError) in
        page = url
        guard let callback else { throw .cancelled }
        return URL(string: "msauth.de.habbo656.timetrack://auth?" + callback.replacing("STATE", with: Self.query(url)["state"] ?? ""))!
    }

    nonisolated private static let token = (200, #"{"access_token":"access-1","refresh_token":"refresh-1","expires_in":3600}"#)
    private let period = DateInterval(start: Date(timeIntervalSince1970: 1_797_724_800), duration: 7 * 86400) // 2026-12-20 00:00 UTC

    private static func query(_ url: URL) -> [String: String] {
        Dictionary(uniqueKeysWithValues: (URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []).map { ($0.name, $0.value ?? "") })
    }

    private func form(_ request: URLRequest) -> [String: String] {
        Self.query(URL(string: "x://x?" + String(decoding: request.httpBody ?? Data(), as: UTF8.self))!)
    }

    private func failure(_ body: () async throws -> Void) async -> CalendarError? {
        do { try await body() } catch { return error as? CalendarError }
        return nil
    }

    // MARK: Signing in

    @Test func signingInAsksOnlyToReadAndKeepsTheSignIn() async throws {
        answers = [Self.token]
        try await calendar.signIn()
        let page = try #require(page), asked = Self.query(page)
        #expect(page.host() == "login.microsoftonline.com")
        #expect(asked["scope"] == "https://graph.microsoft.com/Calendars.ReadBasic offline_access")
        #expect(asked["redirect_uri"] == "msauth.de.habbo656.timetrack://auth")
        let sent = form(try #require(requests.first))
        #expect(sent["code"] == "the-code")
        #expect(sent["client_secret"] == nil)
        // The proof belongs to the request (RFC 7636).
        let proof = Data(SHA256.hash(data: Data(try #require(sent["code_verifier"]).utf8))).base64EncodedString()
            .replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
        #expect(asked["code_challenge"] == proof)
        #expect(asked["code_challenge_method"] == "S256")
        #expect(secret.value == "refresh-1")
        try calendar.signOut()
        #expect(secret.value == nil)
    }

    @Test(arguments: [
        ("error=access_denied&error_description=AADSTS90094:+Administrator+consent+is+required.&state=STATE", CalendarError.needsAdministrator),
        ("error=consent_required&error_description=AADSTS90095%3A+x&state=STATE", .needsAdministrator),
        // "Return to the application without granting consent".
        ("error=access_denied&error_subcode=cancel&error_description=AADSTS65004:+User+declined&state=STATE", .cancelled),
        ("error=interaction_required&error_description=AADSTS53003:+Blocked+by+Conditional+Access&state=STATE", .refused),
        ("error=temporarily_unavailable&state=STATE", .unreachable),
        // Not the answer to this request.
        ("code=other&state=forged", .refused),
    ]) func aRefusedSignInIsExplained(callback: String, expected: CalendarError) async {
        self.callback = callback
        secret.value = "earlier"
        #expect(await failure { try await calendar.signIn() } == expected)
        #expect(requests.isEmpty)
        #expect(secret.value == "earlier")
    }

    @Test func closingThePageCancels() async {
        callback = nil
        #expect(await failure { try await calendar.signIn() } == .cancelled)
    }

    @Test func aSignInThatCannotBeKeptFails() async {
        answers = [Self.token]
        secret.isBroken = true
        #expect(await failure { try await calendar.signIn() } == .notStored)
        #expect(await failure { try calendar.signOut() } == .notStored)
    }

    // MARK: Reading

    @Test func eventsAreReadPageByPage() async throws {
        secret.value = "refresh-0"
        answers = [Self.token, (200, """
            {"value":[
              {"id":"a","subject":" Sprint\\n review ","isAllDay":false,"isCancelled":false,"responseStatus":{"response":"accepted"},
               "seriesMasterId":"s","start":{"dateTime":"2026-12-21T09:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-12-21T09:30:00.0000000","timeZone":"UTC"}},
              {"id":"b","subject":null,"isAllDay":true,"isCancelled":false,"responseStatus":{"response":"none"},"seriesMasterId":null,
               "start":{"dateTime":"2026-12-22T00:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-12-23T00:00:00.0000000","timeZone":"UTC"}}],
             "@odata.nextLink":"https://graph.microsoft.com/v1.0/me/calendarView?$skip=2"}
            """), (200, """
            {"value":[
              {"id":"c","subject":"No","isAllDay":false,"isCancelled":true,"responseStatus":{"response":"declined"},
               "start":{"dateTime":"2026-12-21T10:00:00.0000000","timeZone":"UTC"},"end":{"dateTime":"2026-12-21T11:00:00.0000000","timeZone":"UTC"}}]}
            """)]
        let events = try await calendar.events(in: period)
        #expect(events.map(\.id) == ["a", "b", "c"])
        #expect(events[0] == CalendarEvent(id: "a", title: "Sprint review", start: Date(timeIntervalSince1970: 1_797_843_600),
                                           end: Date(timeIntervalSince1970: 1_797_845_400), seriesID: "s"))
        #expect(events.map(\.isAllDay) == [false, true, false])
        #expect(events.map(\.isDeclined) == [false, false, true])
        #expect(events.map(\.isCancelled) == [false, false, true])
        #expect(events[1].title == "Untitled event")

        #expect(form(requests[0])["refresh_token"] == "refresh-0")
        // Replaced by the new one.
        #expect(secret.value == "refresh-1")
        let request = requests[1], query = Self.query(try #require(request.url))
        #expect(request.url?.path() == "/v1.0/me/calendarView")
        #expect(query["startDateTime"] == "2026-12-20T00:00:00Z")
        #expect(query["endDateTime"] == "2026-12-27T00:00:00Z")
        #expect(request.value(forHTTPHeaderField: "Prefer")?.contains(#"IdType="ImmutableId""#) == true)
        #expect(requests[1...].allSatisfy { $0.httpMethod == "GET" && $0.value(forHTTPHeaderField: "Authorization") == "Bearer access-1" })
    }

    @Test func theSignInIsSentToMicrosoftOnly() async {
        secret.value = "refresh-0"
        answers = [Self.token, (200, #"{"value":[],"@odata.nextLink":"https://example.com/next"}"#), (200, #"{"value":[]}"#)]
        #expect(await failure { _ = try await calendar.events(in: period) } == .unreachable)
        #expect(requests.count == 2)
    }

    @Test func anExpiredAccessTokenIsRenewedOnce() async throws {
        secret.value = "refresh-0"
        answers = [Self.token, (401, ""), Self.token, (200, #"{"value":[]}"#)]
        #expect(try await calendar.events(in: period).isEmpty)
        answers = [(401, ""), Self.token, (401, "")]
        #expect(await failure { _ = try await calendar.events(in: period) } == .signInExpired)
    }

    @Test(arguments: [
        ([(400, #"{"error":"invalid_grant","error_description":"AADSTS700082: The refresh token has expired due to inactivity."}"#)], CalendarError.signInExpired),
        ([(400, #"{"error":"invalid_grant","error_description":"AADSTS90094: Administrator consent is required."}"#)], .needsAdministrator),
        ([(400, #"{"error":"unauthorized_client"}"#)], .refused),
        ([(503, "")], .unreachable),
        // Offline.
        ([], .unreachable),
        ([MicrosoftCalendarTests.token, (403, "")], .refused),
        ([MicrosoftCalendarTests.token, (429, "")], .unreachable),
        ([MicrosoftCalendarTests.token, (200, "<html>")], .unreachable),
    ]) func aFailureIsExplained(answers: [(Int, String)], expected: CalendarError) async {
        secret.value = "refresh-0"
        self.answers = answers.map { (status: $0.0, body: $0.1) }
        #expect(await failure { _ = try await calendar.events(in: period) } == expected)
        // Only the user removes it.
        #expect(secret.value != nil)
    }

    @Test func anAnswerAfterDisconnectingStoresNothing() async {
        secret.value = "refresh-0"
        answers = [Self.token, (200, #"{"value":[]}"#)]
        whileAnswering = { [unowned self] in try? calendar.signOut() }
        #expect(await failure { _ = try await calendar.events(in: period) } == .unreachable)
        #expect(secret.value == nil)
        #expect(requests.count == 1)
    }

    @Test func withoutASignInTheUserHasToSignIn() async {
        #expect(await failure { _ = try await calendar.events(in: period) } == .signInExpired)
        #expect(requests.isEmpty)
    }
}
