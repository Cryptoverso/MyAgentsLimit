import Foundation

/// Streams a JSONL log in fixed-size chunks and hands over only the lines that
/// contain one of the given markers.
///
/// Agent session logs grow past 1 GB, so they must never be loaded whole:
/// `String(contentsOf:)` on them took the app to 6.6 GB. Memory here is bounded
/// by `chunkSize` + `maxLineBytes`, whatever the file size.
enum JSONLLineReader {
    static let chunkSize = 256 * 1024

    /// Longer lines are skipped. Usage events stay under ~100 KB; only tool
    /// output (pasted images, file dumps) gets this big.
    static let maxLineBytes = 4 * 1024 * 1024

    /// Reads from `offset` to the end of the file and returns the offset to
    /// resume from. An unterminated last line is delivered only when it is
    /// already valid JSON; otherwise the returned offset points at its start,
    /// so a line caught mid-write is read again on the next call.
    ///
    /// Returns nil when the file can't be opened or read.
    static func read(
        _ url: URL,
        from offset: UInt64 = 0,
        matching markers: [String],
        shouldStop: () -> Bool = { false },
        onLine: (Data) -> Void
    ) -> UInt64? {
        let fd = open(url.path, O_RDONLY)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        // Keep a multi-GB scan from evicting everyone else's file cache.
        _ = fcntl(fd, F_NOCACHE, 1)
        guard lseek(fd, off_t(offset), SEEK_SET) >= 0 else { return nil }

        let needles = markers.map { Array($0.utf8) }
        let chunk = UnsafeMutableRawPointer.allocate(byteCount: chunkSize, alignment: 16)
        defer { chunk.deallocate() }

        var pending: [UInt8] = []      // line that started in an earlier chunk
        var skippingLine = false       // inside a line longer than maxLineBytes
        var lineStart = offset
        var position = offset

        func deliver(_ bytes: UnsafeRawBufferPointer) {
            guard let base = bytes.baseAddress, !bytes.isEmpty,
                  needles.contains(where: { memmem(base, bytes.count, $0, $0.count) != nil })
            else { return }
            autoreleasepool { onLine(Data(bytes: base, count: bytes.count)) }
        }

        while !shouldStop() {
            let count = Darwin.read(fd, chunk, chunkSize)
            if count < 0 {
                if errno == EINTR { continue }
                return nil
            }
            if count == 0 { break }

            var cursor = 0
            while cursor < count {
                let start = chunk + cursor
                guard let newline = memchr(start, 0x0A, count - cursor) else {
                    let tail = count - cursor
                    if skippingLine || pending.count + tail > maxLineBytes {
                        skippingLine = true
                        pending.removeAll(keepingCapacity: false)
                    } else {
                        pending.append(contentsOf: UnsafeRawBufferPointer(start: start, count: tail))
                    }
                    break
                }

                let length = UnsafeRawPointer(newline) - UnsafeRawPointer(start)
                let segment = UnsafeRawBufferPointer(start: start, count: length)
                if skippingLine {
                    skippingLine = false
                } else if pending.isEmpty {
                    deliver(segment)
                } else if pending.count + length > maxLineBytes {
                    pending.removeAll(keepingCapacity: false)
                } else {
                    pending.append(contentsOf: segment)
                    pending.withUnsafeBytes(deliver)
                    pending.removeAll(keepingCapacity: true)
                }
                cursor += length + 1
                lineStart = position + UInt64(cursor)
            }
            position += UInt64(count)
        }

        guard !pending.isEmpty else { return lineStart }
        let isComplete = autoreleasepool {
            (try? JSONSerialization.jsonObject(with: Data(pending))) != nil
        }
        guard isComplete else { return lineStart }
        pending.withUnsafeBytes(deliver)
        return position
    }
}
