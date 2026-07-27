import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "KimiAuthService")

/// Resolves Kimi Code CLI credentials from
/// `~/.kimi-code/credentials/kimi-code.json`.
///
/// Kimi access tokens live only ~15 minutes (`expires_in: 900`), so refreshing
/// is the normal path, not an edge case. The refresh flow was verified live
/// against `https://auth.kimi.com/api/oauth/token` (form-encoded
/// `grant_type=refresh_token&client_id=…&refresh_token=…`, returns
/// `{access_token, refresh_token, token_type, expires_in, scope}` — note: no
/// `expires_at`, we compute it). Rotated tokens are persisted back
/// atomically, exactly like the CLI does, so the CLI keeps working with the
/// file we leave behind.
final class KimiAuthService: KimiAuthServiceProtocol, @unchecked Sendable {
    static let tokenEndpoint = URL(string: "https://auth.kimi.com/api/oauth/token")!
    /// Fallback OAuth client id, decoded from a live access token's
    /// `client_id` claim during reverse engineering. The claim of the stored
    /// token is preferred at runtime; this only covers unparsable tokens.
    static let fallbackClientID = "17e5f671-d194-4dfb-9706-5516cb48c098"

    private let credentialsPath: String

    init(homeDirectory: String? = nil) {
        let home: String
        if let homeDirectory {
            home = homeDirectory
        } else if let pw = getpwuid(getuid()) {
            home = String(cString: pw.pointee.pw_dir)
        } else {
            home = NSHomeDirectory()
        }
        self.credentialsPath = home + "/.kimi-code/credentials/kimi-code.json"
    }

    var isAvailable: Bool {
        FileManager.default.fileExists(atPath: credentialsPath)
    }

    func validAccessToken() async throws -> String {
        guard let file = readFile(),
              let accessToken = file["access_token"] as? String,
              let refreshToken = file["refresh_token"] as? String else {
            throw AgentAuthError.noCredentials
        }

        let expiresAt = (file["expires_at"] as? TimeInterval) ?? 0
        // 60s margin avoids firing a request with a token that expires
        // mid-flight (same rule as ClaudeCredentials.isExpired).
        if Date().addingTimeInterval(60).timeIntervalSince1970 < expiresAt {
            return accessToken
        }

        return try await refresh(file: file, accessToken: accessToken, refreshToken: refreshToken)
    }

    // MARK: - Private

    private func readFile() -> [String: Any]? {
        guard let data = FileManager.default.contents(atPath: credentialsPath) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    private func refresh(file: [String: Any], accessToken: String, refreshToken: String) async throws -> String {
        let clientID = JWTPayload.decode(accessToken)?["client_id"] as? String ?? Self.fallbackClientID

        var request = URLRequest(url: Self.tokenEndpoint)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        let body = [
            "grant_type=refresh_token",
            "client_id=\(clientID)",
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
                logger.error("Kimi refresh grant rejected (\(http.statusCode)) - sign in again in the Kimi CLI")
                throw AgentAuthError.sessionExpired
            }
            throw AgentAuthError.http(http.statusCode)
        }

        // The refresh response carries no `expires_at` — derive it from
        // `expires_in`. Unknown keys in the file are preserved.
        var updated = file
        updated["access_token"] = newAccess
        if let newRefresh = payload["refresh_token"] as? String { updated["refresh_token"] = newRefresh }
        if let tokenType = payload["token_type"] as? String { updated["token_type"] = tokenType }
        if let scope = payload["scope"] as? String { updated["scope"] = scope }
        if let expiresIn = payload["expires_in"] as? TimeInterval {
            updated["expires_in"] = expiresIn
            updated["expires_at"] = Date().addingTimeInterval(expiresIn).timeIntervalSince1970
        }
        if let serialized = try? JSONSerialization.data(withJSONObject: updated, options: [.prettyPrinted, .sortedKeys]) {
            try? serialized.write(to: URL(fileURLWithPath: credentialsPath), options: .atomic)
        }

        return newAccess
    }
}
