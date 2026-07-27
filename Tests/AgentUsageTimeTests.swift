import Testing
import Foundation

@Suite("AgentUsageTime")
struct AgentUsageTimeTests {

    @Test("isoString(fromEpochSeconds:) emits the plain ISO format")
    func epochConversion() {
        let iso = AgentUsageTime.isoString(fromEpochSeconds: 1785043200) // 2026-07-26T05:20:00Z
        #expect(iso == "2026-07-26T05:20:00Z")
    }

    @Test("normalizedISO keeps already-canonical timestamps")
    func canonicalPassthrough() {
        #expect(AgentUsageTime.normalizedISO("2026-08-01T23:52:42Z") == "2026-08-01T23:52:42Z")
    }

    @Test("normalizedISO trims 6-digit fractions (Kimi resetTime)")
    func longFraction() {
        #expect(AgentUsageTime.normalizedISO("2026-08-01T23:52:42.423718Z") == "2026-08-01T23:52:42Z")
    }

    @Test("normalizedISO output is parseable by UsageBucket.resetsAtDate")
    func parseableByUsageBucket() {
        let bucket = UsageBucket(
            utilization: 24,
            resetsAt: AgentUsageTime.normalizedISO("2026-08-01T23:52:42.423718Z")
        )
        #expect(bucket.resetsAtDate != nil)
    }

    @Test("unparseable input passes through unchanged")
    func passthrough() {
        #expect(AgentUsageTime.normalizedISO("not-a-date") == "not-a-date")
    }
}
