import CryptoKit
import Foundation

struct VaultKey: Sendable {
    var load: @Sendable () throws -> Data?
    var save: @Sendable (Data) throws -> Void
    var delete: @Sendable () -> Void
}

actor ClipVault {
    private static let index = "index"

    private let folder: URL
    private let keychain: VaultKey
    private let queue = DispatchSerialQueue(label: "app.mentra.clipboard.vault", qos: .utility)
    private var key: SymmetricKey?
    private var unsaved: [Clip.ID: ClipContents] = [:]
    private(set) var isLocked = false

    init(folder: URL, key: VaultKey) {
        self.folder = folder
        keychain = key
    }

    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    func open() -> ClipHistory {
        guard FileManager.default.fileExists(atPath: file(Self.index).path) else { return ClipHistory() }
        do {
            guard let saved = try keychain.load() else { return ClipHistory() }
            key = SymmetricKey(data: saved)
            return try read(ClipHistory.self, from: Self.index)
        } catch {
            key = nil
            isLocked = true
            return ClipHistory()
        }
    }

    func store(_ contents: ClipContents, for id: Clip.ID) {
        do {
            try write(contents, to: id.uuidString, with: keyForWriting())
            unsaved[id] = nil
        } catch {
            unsaved[id] = contents
        }
    }

    func contents(of id: Clip.ID) -> ClipContents? {
        unsaved[id] ?? (try? read(ClipContents.self, from: id.uuidString))
    }

    func save(_ history: ClipHistory) {
        let kept = Set(history.clips.map(\.id))
        unsaved = unsaved.filter { kept.contains($0.key) }
        guard let key else { return }
        var saved = history
        for (id, contents) in unsaved {
            if (try? write(contents, to: id.uuidString, with: key)) != nil { unsaved[id] = nil } else { saved.remove(id) }
        }
        guard (try? write(saved, to: Self.index, with: key)) != nil else { return }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for name in names where name != Self.index && UUID(uuidString: name).map(kept.contains) != true {
            try? FileManager.default.removeItem(at: file(name))
        }
    }

    func deleteAll() {
        try? FileManager.default.removeItem(at: folder)
        keychain.delete()
        key = nil
        unsaved = [:]
        isLocked = false
    }

    private func keyForWriting() throws -> SymmetricKey {
        if let key { return key }
        guard !isLocked else { throw VaultError.locked }
        do {
            let saved = try keychain.load()
            let key = saved.map(SymmetricKey.init(data:)) ?? SymmetricKey(size: .bits256)
            if saved == nil { try keychain.save(key.withUnsafeBytes { Data($0) }) }
            self.key = key
            return key
        } catch {
            isLocked = true
            throw error
        }
    }

    private func write(_ value: some Encodable, to name: String, with key: SymmetricKey) throws {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        let sealed = try AES.GCM.seal(encoder.encode(value), using: key, authenticating: Data(name.utf8))
        guard let bytes = sealed.combined else { throw VaultError.unsealable }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try bytes.write(to: file(name), options: .atomic)
    }

    private func read<Value: Decodable>(_ type: Value.Type, from name: String) throws -> Value {
        guard let key else { throw VaultError.locked }
        let sealed = try AES.GCM.SealedBox(combined: Data(contentsOf: file(name)))
        return try PropertyListDecoder().decode(type, from: AES.GCM.open(sealed, using: key, authenticating: Data(name.utf8)))
    }

    private func file(_ name: String) -> URL { folder.appendingPathComponent(name) }
}

private enum VaultError: Error {
    case locked, unsealable
}
