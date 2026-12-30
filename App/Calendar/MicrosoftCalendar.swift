import CryptoKit
import Foundation
import TimetrackCore

/// Where the sign-in is kept.
@MainActor
protocol SecretStore {
    /// These two may wait for the user to allow the access.
    func load() async -> String?
    func save(_ secret: String) async throws
    /// Does nothing when there is none.
    func delete() throws
}

/// The calendar of a Microsoft 365 account, read through Microsoft Graph (docs/adr/0016). The user signs in on Microsoft's
/// own page (OAuth 2.0 with PKCE, a public client without a secret); only the refresh token is kept.
@MainActor
final class MicrosoftCalendar: CalendarProvider {
    /// The "Application (client) ID" of Timetrack's registration in Microsoft Entra; no secret. While it is empty, the app
    /// offers no calendar.
    static let registeredClientID = ""

    /// What Entra derives from the bundle id for the platform "iOS / macOS".
    static let callbackScheme = "msauth.de.habbo656.timetrack"
    private static let redirectURI = callbackScheme + "://auth"
    /// The least that gives title and times. `offline_access` keeps the sign-in.
    private static let scope = "https://graph.microsoft.com/Calendars.ReadBasic offline_access"
    private static let signInServer = "https://login.microsoftonline.com/common/oauth2/v2.0/"

    private let clientID: String
    private let secret: any SecretStore
    private let send: @MainActor (URLRequest) async throws -> (Data, URLResponse)
    private let authorize: @MainActor (URL) async throws(CalendarError) -> URL
    /// Kept in memory only.
    private var accessToken: (value: String, expiresAt: Date)?
    /// Counts signing in and out: a token requested for an earlier sign-in must not be kept.
    private var signInCount = 0

    /// `authorize` shows Microsoft's page and returns the address it leads back to.
    init(clientID: String, secret: any SecretStore, send: @escaping @MainActor (URLRequest) async throws -> (Data, URLResponse),
         authorize: @escaping @MainActor (URL) async throws(CalendarError) -> URL) {
        self.clientID = clientID
        self.secret = secret
        self.send = send
        self.authorize = authorize
    }

    // MARK: Signing in

    func signIn() async throws(CalendarError) {
        let verifier = Self.randomText(), state = Self.randomText()
        var page = URLComponents(string: Self.signInServer + "authorize")!
        page.queryItems = [
            "client_id": clientID, "response_type": "code", "redirect_uri": Self.redirectURI, "response_mode": "query",
            "scope": Self.scope, "state": state, "prompt": "select_account", "code_challenge_method": "S256",
            "code_challenge": Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8)))),
        ].map(URLQueryItem.init)
        let callback = try await authorize(page.url!)

        // Spaces arrive as "+".
        let answer = URLComponents(string: callback.absoluteString.replacing("+", with: "%20"))?.queryItems ?? []
        func value(_ name: String) -> String? { answer.first { $0.name == name }?.value }
        guard value("state") == state else { throw .refused }
        if let error = value("error") { throw Self.signInError(error, description: value("error_description")) }
        guard let code = value("code") else { throw .refused }
        signInCount += 1
        // Not `signInExpired`, which would ask to do what the user is doing.
        let isExpired: Bool
        do {
            try await requestToken(["grant_type": "authorization_code", "code": code, "redirect_uri": Self.redirectURI, "code_verifier": verifier],
                                   isSigningIn: true)
            isExpired = false
        } catch .signInExpired {
            isExpired = true
        }
        if isExpired { throw .refused }
    }

    func signOut() throws(CalendarError) {
        signInCount += 1
        accessToken = nil
        do { try secret.delete() } catch { throw .notStored }
    }

    // MARK: Reading

    func events(in period: DateInterval) async throws(CalendarError) -> [CalendarEvent] {
        var view = URLComponents(string: "https://graph.microsoft.com/v1.0/me/calendarView")!
        view.queryItems = [
            "startDateTime": period.start.formatted(.iso8601), "endDateTime": period.end.formatted(.iso8601), "$top": "500",
            "$select": "id,subject,start,end,isAllDay,isCancelled,responseStatus,seriesMasterId",
        ].map(URLQueryItem.init)
        var events: [CalendarEvent] = [], next = view.url
        while let url = next {
            // The access token must not go anywhere else.
            guard url.scheme == "https", url.host() == "graph.microsoft.com" else { throw .unreachable }
            let page: EventPage
            do {
                page = try JSONDecoder().decode(EventPage.self, from: try await read(url))
            } catch let error as CalendarError {
                throw error
            } catch {
                NSLog("Timetrack: cannot understand Microsoft's answer: \(error)")
                throw .unreachable
            }
            events += page.value.compactMap(\.event)
            next = page.nextLink
        }
        return events
    }

    private func read(_ url: URL) async throws(CalendarError) -> Data {
        for isLastAttempt in [false, true] {
            var request = URLRequest(url: url)
            request.httpMethod = "GET"
            request.setValue("Bearer \(try await validAccessToken())", forHTTPHeaderField: "Authorization")
            // Ids that stay when the user moves an event to another folder, since the app remembers them.
            request.setValue(#"IdType="ImmutableId", outlook.timezone="UTC""#, forHTTPHeaderField: "Prefer")
            let (data, status) = try await answer(to: request)
            switch status {
            case 200: return data
            case 401 where !isLastAttempt: accessToken = nil
            case 401: throw .signInExpired
            case 408, 429, 500...: throw .unreachable
            default:
                NSLog("Timetrack: Microsoft Graph refused with status \(status)")
                throw .refused
            }
        }
        throw .signInExpired
    }

    private func validAccessToken() async throws(CalendarError) -> String {
        if let accessToken, accessToken.expiresAt > .now { return accessToken.value }
        let signIn = signInCount
        guard let refreshToken = await secret.load() else { throw .signInExpired }
        guard signIn == signInCount else { throw .unreachable }
        return try await requestToken(["grant_type": "refresh_token", "refresh_token": refreshToken], isSigningIn: false)
    }

    /// Returns the access token and keeps the refresh token.
    @discardableResult
    private func requestToken(_ parameters: [String: String], isSigningIn: Bool) async throws(CalendarError) -> String {
        let signIn = signInCount
        var request = URLRequest(url: URL(string: Self.signInServer + "token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let form = parameters.merging(["client_id": clientID, "scope": Self.scope]) { $1 }
        request.httpBody = Data(form.map { "\($0)=\(Self.formEncoded($1))" }.joined(separator: "&").utf8)
        let (data, status) = try await answer(to: request)
        guard signIn == signInCount else { throw .unreachable }
        guard status == 200, let token = try? JSONDecoder().decode(Token.self, from: data) else {
            guard (400..<500).contains(status), status != 429, let failure = try? JSONDecoder().decode(TokenFailure.self, from: data) else { throw .unreachable }
            throw Self.tokenError(failure.error, description: failure.error_description)
        }
        if let refreshToken = token.refresh_token {
            do {
                try await secret.save(refreshToken)
            } catch {
                NSLog("Timetrack: cannot store the calendar's sign-in: \(error)")
                // Later on, the one stored before usually stays valid.
                if isSigningIn { throw .notStored }
            }
        }
        guard signIn == signInCount else {
            // The user disconnected while it was stored.
            try? secret.delete()
            throw .unreachable
        }
        // A minute less, so that it does not expire on the way.
        accessToken = (token.access_token, Date.now.addingTimeInterval(Double(token.expires_in) - 60))
        return token.access_token
    }

    private func answer(to request: URLRequest) async throws(CalendarError) -> (Data, status: Int) {
        do {
            let (data, response) = try await send(request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch {
            throw .unreachable
        }
    }

    // MARK: Failures

    // Microsoft documents its numbers (AADSTS…) as subject to change. They only make the explanation more precise; without
    // them, the codes of OAuth still give a fitting one.

    private static func signInError(_ error: String, description: String?) -> CalendarError {
        logFailure(error, description)
        if needsAdministrator(description) { return .needsAdministrator }
        return switch error {
        case "access_denied": .cancelled
        case "server_error", "temporarily_unavailable": .unreachable
        default: .refused
        }
    }

    private static func tokenError(_ error: String, description: String?) -> CalendarError {
        logFailure(error, description)
        if needsAdministrator(description) { return .needsAdministrator }
        return switch error {
        case "invalid_grant", "interaction_required", "consent_required", "login_required": .signInExpired
        case "temporarily_unavailable": .unreachable
        default: .refused
        }
    }

    private static func needsAdministrator(_ description: String?) -> Bool {
        ["AADSTS90094", "AADSTS90095"].contains { description?.contains($0) == true }
    }

    /// Without the description, which may name the user; its number helps to look the reason up.
    private static func logFailure(_ error: String, _ description: String?) {
        let number = description?.firstMatch(of: /AADSTS\d+/).map { " (\($0.output))" } ?? ""
        NSLog("Timetrack: Microsoft refused the sign-in: \(error)\(number)")
    }

    // MARK: Encoding

    private static func randomText() -> String {
        base64URL(SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) })
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString().replacing("+", with: "-").replacing("/", with: "_").replacing("=", with: "")
    }

    private static func formEncoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: CharacterSet(charactersIn: "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-._~")) ?? ""
    }
}

// MARK: Microsoft's answers

private struct Token: Decodable {
    let access_token: String
    let refresh_token: String?
    let expires_in: Int
}

private struct TokenFailure: Decodable {
    let error: String
    let error_description: String?
}

private struct EventPage: Decodable {
    let value: [GraphEvent]
    let nextLink: URL?

    private enum CodingKeys: String, CodingKey {
        case value, nextLink = "@odata.nextLink"
    }
}

private struct GraphEvent: Decodable {
    struct Moment: Decodable {
        /// "2026-12-21T09:00:00.0000000", in UTC as asked for.
        let dateTime: String

        var date: Date? { try? Date(String(dateTime.prefix(19)) + "Z", strategy: .iso8601) }
    }

    struct ResponseStatus: Decodable { let response: String? }

    let id: String
    let subject: String?
    let start: Moment
    let end: Moment
    let isAllDay: Bool?
    let isCancelled: Bool?
    let responseStatus: ResponseStatus?
    let seriesMasterId: String?

    var event: CalendarEvent? {
        guard let start = start.date, let end = end.date else { return nil }
        // Single spaces, as the Input Line reads descriptions.
        let title = (subject ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var event = CalendarEvent(id: id, title: title.isEmpty ? String(localized: "Untitled event", comment: "A calendar event without a title") : title,
                                  start: start, end: end, seriesID: seriesMasterId)
        event.isAllDay = isAllDay == true
        event.isCancelled = isCancelled == true
        event.isDeclined = responseStatus?.response == "declined"
        return event
    }
}
