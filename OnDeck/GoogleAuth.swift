//
//  GoogleAuth.swift
//  On Deck
//
//  Google sign-in for a native desktop app, with no third-party SDK:
//
//    1. Start a one-shot HTTP listener on 127.0.0.1 at a random free port.
//    2. Open Google's consent page in the default browser, with a PKCE challenge and a
//       random `state` value.
//    3. Google redirects the browser back to the loopback listener with an auth code.
//    4. Exchange the code (plus the PKCE verifier) for an access token and a refresh token.
//    5. Store the refresh token in the Keychain; keep the access token in memory and
//       refresh it silently when it is about to expire.
//
//  Scopes are read-only: calendar events and the calendar list, plus `email` so the menu
//  can show which account is connected.
//

import AppKit
import CryptoKit
import Foundation
import Network
import Security

/// Everything that can go wrong while signing in or refreshing a token, worded for the menu.
enum AuthError: LocalizedError {
    case notConfigured
    case notSignedIn
    case revoked
    case stateMismatch
    case denied(String)
    case timedOut
    case cancelled
    case tokenExchange(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: return "Add your Google client ID and secret in Config.swift, then rebuild."
        case .notSignedIn: return "Not signed in to Google."
        case .revoked: return "Google sign-in expired or was revoked. Please sign in again."
        case .stateMismatch: return "Sign-in response didn't match. Please try again."
        case .denied(let reason): return "Google sign-in was not completed (\(reason))."
        case .timedOut: return "Sign-in timed out. Please try again."
        case .cancelled: return "Sign-in cancelled."
        case .tokenExchange(let reason): return "Google sign-in failed: \(reason)"
        }
    }
}

/// The JSON body of Google's token endpoint (success and error fields share one shape).
private struct TokenResponse: Decodable {
    let access_token: String?
    let expires_in: Double?
    let refresh_token: String?
    let id_token: String?
    let error: String?
    let error_description: String?
}

/// Google OAuth for a native desktop app: opens the default browser, receives the
/// redirect on a one-shot loopback server (http://127.0.0.1:<random port>), uses PKCE,
/// and keeps the refresh token in the Keychain.
@MainActor
final class GoogleAuth: ObservableObject {
    @Published private(set) var isSignedIn = false
    @Published private(set) var email: String?
    @Published private(set) var isSigningIn = false

    private var accessToken: String?
    private var accessTokenExpiry = Date.distantPast
    private var server: LoopbackServer?

    private static let refreshAccount = "refresh_token"
    private static let scopes = [
        "openid",
        "email",
        "https://www.googleapis.com/auth/calendar.events.readonly",
        "https://www.googleapis.com/auth/calendar.calendarlist.readonly",
    ]

    /// Signed in means a refresh token exists in the Keychain. Nothing is fetched here.
    init() {
        isSignedIn = Keychain.get(Self.refreshAccount) != nil
        email = UserDefaults.standard.string(forKey: PrefKeys.googleEmail)
    }

    /// Runs the full browser sign-in flow described at the top of this file. Throws
    /// `AuthError.cancelled` if the user cancels from the menu.
    func signIn() async throws {
        guard Config.isConfigured else { throw AuthError.notConfigured }
        isSigningIn = true
        defer { isSigningIn = false }

        server?.cancel()
        let server = try LoopbackServer()
        self.server = server
        defer { self.server = nil }

        let port = try await server.start()
        let redirectURI = "http://127.0.0.1:\(port)"
        let verifier = PKCE.makeVerifier()
        let state = UUID().uuidString

        var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        comps.queryItems = [
            URLQueryItem(name: "client_id", value: Config.googleClientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "scope", value: Self.scopes.joined(separator: " ")),
            URLQueryItem(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "access_type", value: "offline"),
            URLQueryItem(name: "prompt", value: "consent"),
        ]
        NSWorkspace.shared.open(comps.url!)

        let params = try await server.waitForCallback()
        if let err = params["error"] { throw AuthError.denied(err) }
        guard params["state"] == state else { throw AuthError.stateMismatch }
        guard let code = params["code"], !code.isEmpty else { throw AuthError.denied("no code") }

        var form = [
            "code": code,
            "client_id": Config.googleClientID,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ]
        if !Config.googleClientSecret.isEmpty, !Config.googleClientSecret.hasPrefix("PASTE") {
            form["client_secret"] = Config.googleClientSecret
        }
        let token = try await Self.postToken(form)
        guard let access = token.access_token, let refresh = token.refresh_token else {
            throw AuthError.tokenExchange("Google did not return a refresh token")
        }
        Keychain.set(refresh, for: Self.refreshAccount)
        accessToken = access
        accessTokenExpiry = Date().addingTimeInterval(token.expires_in ?? 3000)
        email = token.id_token.flatMap(Self.emailFromIDToken)
        UserDefaults.standard.set(email, forKey: PrefKeys.googleEmail)
        isSignedIn = true
    }

    /// Abandons a sign-in that's waiting for the browser.
    func cancelSignIn() {
        server?.cancel()
        server = nil
    }

    /// A usable access token: the cached one if it has more than a minute left, otherwise
    /// a fresh one from the refresh token. Signs out if Google says the grant is revoked.
    func validAccessToken() async throws -> String {
        if let token = accessToken, accessTokenExpiry > Date().addingTimeInterval(60) {
            return token
        }
        guard let refresh = Keychain.get(Self.refreshAccount) else {
            isSignedIn = false
            throw AuthError.notSignedIn
        }
        var form = [
            "client_id": Config.googleClientID,
            "refresh_token": refresh,
            "grant_type": "refresh_token",
        ]
        if !Config.googleClientSecret.isEmpty, !Config.googleClientSecret.hasPrefix("PASTE") {
            form["client_secret"] = Config.googleClientSecret
        }
        do {
            let token = try await Self.postToken(form)
            guard let access = token.access_token else {
                throw AuthError.tokenExchange("no access token")
            }
            accessToken = access
            accessTokenExpiry = Date().addingTimeInterval(token.expires_in ?? 3000)
            return access
        } catch AuthError.revoked {
            signOut(revoke: false)
            throw AuthError.revoked
        }
    }

    /// Forgets the cached access token so the next call refreshes it (used after a 401).
    func invalidateAccessToken() {
        accessToken = nil
        accessTokenExpiry = .distantPast
    }

    /// Deletes the stored refresh token and, by default, asks Google to revoke it too.
    func signOut(revoke: Bool = true) {
        if revoke, let refresh = Keychain.get(Self.refreshAccount) {
            var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            req.httpMethod = "POST"
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            req.httpBody = Self.formEncode(["token": refresh])
            URLSession.shared.dataTask(with: req).resume()
        }
        Keychain.delete(Self.refreshAccount)
        invalidateAccessToken()
        email = nil
        UserDefaults.standard.removeObject(forKey: PrefKeys.googleEmail)
        isSignedIn = false
    }

    // MARK: - Helpers

    /// POSTs a form to Google's token endpoint. `invalid_grant` means the user revoked
    /// access (or a test-mode grant expired), which is surfaced as `AuthError.revoked`.
    private static func postToken(_ form: [String: String]) async throws -> TokenResponse {
        var req = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.httpBody = formEncode(form)
        let (data, _) = try await URLSession.shared.data(for: req)
        let decoded = try JSONDecoder().decode(TokenResponse.self, from: data)
        if let error = decoded.error {
            if error == "invalid_grant" { throw AuthError.revoked }
            throw AuthError.tokenExchange(decoded.error_description ?? error)
        }
        return decoded
    }

    /// `application/x-www-form-urlencoded` body using the RFC 3986 unreserved set.
    private static func formEncode(_ form: [String: String]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let body = form.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
        return Data(body.utf8)
    }

    /// Reads the `email` claim from the ID token's payload. No signature check is needed:
    /// the token came straight from Google over TLS and is only used as a display label.
    private static func emailFromIDToken(_ jwt: String) -> String? {
        let parts = jwt.split(separator: ".")
        guard parts.count >= 2 else { return nil }
        var b64 = String(parts[1])
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        while b64.count % 4 != 0 { b64 += "=" }
        guard let data = Data(base64Encoded: b64),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return json["email"] as? String
    }
}

/// Proof Key for Code Exchange (RFC 7636): proves the app that started sign-in is the
/// same one redeeming the code, so an intercepted redirect is useless.
enum PKCE {
    static func makeVerifier() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes).base64URL
    }

    static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8))).base64URL
    }
}

/// Base64url without padding, as PKCE and JWTs use.
extension Data {
    var base64URL: String {
        base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// A tiny one-shot HTTP server on 127.0.0.1 that catches Google's redirect.
final class LoopbackServer: @unchecked Sendable {
    private let listener: NWListener
    private let queue = DispatchQueue(label: "OnDeck.OAuthLoopback")
    private var callback: ((Result<[String: String], Error>) -> Void)?
    private var pending: Result<[String: String], Error>?
    private var finished = false

    init() throws {
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: .ipv4(.loopback), port: .any)
        listener = try NWListener(using: params)
    }

    /// Starts listening and returns the port the system picked.
    func start() async throws -> UInt16 {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<UInt16, Error>) in
            var resumed = false
            listener.stateUpdateHandler = { [weak self] state in
                guard let self else { return }
                switch state {
                case .ready:
                    if !resumed {
                        resumed = true
                        cont.resume(returning: self.listener.port?.rawValue ?? 0)
                    }
                case .failed(let error):
                    if !resumed {
                        resumed = true
                        cont.resume(throwing: error)
                    } else {
                        self.finish(.failure(error))
                    }
                default:
                    break
                }
            }
            listener.newConnectionHandler = { [weak self] connection in
                self?.handle(connection)
            }
            listener.start(queue: queue)
        }
    }

    /// Waits for Google's redirect and returns its query parameters (`code`, `state`, or
    /// `error`). Gives up after `timeout` seconds.
    func waitForCallback(timeout: TimeInterval = 300) async throws -> [String: String] {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<[String: String], Error>) in
            queue.async {
                if let pending = self.pending {
                    self.pending = nil
                    cont.resume(with: pending)
                    return
                }
                self.callback = { cont.resume(with: $0) }
                self.queue.asyncAfter(deadline: .now() + timeout) {
                    self.finish(.failure(AuthError.timedOut))
                }
            }
        }
    }

    /// Ends the wait with `AuthError.cancelled`.
    func cancel() {
        queue.async { self.finish(.failure(AuthError.cancelled)) }
    }

    /// Must be called on `queue`.
    private func finish(_ result: Result<[String: String], Error>) {
        guard !finished else { return }
        finished = true
        if let cb = callback {
            callback = nil
            cb(result)
        } else {
            pending = result
        }
        listener.cancel()
    }

    /// Parses the request line ("GET /?code=…&state=… HTTP/1.1"), shows a friendly page in
    /// the browser, and completes the wait. Requests without `code` or `error` (such as
    /// the browser asking for /favicon.ico) get a 404 and are ignored.
    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self else { return }
            let request = data.flatMap { String(data: $0, encoding: .utf8) } ?? ""
            let firstLine = request.components(separatedBy: "\r\n").first ?? ""
            let parts = firstLine.split(separator: " ")
            guard parts.count >= 2,
                  let comps = URLComponents(string: "http://127.0.0.1" + String(parts[1])),
                  let items = comps.queryItems,
                  items.contains(where: { $0.name == "code" || $0.name == "error" }) else {
                self.respond(connection, status: "404 Not Found", body: "")
                return
            }
            var params: [String: String] = [:]
            for item in items { params[item.name] = item.value ?? "" }
            let ok = params["error"] == nil
            self.respond(connection, status: "200 OK", body: Self.page(success: ok))
            self.finish(.success(params))
        }
    }

    private func respond(_ connection: NWConnection, status: String, body: String) {
        let bodyData = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        connection.send(content: Data(head.utf8) + bodyData, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    /// The small "you can close this tab" page the browser shows after the redirect.
    private static func page(success: Bool) -> String {
        let title = success ? "On Deck is connected" : "Sign-in not completed"
        let text = success ? "You can close this tab and go back to your Mac." : "Close this tab and try again from the menu bar."
        return """
        <!doctype html><html><head><meta charset="utf-8"><title>\(title)</title>
        <style>body{font-family:-apple-system,system-ui;display:flex;align-items:center;justify-content:center;height:100vh;margin:0;background:#f5f5f7;color:#1d1d1f}
        .card{background:#fff;padding:40px 48px;border-radius:24px;box-shadow:0 10px 40px rgba(0,0,0,.08);text-align:center}
        h1{font-size:22px;margin:0 0 8px}p{color:#6e6e73;margin:0}</style></head>
        <body><div class="card"><h1>\(title)</h1><p>\(text)</p></div></body></html>
        """
    }
}
