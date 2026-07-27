import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "CodexAPIClient")

/// Codex (ChatGPT) rate-limit usage client.
///
/// Calls `GET https://chatgpt.com/backend-api/wham/usage` — the endpoint the
/// Codex CLI itself uses — with the OAuth access token and the
/// `ChatGPT-Account-Id` header, then adapts the response into the shared
/// `UsageResponse` model: the primary rate window (5h) maps to `fiveHour`,
/// the secondary window (weekly) to `sevenDay`. Claude-only buckets stay nil
/// and the views already hide nil buckets, so the whole UI renders Codex
/// accounts unchanged.
///
/// The endpoint is undocumented; every field decodes optionally so a shape
/// change degrades to "no data" instead of a hard failure (same tolerance
/// rule as `UsageResponse.init(from:)`).
final class CodexAPIClient: CodexAPIClientProtocol, @unchecked Sendable {
    private let usageURL = URL(string: "https://chatgpt.com/backend-api/wham/usage")!
    private let userAgent = "codex_cli_rs/0.0.0"

    private func session(proxyConfig: ProxyConfig?) -> URLSession {
        guard let proxy = proxyConfig, proxy.isValidForUse else { return .shared }
        let c = URLSessionConfiguration.default
        c.connectionProxyDictionary = [
            kCFNetworkProxiesSOCKSEnable as String: true,
            kCFNetworkProxiesSOCKSProxy as String: proxy.host,
            kCFNetworkProxiesSOCKSPort as String: proxy.port,
        ]
        return URLSession(configuration: c)
    }

    func fetchUsage(accessToken: String, accountID: String?, proxyConfig: ProxyConfig?) async throws -> UsageResponse {
        var request = URLRequest(url: usageURL)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        if let accountID {
            request.setValue(accountID, forHTTPHeaderField: "ChatGPT-Account-Id")
        }

        let endpoint = usageURL.path
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session(proxyConfig: proxyConfig).data(for: request)
        } catch {
            throw APIError.networkError(endpoint: endpoint, underlying: error.localizedDescription)
        }
        guard let http = response as? HTTPURLResponse else {
            throw APIError.invalidResponse(endpoint: endpoint)
        }

        switch http.statusCode {
        case 200:
            let decoded = try JSONDecoder().decode(CodexUsageResponse.self, from: data)
            return decoded.toUsageResponse()
        case 401, 403:
            throw APIError.tokenExpired(endpoint: endpoint, statusCode: http.statusCode)
        case 429:
            let retryAfterRaw = http.value(forHTTPHeaderField: "Retry-After")
            throw APIError.rateLimited(retryAfter: retryAfterRaw.flatMap(TimeInterval.init), retryAfterRaw: retryAfterRaw, endpoint: endpoint)
        default:
            throw APIError.httpError(statusCode: http.statusCode, endpoint: endpoint)
        }
    }
}

// MARK: - Response model

/// Tolerant model of the `wham/usage` payload. Field names follow what the
/// Codex CLI consumes (`rate_limit.primary_window` / `secondary_window` with
/// `used_percent`, `limit_window_seconds`, `reset_after_seconds`, `reset_at`).
struct CodexUsageResponse: Codable {
    let rateLimit: RateLimit?
    let planType: String?

    enum CodingKeys: String, CodingKey {
        case rateLimit = "rate_limit"
        case planType = "plan_type"
    }

    struct RateLimit: Codable {
        let allowed: Bool?
        let limitReached: Bool?
        let primaryWindow: Window?
        let secondaryWindow: Window?

        enum CodingKeys: String, CodingKey {
            case allowed
            case limitReached = "limit_reached"
            case primaryWindow = "primary_window"
            case secondaryWindow = "secondary_window"
        }
    }

    struct Window: Codable {
        let usedPercent: Double?
        let limitWindowSeconds: TimeInterval?
        let resetAfterSeconds: TimeInterval?
        /// Absolute reset as epoch seconds.
        let resetAt: TimeInterval?

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case limitWindowSeconds = "limit_window_seconds"
            case resetAfterSeconds = "reset_after_seconds"
            case resetAt = "reset_at"
        }

        var bucket: UsageBucket? {
            guard let usedPercent else { return nil }
            let resetsAt: String?
            if let resetAt {
                resetsAt = AgentUsageTime.isoString(fromEpochSeconds: resetAt)
            } else if let resetAfterSeconds {
                resetsAt = AgentUsageTime.isoString(fromEpochSeconds: Date().addingTimeInterval(resetAfterSeconds).timeIntervalSince1970)
            } else {
                resetsAt = nil
            }
            return UsageBucket(utilization: usedPercent, resetsAt: resetsAt)
        }
    }

    func toUsageResponse() -> UsageResponse {
        UsageResponse(
            fiveHour: rateLimit?.primaryWindow?.bucket,
            sevenDay: rateLimit?.secondaryWindow?.bucket
        )
    }
}
