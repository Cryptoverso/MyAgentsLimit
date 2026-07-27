import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "CodexAuthService")

/// Resolves Codex CLI credentials from `~/.codex/auth.json` (ChatGPT OAuth).
///
/// The Codex CLI refreshes its short-lived access token itself while it runs,
/// but an idle CLI leaves an expired token on disk indefinitely. When the
/// stored token is expired we run the standard OAuth refresh against
/// `https://auth.openai.com/oauth/token` and persist the rotated tokens back
/// to `auth.json` (atomic write) — exactly what the CLI does, so the CLI
/// keeps working with the file we leave behind. Persisting is not optional:
/// OpenAI rotates refresh tokens, so dropping the new one would strand the
/// next refresh.
///
/// When the refresh grant itself is dead (`refresh_token_invalidated`,
/// observed live: "Your session has ended. Please log in again.") the account
/// surfaces as `AgentAuthError.sessionExpired` and the sync layer skips it —
/// the same "run the CLI once" pattern used for idle clausona profiles.
final class CodexAuthService: CodexAuthServiceProtocol, @unchecked Sendable {
    /// Public client id of the official Codex CLI (confirmed in the shipped
    /// binary). OAuth client ids are identifiers, not secrets.
    static let clientID = "app_EMoamEEZ73f0CkXaXp7hrann"
    static let tokenEndpoint = URL(string: "https://auth.openai.com/oauth/token")!

    private let authFilePath: String

    init(homeDirectory: String? = nil) {
        let home: String
        if let homeDirectory {
            home = homeDirectory
        } else if let pw = getpwuid(getuid()) {
            home = String(cString: pw.pointee.pw_dir)
        } else {
            home = NSHomeDirectory()
        }
        self.authFilePath = home + "/.codex/auth.json"
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: authFilePath)
    }

    func accountEmail() -> String? {
        guard let file = readFile(),
              let idToken = file.tokens["id_token"] as? String else { return nil }
        return JWTPayload.decode(idToken)?["email"] as? String
    }

    func validTokens() async throws -> CodexTokens {
        guard let file = readFile(),
              let accessToken = file.tokens["access_token"] as? String,
              let refreshToken = file.tokens["refresh_token"] as? String else {
            throw AgentAuthError.noCredentials
        }

        if !JWTPayload.isExpired(accessToken) {
            return makeTokens(file: file, accessToken: accessToken, refreshToken: refreshToken)
        }

        return try await refresh(file: file, refreshToken: refreshToken)
    }

    // MARK: - Private

    /// auth.json parsed loosely so unknown keys survive the write-back.
    private struct AuthFile {
        var root: [String: Any]
        var tokens: [String: Any]
    }

    private func readFile() -> AuthFile? {
        guard let data = FileManager.default.contents(atPath: authFilePath),
              let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let tokens = root["tokens"] as? [String: Any] else {
            return nil
        }
        return AuthFile(root: root, tokens: tokens)
    }

    private func makeTokens(file: AuthFile, accessToken: String, refreshToken: String) -> CodexTokens {
        let idToken = file.tokens["id_token"] as? String
        let claims = idToken.flatMap(JWTPayload.decode)
        let authClaims = claims?["https://api.openai.com/auth"] as? [String: Any]
        return CodexTokens(
            accessToken: accessToken,
            refreshToken: refreshToken,
            accountID: file.tokens["account_id"] as? String,
            email: claims?["email"] as? String,
            planType: authClaims?["chatgpt_plan_type"] as? String
        )
    }

    private func refresh(file: AuthFile, refreshToken: String) async throws -> CodexTokens {
        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "grant_type=refresh_token",
            "client_id=\(Self.clientID)",
            "refresh_token=\(refreshToken.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? refreshToken)",
        ].joined(separator: "&")
        request.httpBody = Data(body.utf8)

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw AgentAuthError.network(error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw AgentAuthError.network("invalid response")
        }
        guard http.statusCode == 200,
              let payload = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let newAccess = payload["access_token"] as? String else {
            if http.statusCode == 400 || http.statusCode == 401 {
                logger.error("Codex refresh grant rejected (\(http.statusCode)) - run `codex login` again")
                throw AgentAuthError.sessionExpired
            }
            throw AgentAuthError.http(http.statusCode)
        }

        // Rotate and persist. OpenAI may omit id_token/refresh_token when
        // they don't change - keep the stored ones in that case.
        var root = file.root
        var tokens = file.tokens
        tokens["access_token"] = newAccess
        if let newId = payload["id_token"] as? String { tokens["id_token"] = newId }
        if let newRefresh = payload["refresh_token"] as? String { tokens["refresh_token"] = newRefresh }
        root["tokens"] = tokens
        root["last_refresh"] = AgentUsageTime.isoString(fromEpochSeconds: Date().timeIntervalSince1970)
        if let serialized = try? JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys]) {
            try? serialized.write(to: URL(fileURLWithPath: authFilePath), options: .atomic)
        }

        return makeTokens(
            file: AuthFile(root: root, tokens: tokens),
            accessToken: newAccess,
            refreshToken: tokens["refresh_token"] as? String ?? refreshToken
        )
    }
}
