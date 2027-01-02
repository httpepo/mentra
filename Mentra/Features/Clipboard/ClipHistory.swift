import Foundation

struct ClipHistory: Codable, Equatable, Sendable {
    static let sizeLimit = 500_000_000

    private(set) var pinned: [Clip] = []
    private(set) var recent: [Clip] = []

    var clips: [Clip] { pinned + recent }

    subscript(id: Clip.ID) -> Clip? { clips.first { $0.id == id } }

    mutating func add(_ clip: Clip, limit: Int) -> Clip.ID {
        if let place = pinned.firstIndex(where: { $0.digest == clip.digest }) {
            pinned[place] = clip.replacing(pinned[place])
            return pinned[place].id
        }
        let older = recent.first { $0.digest == clip.digest }
        let clip = older.map(clip.replacing) ?? clip
        recent.removeAll { $0.id == clip.id }
        recent.insert(clip, at: 0)
        trim(to: limit)
        return clip.id
    }

    mutating func use(_ id: Clip.ID, at date: Date) {
        guard var clip = takeRecent(id) else { return }
        clip.copiedAt = date
        recent.insert(clip, at: 0)
    }

    mutating func pin(_ id: Clip.ID) {
        if let clip = takeRecent(id) { pinned.append(clip) }
    }

    mutating func unpin(_ id: Clip.ID) {
        guard let place = pinned.firstIndex(where: { $0.id == id }) else { return }
        recent.insert(pinned.remove(at: place), at: 0)
    }

    mutating func remove(_ id: Clip.ID) {
        pinned.removeAll { $0.id == id }
        forget(id)
    }

    mutating func forget(_ id: Clip.ID) {
        recent.removeAll { $0.id == id }
    }

    mutating func clearRecent() {
        recent = []
    }

    mutating func trim(to limit: Int) {
        var size = 0
        recent = Array(recent.prefix(limit).prefix { clip in
            size += clip.size
            return size <= Self.sizeLimit
        })
    }

    private mutating func takeRecent(_ id: Clip.ID) -> Clip? {
        recent.firstIndex { $0.id == id }.map { recent.remove(at: $0) }
    }
}
