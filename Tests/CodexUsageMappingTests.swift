import Testing
import Foundation

@Suite("CodexUsageMapping")
struct CodexUsageMappingTests {

    /// Expected `wham/usage` shape (the endpoint the Codex CLI consumes).
    /// Field names follow the CLI's own usage module; decode is tolerant, so
    /// an unexpected payload degrades to nil buckets instead of failing.
    private let payload = """
    {
      "rate_limit": {
        "allowed": true,
        "limit_reached": false,
        "primary_window": {
          "used_percent": 12.5,
          "limit_window_seconds": 18000,
          "reset_after_seconds": 3600,
          "reset_at": 1785043200
        },
        "secondary_window": {
          "used_percent": 34,
          "limit_window_seconds": 604800,
          "reset_after_seconds": 345600,
          "reset_at": 1785398400
        }
      },
      "plan_type": "plus"
    }
    """

    @Test("maps primary window to fiveHour and secondary to sevenDay")
    func mapsToUsageResponse() throws {
        let decoded = try JSONDecoder().decode(CodexUsageResponse.self, from: Data(payload.utf8))
        #expect(decoded.planType == "plus")
        let usage = decoded.toUsageResponse()

        #expect(usage.fiveHour?.utilization == 12.5)
        #expect(usage.sevenDay?.utilization == 34)
        // reset_at epoch converted to a resetsAt UsageBucket can parse
        #expect(usage.fiveHour?.resetsAt == "2026-07-26T05:20:00Z")
        #expect(usage.fiveHour?.resetsAtDate != nil)
        #expect(usage.sevenDay?.resetsAtDate != nil)
        // Claude-only buckets stay nil so views hide them
        #expect(usage.sevenDaySonnet == nil)
        #expect(usage.extraUsage == nil)
    }

    @Test("reset_after_seconds is used when reset_at is absent")
    func resetAfterFallback() throws {
        let payload = """
        {"rate_limit":{"primary_window":{"used_percent":5,"reset_after_seconds":60}}}
        """
        let decoded = try JSONDecoder().decode(CodexUsageResponse.self, from: Data(payload.utf8))
        let bucket = decoded.toUsageResponse().fiveHour
        #expect(bucket?.utilization == 5)
        #expect(bucket?.resetsAtDate != nil)
    }

    @Test("missing windows degrade to nil buckets instead of failing")
    func tolerantDecode() throws {
        let decoded = try JSONDecoder().decode(CodexUsageResponse.self, from: Data(#"{}"#.utf8))
        let usage = decoded.toUsageResponse()
        #expect(usage.fiveHour == nil)
        #expect(usage.sevenDay == nil)
    }
}
