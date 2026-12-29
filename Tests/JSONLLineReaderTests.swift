import Testing
import Foundation

@Suite("JSONLLineReader")
struct JSONLLineReaderTests {

    private func makeFile(_ content: String = "") throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("jsonl-reader-\(UUID().uuidString).jsonl")
        try content.write(to: url, atomically: true, encoding: .utf8)
        return url
    }

    private func append(_ content: String, to url: URL) throws {
        let handle = try FileHandle(forWritingTo: url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(content.utf8))
    }

    private func lines(_ url: URL, from offset: UInt64 = 0) -> (lines: [String], end: UInt64?) {
        var result: [String] = []
        let end = JSONLLineReader.read(url, from: offset, matching: ["hit"]) {
            result.append(String(decoding: $0, as: UTF8.self))
        }
        return (result, end)
    }

    @Test("delivers only matching lines, intact across chunk boundaries")
    func chunkBoundaries() throws {
        let filler = String(repeating: "x", count: JSONLLineReader.chunkSize - 20)
        let long = "{\"hit\":\"\(String(repeating: "é", count: JSONLLineReader.chunkSize))\"}"
        let url = try makeFile("{\"miss\":\"\(filler)\"}\n{\"hit\":1}\n\(long)\n\n{\"miss\":2}\n{\"hit\":3}\n")
        defer { try? FileManager.default.removeItem(at: url) }

        #expect(lines(url).lines == ["{\"hit\":1}", long, "{\"hit\":3}"])
    }

    @Test("resumes from the returned offset and re-reads a line caught mid-write")
    func resume() throws {
        let url = try makeFile("{\"hit\":1}\n{\"hit\":")
        defer { try? FileManager.default.removeItem(at: url) }

        let first = lines(url)
        #expect(first.lines == ["{\"hit\":1}"])

        try append("2}\n{\"hit\":3}", to: url)
        let second = lines(url, from: try #require(first.end))
        #expect(second.lines == ["{\"hit\":2}", "{\"hit\":3}"])

        try append("\n{\"hit\":4}\n", to: url)
        #expect(lines(url, from: try #require(second.end)).lines == ["{\"hit\":4}"])
    }

    @Test("skips a line above the size cap and keeps going")
    func oversizedLine() throws {
        let huge = String(repeating: "x", count: JSONLLineReader.maxLineBytes + 1)
        let url = try makeFile("{\"hit\":\"\(huge)\"}\n{\"hit\":1}\n")
        defer { try? FileManager.default.removeItem(at: url) }

        // Compare sizes, not contents: a failure must not print 4 MB.
        #expect(lines(url).lines.map(\.utf8.count) == [9])
    }

    @Test("a missing file returns nil")
    func missingFile() {
        #expect(lines(URL(fileURLWithPath: "/nonexistent/file.jsonl")).end == nil)
    }

    @Test("memory stays flat on a file far larger than the chunk")
    func flatMemory() throws {
        let url = try makeFile()
        defer { try? FileManager.default.removeItem(at: url) }
        let handle = try FileHandle(forWritingTo: url)
        let block = Data(("{\"hit\":\"" + String(repeating: "x", count: 1_000_000) + "\"}\n").utf8)
        for _ in 0..<200 { try handle.write(contentsOf: block) }
        try handle.close()

        let baseline = try #require(MemoryGuard.currentFootprint())
        var peak = baseline
        var count = 0
        _ = JSONLLineReader.read(url, matching: ["hit"]) { _ in
            count += 1
            peak = max(peak, MemoryGuard.currentFootprint() ?? 0)
        }
        #expect(count == 200)
        #expect(peak - baseline < 60 * 1024 * 1024, "grew \((peak - baseline) / 1_048_576) MB on a 200 MB file")
    }
}

@Suite("MemoryGuard")
struct MemoryGuardTests {

    @Test("fires only above the ceiling", arguments: [(UInt64(99), false), (100, false), (101, true)])
    func ceiling(footprint: UInt64, shouldFire: Bool) {
        var fired: UInt64?
        MemoryGuard(limit: 100, footprint: { footprint }, onExceeded: { fired = $0 }).check()
        #expect((fired != nil) == shouldFire)
    }

    @Test("does not fire when returning free pages brings it back under")
    func recoversAfterRelief() {
        var readings: [UInt64] = [150, 80]
        var fired = false
        MemoryGuard(limit: 100, footprint: { readings.removeFirst() }, onExceeded: { _ in fired = true }).check()
        #expect(!fired)
    }

    @Test("reads the real footprint of the process")
    func realFootprint() throws {
        #expect(try #require(MemoryGuard.currentFootprint()) > 1_048_576)
    }
}
