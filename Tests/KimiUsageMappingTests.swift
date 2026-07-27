import Testing
import Foundation

@Suite("KimiUsageMapping")
struct KimiUsageMappingTests {

    /// Real payload shape captured from GET https://api.kimi.com/coding/v1/usages
    /// (2026-07-26). Numbers are strings; resetTime carries 6 fractional digits.
    private let livePayload = """
    {
      "user": {
        "userId": "d9el6et22qd2laiadlfg",
        "region": "REGION_OVERSEA",
        "membership": { "level": "LEVEL_BASIC" },
        "businessId": ""
      },
      "usage": { "limit": "100", "used": "24", "remaining": "76", "resetTime": "2026-08-01T23:52:42.423718Z" },
      "limits": [
        {
          "window": { "duration": 300, "timeUnit": "TIME_UNIT_MINUTE" },
          "detail": { "limit": "100", "used": "18", "remaining": "82", "resetTime": "2026-07-26T09:52:42.423718Z" }
        }
      ],
      "parallel": { "limit": "10" },
      "totalQuota": {},
      "authentication": { "method": "METHOD_ACCESS_TOKEN", "scope": "FEATURE_CODING" },
      "subType": "TYPE_PURCHASE",
      "domain": "DOMAIN_NEXUS"
    }
    """

    @Test("decodes the live payload shape")
    func decodes() throws {
        let decoded = try JSONDecoder().decode(KimiUsageResponse.self, from: Data(livePayload.utf8))
        #expect(decoded.user?.membership?.level == "LEVEL_BASIC")
        #expect(decoded.usage?.used?.value == 24)
        #expect(decoded.limits?.count == 1)
        #expect(decoded.limits?.first?.windowSeconds == 18_000.0)
    }

    @Test("maps 300-minute window to fiveHour and overall quota to sevenDay")
    func mapsToUsageResponse() throws {
        let decoded = try JSONDecoder().decode(KimiUsageResponse.self, from: Data(livePayload.utf8))
        let usage = decoded.toUsageResponse()

        #expect(usage.fiveHour?.utilization == 18)
        #expect(usage.sevenDay?.utilization == 24)
        // resetTime normalized to a format UsageBucket can parse
        #expect(usage.fiveHour?.resetsAtDate != nil)
        #expect(usage.sevenDay?.resetsAtDate != nil)
        // Claude-only buckets stay nil so views hide them
        #expect(usage.sevenDaySonnet == nil)
        #expect(usage.sevenDayOpus == nil)
        #expect(usage.extraUsage == nil)
    }

    @Test("numeric (non-string) quota values also decode")
    func flexDoubleNumeric() throws {
        let payload = #"{"usage":{"limit":50,"used":10,"remaining":40,"resetTime":"2026-08-01T00:00:00Z"}}"#
        let decoded = try JSONDecoder().decode(KimiUsageResponse.self, from: Data(payload.utf8))
        let usage = decoded.toUsageResponse()
        #expect(usage.sevenDay?.utilization == 20)
    }

    @Test("missing windows degrade to nil buckets instead of failing")
    func tolerantDecode() throws {
        let decoded = try JSONDecoder().decode(KimiUsageResponse.self, from: Data(#"{}"#.utf8))
        let usage = decoded.toUsageResponse()
        #expect(usage.fiveHour == nil)
        #expect(usage.sevenDay == nil)
    }

    @Test("omitted `used` on an untouched window derives 0% from limit - remaining")
    func omittedUsed() throws {
        // Observed live: a fresh quota returns no `used` key at all.
        let payload = """
        {"usage":{"limit":"100","remaining":"100","resetTime":"2026-08-02T20:50:35.408994Z"}}
        """
        let decoded = try JSONDecoder().decode(KimiUsageResponse.self, from: Data(payload.utf8))
        let usage = decoded.toUsageResponse()
        #expect(usage.sevenDay?.utilization == 0)
        #expect(usage.sevenDay?.resetsAtDate != nil)
    }
}
