import Foundation

/// Names one song in the playing app's queue: a MediaRemote content item identifier, or a Spotify track URI.
struct QueueItemID: Hashable {
    let raw: String
}

/// One song in the playing app's queue.
struct QueueItem: Equatable, Identifiable {
    let id: QueueItemID
    var title: String
    var artist: String
    var album: String
    /// Nil when the app does not know it.
    var duration: TimeInterval?
    var artwork: Artwork?
}

/// What the playing app lets Mentra do with its queue.
struct QueueAbilities: OptionSet {
    let rawValue: Int

    static let play = QueueAbilities(rawValue: 1 << 0)
    static let remove = QueueAbilities(rawValue: 1 << 1)
    static let reorder = QueueAbilities(rawValue: 1 << 2)

    /// Each ability with the name MentraBridge writes for it in `queueAbilities`.
    static let names: [(ability: QueueAbilities, name: String)] = [(.play, "play"), (.remove, "remove"), (.reorder, "reorder")]
}

/// A change to the playing app's queue, as a click or a drag in the island asks for it.
enum QueueCommand: Equatable {
    /// Plays the song now, skipping the songs before it in Up Next.
    case play(QueueItemID)
    case remove(QueueItemID)
    /// Puts the song right after `after`, or first in Up Next when `after` is nil.
    case move(QueueItemID, after: QueueItemID?)

    /// What the app must allow for the command to be sent.
    var ability: QueueAbilities {
        switch self {
        case .play: .play
        case .remove: .remove
        case .move: .reorder
        }
    }
}

/// The songs after the current one, in play order, and what can be done with them.
struct UpNext: Equatable {
    var items: [QueueItem]
    var abilities: QueueAbilities

    /// The command that puts the song at `index` in Up Next, counted from 0 in the order after the move. Nil when
    /// the song is missing or `index` is past the end. A drag in the queue and the `queue move` debug command both
    /// use it, so they send the same command.
    func move(_ id: QueueItemID, to index: Int) -> QueueCommand? {
        let others = items.filter { $0.id != id }
        guard others.count < items.count, (0...others.count).contains(index) else { return nil }
        return .move(id, after: index == 0 ? nil : others[index - 1].id)
    }

    /// The queue after `command`, applied locally so the island shows it before the app reports back.
    /// A command that names a song missing from the queue changes nothing.
    func applying(_ command: QueueCommand) -> UpNext {
        var next = self
        switch command {
        case .play(let id):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return self }
            next.items.removeFirst(index + 1)
        case .remove(let id):
            next.items.removeAll { $0.id == id }
        case .move(let id, let after):
            guard let index = items.firstIndex(where: { $0.id == id }) else { return self }
            let item = next.items.remove(at: index)
            var destination = 0
            if let after {
                guard let anchor = next.items.firstIndex(where: { $0.id == after }) else { return self }
                destination = anchor + 1
            }
            next.items.insert(item, at: destination)
        }
        return next
    }
}
