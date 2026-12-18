import Foundation

extension FileHandle {
    /// The newline-separated lines read from this handle, until end of file.
    ///
    /// Read child-process output through this instead of `FileHandle.bytes`. That API serves every handle
    /// in the app from one reader, so a quiet long-lived pipe read through it (the Now Playing bridge, the
    /// Focus log stream) holds up every other read. A readability handler reads each handle on its own.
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
