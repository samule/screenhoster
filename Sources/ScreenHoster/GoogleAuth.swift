import AppKit
import CryptoKit
import Foundation

enum AuthError: LocalizedError {
    case missingClient
    case notSignedIn
    case timedOut
    case stateMismatch
    case denied(String)
    case tokenRequest(String)

    var errorDescription: String? {
        switch self {
        case .missingClient: return "Faltan las credenciales de Google (Client ID y secret)."
        case .notSignedIn: return "No hay sesión de Google. Iniciá sesión desde el menú."
        case .timedOut: return "Se agotó el tiempo para autorizar en el navegador."
        case .stateMismatch: return "La respuesta de Google no coincide con el pedido. Probá de nuevo."
        case .denied(let reason): return "Google no autorizó el acceso (\(reason))."
        case .tokenRequest(let detail): return "Error al pedir el token a Google: \(detail)"
        }
    }
}

/// OAuth 2.0 para apps de escritorio: redirección a 127.0.0.1 + PKCE.
/// Pide solamente el permiso `drive.file`: la app puede ver y modificar
/// únicamente los archivos y carpetas que ella misma crea.
actor GoogleAuth {
    static let scope = "https://www.googleapis.com/auth/drive.file"

    private var accessToken: String?
    private var expiry = Date.distantPast

    nonisolated var isSignedIn: Bool { Keychain.get("refresh_token") != nil }

    func signIn() async throws {
        guard let client = OAuthClient.load() else { throw AuthError.missingClient }

        let server = try LoopbackServer()
        defer { server.stop() }
        let port = try await server.start()
        let redirectURI = "http://127.0.0.1:\(port)"

        let verifier = Self.randomString(bytes: 48)
        let challenge = Self.base64URL(Data(SHA256.hash(data: Data(verifier.utf8))))
        let state = Self.randomString(bytes: 16)

        var auth = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        auth.queryItems = [
            .init(name: "client_id", value: client.id),
            .init(name: "redirect_uri", value: redirectURI),
            .init(name: "response_type", value: "code"),
            .init(name: "scope", value: Self.scope),
            .init(name: "code_challenge", value: challenge),
            .init(name: "code_challenge_method", value: "S256"),
            .init(name: "state", value: state),
            .init(name: "access_type", value: "offline"),
            .init(name: "prompt", value: "consent"),
        ]
        let authURL = auth.url!
        await MainActor.run { _ = NSWorkspace.shared.open(authURL) }

        let callback = try await server.waitForCallback()
        let items = callback.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }

        if let error = value("error") { throw AuthError.denied(error) }
        guard value("state") == state else { throw AuthError.stateMismatch }
        guard let code = value("code") else { throw AuthError.denied("sin código") }

        let token = try await tokenRequest([
            "code": code,
            "client_id": client.id,
            "client_secret": client.secret,
            "redirect_uri": redirectURI,
            "grant_type": "authorization_code",
            "code_verifier": verifier,
        ])
        guard let refresh = token.refresh_token else {
            throw AuthError.tokenRequest("Google no devolvió un refresh token.")
        }
        Keychain.set(refresh, for: "refresh_token")
        store(token)
    }

    /// Devuelve un access token vigente, renovándolo si hace falta.
    func validAccessToken(forceRefresh: Bool = false) async throws -> String {
        if !forceRefresh, let accessToken, expiry > Date().addingTimeInterval(60) {
            return accessToken
        }
        guard let client = OAuthClient.load() else { throw AuthError.missingClient }
        guard let refresh = Keychain.get("refresh_token") else { throw AuthError.notSignedIn }
        do {
            let token = try await tokenRequest([
                "client_id": client.id,
                "client_secret": client.secret,
                "refresh_token": refresh,
                "grant_type": "refresh_token",
            ])
            store(token)
            return token.access_token
        } catch AuthError.tokenRequest(let detail) where detail.contains("invalid_grant") {
            // El permiso fue revocado o venció: hay que volver a iniciar sesión.
            Keychain.set(nil, for: "refresh_token")
            accessToken = nil
            throw AuthError.notSignedIn
        }
    }

    func signOut() async {
        if let refresh = Keychain.get("refresh_token") {
            var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/revoke")!)
            request.httpMethod = "POST"
            request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            request.httpBody = Data(Self.formEncode(["token": refresh]).utf8)
            _ = try? await URLSession.shared.data(for: request)
        }
        Keychain.set(nil, for: "refresh_token")
        accessToken = nil
        expiry = .distantPast
    }

    // MARK: - Helpers

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: Double
        let refresh_token: String?
    }

    private func store(_ token: TokenResponse) {
        accessToken = token.access_token
        expiry = Date().addingTimeInterval(token.expires_in)
    }

    private func tokenRequest(_ params: [String: String]) async throws -> TokenResponse {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(Self.formEncode(params).utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw AuthError.tokenRequest(String(data: data, encoding: .utf8) ?? "HTTP \(status)")
        }
        return try JSONDecoder().decode(TokenResponse.self, from: data)
    }

    static func formEncode(_ params: [String: String]) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return params.map { key, value in
            let k = key.addingPercentEncoding(withAllowedCharacters: allowed) ?? key
            let v = value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
            return "\(k)=\(v)"
        }.joined(separator: "&")
    }

    private static func randomString(bytes count: Int) -> String {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return base64URL(Data(bytes))
    }

    private static func base64URL(_ data: Data) -> String {
        data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}
