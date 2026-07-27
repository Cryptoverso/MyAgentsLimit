import Foundation
import os.log

private let logger = Logger(subsystem: "com.cryptoverso.myagentslimit", category: "KimiAPIClient")

/// Kimi Code quota client.
///
/// Calls `GET https://api.kimi.com/coding/v1/usages` (verified live) and
/// adapts the payload into the shared `UsageResponse` model:
/// - `limits[]` entry with a 300-minute window -> `fiveHour` (the 5h session).
/// - top-level `usage` (the overall rolling quota) -> `sevenDay`.
///
/// Kimi encodes quota numbers as strings (`"limit": "100"`), so decoding goes
/// through `FlexDouble` which accepts both strings and numbers. Every field
/// is optional: the endpoint is undocumented and a shape change should
/// degrade to "no data" rather than break the decode.
final class KimiAPIClient: KimiAPIClientProtocol, @unchecked Sendable {
    private let usageURL = URL(string: "https://api.kimi.com/coding/v1/usages")!
    private let userAgent = "kimi-code/1.0"

    private(set) var lastMembershipLevel: String?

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

    func fetchUsage(accessToken: String, proxyConfig: ProxyConfig?) async throws -> UsageResponse {
        var request = URLRequest(url: usageURL)
        request.httpMethod = "GET"
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")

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
            let decoded = try JSONDecoder().decode(KimiUsageResponse.self, from: data)
            lastMembershipLevel = decoded.user?.membership?.level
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

/// A quota number the API may send as a string (`"100"`) or as a number.
struct FlexDouble: Codable, Equatable, Sendable {
    let value: Double?

    init(_ value: Double?) { self.value = value }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let number = try? container.decode(Double.self) {
            value = number
        } else if let string = try? container.decode(String.self) {
            value = Double(string)
        } else {
            value = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(value)
    }
}

/// Tolerant model of the `coding/v1/usages` payload (shape verified live).
struct KimiUsageResponse: Codable {
    let user: User?
    let usage: Quota?
    let limits: [WindowedLimit]?

    struct User: Codable {
        let userId: String?
        let membership: Membership?

        struct Membership: Codable {
            /// e.g. "LEVEL_BASIC".
            let level: String?
        }
    }

    struct Quota: Codable {
        let limit: FlexDouble?
        let used: FlexDouble?
        let remaining: FlexDouble?
        let resetTime: String?

        var bucket: UsageBucket? {
            // `used` is omitted on untouched windows (observed live: a fresh
            // quota returns only limit/remaining/resetTime) - derive it from
            // `limit - remaining` before giving up.
            let usedValue = used?.value
                ?? (limit?.value).flatMap { l in (remaining?.value).map { l - $0 } }
            guard let usedValue else { return nil }
            let total = limit?.value ?? 0
            let utilization = total > 0 ? (usedValue / total) * 100 : 0
            return UsageBucket(
                utilization: utilization,
                resetsAt: resetTime.map(AgentUsageTime.normalizedISO)
            )
        }
    }

    struct WindowedLimit: Codable {
        let window: Window?
        let detail: Quota?

        struct Window: Codable {
            /// e.g. 300 (with `timeUnit == "TIME_UNIT_MINUTE"` = the 5h window).
            let duration: TimeInterval?
            let timeUnit: String?
        }

        /// Seconds this window covers, when declarable.
        var windowSeconds: TimeInterval? {
            guard let duration = window?.duration else { return nil }
            switch window?.timeUnit {
            case "TIME_UNIT_MINUTE": return duration * 60
            case "TIME_UNIT_HOUR": return duration * 3600
            case "TIME_UNIT_DAY": return duration * 86_400
            default: return nil
            }
        }
    }

    func toUsageResponse() -> UsageResponse {
        // The 5h session window is the 300-minute entry; fall back to the
        // shortest declared window if the shape ever changes.
        let sessionWindow = limits?
            .filter { $0.windowSeconds != nil }
            .sorted { ($0.windowSeconds ?? .greatestFiniteMagnitude) < ($1.windowSeconds ?? .greatestFiniteMagnitude) }
            .first
        return UsageResponse(
            fiveHour: sessionWindow?.detail?.bucket,
            sevenDay: usage?.bucket
        )
    }
}
