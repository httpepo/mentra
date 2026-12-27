import Foundation

struct QueueItemID: Hashable {
    let raw: String
}

struct QueueItem: Equatable, Identifiable {
    let id: QueueItemID
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?
    var artwork: Artwork?
}

struct QueueAbilities: OptionSet {
    let rawValue: Int

    static let play = QueueAbilities(rawValue: 1 << 0)
    static let remove = QueueAbilities(rawValue: 1 << 1)
    static let reorder = QueueAbilities(rawValue: 1 << 2)

    static let names: [(ability: QueueAbilities, name: String)] = [(.play, "play"), (.remove, "remove"), (.reorder, "reorder")]
}

enum QueueCommand: Equatable {
    case play(QueueItemID)
    case remove(QueueItemID)
    case move(QueueItemID, after: QueueItemID?)

    var ability: QueueAbilities {
        switch self {
        case .play: .play
        case .remove: .remove
        case .move: .reorder
        }
    }
}

struct UpNext: Equatable {
    var items: [QueueItem]
    var abilities: QueueAbilities

    func move(_ id: QueueItemID, to index: Int) -> QueueCommand? {
        let others = items.filter { $0.id != id }
        guard others.count < items.count, (0...others.count).contains(index) else { return nil }
        return .move(id, after: index == 0 ? nil : others[index - 1].id)
    }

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
