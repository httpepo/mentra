import AppKit
import Observation

extension Prefs {
    static let shelfAcceptsDrops = PrefKey("shelf.acceptsDrops", true)
}

struct ShelfItem: Identifiable, Equatable {
    let id: UUID
    var url: URL
    var bookmark: Data?
}

@MainActor
@Observable
final class ShelfService {
    private(set) var items: [ShelfItem] = []

    var hasItems: Bool { !items.isEmpty }

    func add(_ urls: [URL]) {
        refresh()
        var shelved = Set(items.map { Self.path(of: $0.url) })
        var added: [ShelfItem] = []
        for url in urls where url.isFileURL && shelved.insert(Self.path(of: url)).inserted {
            added.append(ShelfItem(id: UUID(), url: url, bookmark: try? url.bookmarkData()))
        }
        items.insert(contentsOf: added, at: 0)
    }

    func remove(_ item: ShelfItem) {
        items.removeAll { $0.id == item.id }
    }

    func removeAll() {
        items.removeAll()
    }

    func refresh() {
        let current = items.compactMap { $0.located() }
        if current != items { items = current }
    }

    func airDrop(_ urls: [URL]) {
        guard let service = NSSharingService(named: .sendViaAirDrop), service.canPerform(withItems: urls) else { return }
        NSApp.activate()
        service.perform(withItems: urls)
    }

    private static func path(of url: URL) -> String {
        url.standardizedFileURL.resolvingSymlinksInPath().path
    }
}

private extension ShelfItem {
    func located() -> ShelfItem? {
        var item = self
        if let bookmark {
            var isStale = false
            if let url = try? URL(resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting],
                                  bookmarkDataIsStale: &isStale) {
                item.url = url
                if isStale, let fresh = try? url.bookmarkData() { item.bookmark = fresh }
            }
        }
        let files = FileManager.default
        guard files.fileExists(atPath: item.url.path) else { return nil }
        var relationship = FileManager.URLRelationship.other
        try? files.getRelationship(&relationship, of: .trashDirectory, in: .userDomainMask, toItemAt: item.url)
        return relationship == .contains ? nil : item
    }
}
