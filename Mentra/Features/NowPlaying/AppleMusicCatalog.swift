import Foundation

struct SongQuery: Equatable {
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?
}

struct CatalogSong: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?
}

struct CatalogAlbum: Equatable {
    var id: String
    var name: String
    var motionVideo: URL?
}

enum AppleMusicFailure: Error, Equatable {
    case rejected
    case status(Int)

    init(status: Int) {
        self = status == 401 || status == 403 ? .rejected : .status(status)
    }
}

enum AppleMusicAPI {
    static let testURL = URL(string: "https://api.music.apple.com/v1/test")!

    static func searchURL(for song: SongQuery, storefront: String) -> URL {
        let words = "\(CatalogMatch.titleCore(song.title)) \(CatalogMatch.leadArtist(song.artist))"
            .split(whereSeparator: \.isWhitespace)
        let term = words.map { $0.addingPercentEncoding(withAllowedCharacters: unreserved)! }.joined(separator: "+")
        return URL(string: "https://api.music.apple.com/v1/catalog/\(storefront)/search?term=\(term)&types=songs&limit=5")!
    }

    static func albumsURL(forSong songID: String, storefront: String) -> URL {
        URL(string: "https://api.music.apple.com/v1/catalog/\(storefront)/songs/\(songID)/albums?extend=editorialVideo")!
    }

    static func storefront(for locale: Locale) -> String {
        let region = locale.region?.identifier.lowercased() ?? ""
        return region.count == 2 && region.allSatisfy({ $0.isASCII && $0.isLetter }) ? region : "us"
    }

    static func validate(_ data: Data, status: Int) throws -> Data {
        guard (200..<300).contains(status) else { throw AppleMusicFailure(status: status) }
        return data
    }

    static func parseSearch(_ data: Data) throws -> [CatalogSong] {
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return (response.results.songs?.data ?? []).compactMap { resource in
            guard let song = resource.attributes, isCatalogID(resource.id) else { return nil }
            return CatalogSong(id: resource.id, title: song.name, artist: song.artistName, album: song.albumName ?? "",
                               duration: song.durationInMillis.map { $0 / 1000 })
        }
    }

    static func parseAlbums(_ data: Data) throws -> [CatalogAlbum] {
        let response = try JSONDecoder().decode(Resources<AlbumAttributes>.self, from: data)
        return response.data.compactMap { resource in
            guard let album = resource.attributes else { return nil }
            let videos = album.editorialVideo ?? [:]
            let video = motionVariants.lazy.compactMap { videos[$0]?.video }.first { $0.scheme == "https" }
            return CatalogAlbum(id: resource.id, name: album.name, motionVideo: video)
        }
    }

    static let motionVariants = ["motionDetailSquare", "motionSquareVideo1x1", "motionDetailTall", "motionTallVideo3x4"]

    private static func isCatalogID(_ id: String) -> Bool {
        !id.isEmpty && id.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }

    private static let unreserved = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-._~")

    private struct SearchResponse: Decodable {
        struct Results: Decodable {
            var songs: Resources<SongAttributes>?
        }
        var results: Results
    }

    private struct Resources<Attributes: Decodable>: Decodable {
        var data: [Resource<Attributes>]
    }

    private struct Resource<Attributes: Decodable>: Decodable {
        var id: String
        var attributes: Attributes?
    }

    private struct SongAttributes: Decodable {
        var name: String
        var artistName: String
        var albumName: String?
        var durationInMillis: Double?
    }

    private struct AlbumAttributes: Decodable {
        var name: String
        var editorialVideo: [String: MotionVariant]?
    }

    private struct MotionVariant: Decodable {
        var video: URL?

        init(from decoder: Decoder) throws {
            video = try? decoder.container(keyedBy: CodingKeys.self).decode(URL.self, forKey: .video)
        }

        private enum CodingKeys: String, CodingKey {
            case video
        }
    }
}

enum CatalogMatch {
    static let durationTolerance: TimeInterval = 2

    static func bestSong(for query: SongQuery, among songs: [CatalogSong]) -> CatalogSong? {
        let title = normalized(titleCore(query.title))
        let artist = normalized(leadArtist(query.artist))
        let album = normalized(query.album)
        func gap(_ song: CatalogSong) -> TimeInterval {
            guard let wanted = query.duration, let found = song.duration else { return 0 }
            return abs(wanted - found)
        }
        return songs
            .filter { normalized(titleCore($0.title)) == title && normalized(leadArtist($0.artist)) == artist }
            .filter { gap($0) <= durationTolerance }
            .min { (normalized($0.album) == album ? 0 : 1, gap($0)) < (normalized($1.album) == album ? 0 : 1, gap($1)) }
    }

    static func album(for query: SongQuery, among albums: [CatalogAlbum]) -> CatalogAlbum? {
        let name = normalized(query.album)
        return albums.first { normalized($0.name) == name } ?? albums.first
    }

    static func normalized(_ text: String) -> String {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
        var words: [String] = []
        var word = ""
        for character in folded.replacingOccurrences(of: "&", with: " and ") {
            if character.isLetter || character.isNumber {
                word.append(character)
            } else if !"'’.".contains(character), !word.isEmpty {
                words.append(word)
                word = ""
            }
        }
        if !word.isEmpty { words.append(word) }
        return words.joined(separator: " ")
    }

    static func titleCore(_ title: String) -> String {
        var core = title.replacingOccurrences(of: #"\s*[(\[][^)\]]*[)\]]"#, with: "", options: .regularExpression)
        if let dash = core.range(of: #"\s+[-–—]\s+"#, options: .regularExpression) {
            core = String(core[..<dash.lowerBound])
        }
        core = core.trimmingCharacters(in: .whitespaces)
        return core.isEmpty ? title : core
    }

    static func leadArtist(_ artist: String) -> String {
        let lowered = artist.lowercased()
        guard let cut = artistSeparators.compactMap({ lowered.range(of: $0)?.lowerBound }).min() else { return artist }
        let lead = lowered[..<cut].trimmingCharacters(in: .whitespaces)
        return lead.isEmpty ? artist : lead
    }

    private static let artistSeparators = [",", ";", " & ", " and ", " x ", " / ", " feat", " ft.", " with ", " vs"]
}

struct DeveloperToken: Equatable {
    let raw: String
    let expires: Date

    init?(_ text: String) {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let parts = raw.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ !$0.isEmpty && $0.allSatisfy(Self.isBase64URL) }),
              let header = Self.decode(Header.self, from: parts[0]), header.alg == "ES256",
              let claims = Self.decode(Claims.self, from: parts[1])
        else { return nil }
        self.raw = raw
        expires = Date(timeIntervalSince1970: claims.exp)
    }

    private struct Header: Decodable {
        var alg: String
    }

    private struct Claims: Decodable {
        var exp: TimeInterval
    }

    private static func isBase64URL(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    private static func decode<Value: Decodable>(_ type: Value.Type, from part: Substring) -> Value? {
        var base64 = part.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        base64 += String(repeating: "=", count: (4 - base64.count % 4) % 4)
        return Data(base64Encoded: base64).flatMap { try? JSONDecoder().decode(type, from: $0) }
    }
}
