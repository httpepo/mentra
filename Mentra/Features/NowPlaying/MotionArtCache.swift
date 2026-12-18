import Foundation

/// An album as the playing app names it: its lead artist and title, normalized, so the album's songs share one key.
struct AlbumKey: Hashable, Codable {
    let artist: String
    let album: String

    /// Nil when the song has no album name, which leaves nothing to look up.
    init?(artist: String, album: String) {
        let album = CatalogMatch.normalized(album)
        guard !album.isEmpty else { return nil }
        self.artist = CatalogMatch.normalized(CatalogMatch.leadArtist(artist))
        self.album = album
    }
}

/// What a lookup found for one album.
enum AlbumMotion: Equatable {
    case noVideo
    case video(URL)
}

/// Lookup results by album, in memory and in a JSON file, so an album is looked up once.
/// Loading drops results older than `maxAge`, so an album that gains motion artwork, or whose video moves,
/// is looked up again.
struct MotionArtCache {
    static let maxAge: TimeInterval = 30 * 24 * 60 * 60

    let file: URL
    private(set) var entries: [AlbumKey: Entry] = [:]

    struct Entry: Codable, Equatable {
        var album: AlbumKey
        /// Nil when the album has no motion artwork.
        var video: URL?
        var checked: Date
    }

    /// Loads `file`. A missing or unreadable file gives an empty cache, and the next result overwrites it.
    init(file: URL, now: Date = .now) {
        self.file = file
        guard let data = try? Data(contentsOf: file),
              let saved = try? Self.decoder.decode([Entry].self, from: data) else { return }
        for entry in saved where now.timeIntervalSince(entry.checked) < Self.maxAge {
            entries[entry.album] = entry
        }
    }

    /// Nil when the album has not been looked up.
    func motion(for album: AlbumKey) -> AlbumMotion? {
        entries[album].map { entry in entry.video.map(AlbumMotion.video) ?? .noVideo }
    }

    /// Keeps `motion` for `album` and rewrites the file.
    mutating func record(_ motion: AlbumMotion, for album: AlbumKey, at date: Date = .now) {
        let video: URL? = if case .video(let url) = motion { url } else { nil }
        entries[album] = Entry(album: album, video: video, checked: date)
        guard let data = try? Self.encoder.encode(Array(entries.values)) else { return }
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }()

    private static let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }()
}
