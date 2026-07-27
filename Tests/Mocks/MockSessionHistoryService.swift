import Foundation

final class MockSessionHistoryService: SessionHistoryServiceProtocol, @unchecked Sendable {
    var _buckets: [HistoryBucket] = []
    var _previousActive: Int = 0
    var lastScope: HistoryScope?
    var loadCallCount = 0

    func loadHistory(range: HistoryRange, scope: HistoryScope) async throws -> [HistoryBucket] {
        loadCallCount += 1
        lastScope = scope
        return _buckets
    }

    func loadPreviousPeriodActiveTokens(range: HistoryRange, scope: HistoryScope) async throws -> Int {
        _previousActive
    }
}
