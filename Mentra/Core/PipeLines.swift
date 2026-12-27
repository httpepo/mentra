import Foundation

extension FileHandle {
    func lines() -> AsyncStream<Data> {
        let (lines, continuation) = AsyncStream.makeStream(of: Data.self)
        var pending = Data()
        readabilityHandler = { handle in
            let chunk = handle.availableData
            guard !chunk.isEmpty else {
                handle.readabilityHandler = nil
                if !pending.isEmpty { continuation.yield(pending) }
                continuation.finish()
                return
            }
            pending.append(chunk)
            var start = pending.startIndex
            while let newline = pending[start...].firstIndex(of: UInt8(ascii: "\n")) {
                continuation.yield(Data(pending[start..<newline]))
                start = pending.index(after: newline)
            }
            pending.removeSubrange(pending.startIndex..<start)
        }
        continuation.onTermination = { [weak self] _ in self?.readabilityHandler = nil }
        return lines
    }
}
