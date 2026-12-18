import Foundation

/// The song Mentra looks up, as the playing app reports it.
struct SongQuery: Equatable {
    var title: String
    var artist: String
    var album: String
    /// Nil when the app does not report it.
    var duration: TimeInterval?
}

/// A song from a catalog search.
struct CatalogSong: Equatable {
    var id: String
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval?
}

/// A catalog album and the motion artwork Mentra would play for it, if Apple has one.
struct CatalogAlbum: Equatable {
    var id: String
    var name: String
    /// An HLS stream.
    var motionVideo: URL?
}

/// Why an Apple Music API request failed.
enum AppleMusicFailure: Error, Equatable {
    /// 401 or 403: the request's credential does not work.
    case rejected
    case status(Int)

    init(status: Int) {
        self = status == 401 || status == 403 ? .rejected : .status(status)
    }
}

/// The Apple Music API requests Mentra makes, and the parsers that turn their JSON into the types above.
/// Every check on a response happens here, so code past these functions trusts what it gets.
enum AppleMusicAPI {
    /// The documented connectivity check: 200 for a working developer token, 401 for any other.
    static let testURL = URL(string: "https://api.music.apple.com/v1/test")!

    /// Searches the storefront's catalog for a few songs by the song's title and lead artist.
    /// The term joins words with "+", as the API documents, so a "+" inside a word is percent-encoded.
    static func searchURL(for song: SongQuery, storefront: String) -> URL {
        let words = "\(CatalogMatch.titleCore(song.title)) \(CatalogMatch.leadArtist(song.artist))"
            .split(whereSeparator: \.isWhitespace)
        let term = words.map { $0.addingPercentEncoding(withAllowedCharacters: unreserved)! }.joined(separator: "+")
        return URL(string: "https://api.music.apple.com/v1/catalog/\(storefront)/search?term=\(term)&types=songs&limit=5")!
    }

    /// The albums a catalog song appears on, with the `editorialVideo` attribute extension that holds motion artwork.
    static func albumsURL(forSong songID: String, storefront: String) -> URL {
        URL(string: "https://api.music.apple.com/v1/catalog/\(storefront)/songs/\(songID)/albums?extend=editorialVideo")!
    }

    /// The storefront for a locale's region, such as "br". "us" when the region is not a country.
    static func storefront(for locale: Locale) -> String {
        let region = locale.region?.identifier.lowercased() ?? ""
        return region.count == 2 && region.allSatisfy({ $0.isASCII && $0.isLetter }) ? region : "us"
    }

    /// Returns the body of a successful response, or throws why the request failed.
    static func validate(_ data: Data, status: Int) throws -> Data {
        guard (200..<300).contains(status) else { throw AppleMusicFailure(status: status) }
        return data
    }

    /// The songs of a search response. An empty search has no `songs` member, which gives no songs.
    static func parseSearch(_ data: Data) throws -> [CatalogSong] {
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return (response.results.songs?.data ?? []).compactMap { resource in
            guard let song = resource.attributes, isCatalogID(resource.id) else { return nil }
            return CatalogSong(id: resource.id, title: song.name, artist: song.artistName, album: song.albumName ?? "",
                               duration: song.durationInMillis.map { $0 / 1000 })
        }
    }

    /// The albums of an albums response, each with its preferred motion artwork variant.
    static func parseAlbums(_ data: Data) throws -> [CatalogAlbum] {
        let response = try JSONDecoder().decode(Resources<AlbumAttributes>.self, from: data)
        return response.data.compactMap { resource in
            guard let album = resource.attributes else { return nil }
            let videos = album.editorialVideo ?? [:]
            let video = motionVariants.lazy.compactMap { videos[$0]?.video }.first { $0.scheme == "https" }
            return CatalogAlbum(id: resource.id, name: album.name, motionVideo: video)
        }
    }

    /// `editorialVideo` variant names, best first. The island shows a square, so square variants come first;
    /// a tall one is cropped to the square.
    static let motionVariants = ["motionDetailSquare", "motionSquareVideo1x1", "motionDetailTall", "motionTallVideo3x4"]

    /// Catalog IDs go into request paths, so anything but letters, digits, "." and "-" is turned away.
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

    /// Apple's reference does not document `editorialVideo`, so a variant that does not have the expected shape
    /// counts as having no video instead of failing the album.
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

/// Decides which catalog song and album are the playing song's.
enum CatalogMatch {
    /// The most two durations may differ, in seconds, for the songs to count as the same recording.
    static let durationTolerance: TimeInterval = 2

    /// The catalog song that is the queried recording: the same title and lead artist, and a duration within
    /// `durationTolerance`. Among several, one from the queried album wins, then the closest duration, then the
    /// search's own order. Nil when none qualifies.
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

    /// The album, among those a matched song appears on, whose artwork the playing app shows: the one with the
    /// queried album's name, or else the first, which is the song's main album.
    static func album(for query: SongQuery, among albums: [CatalogAlbum]) -> CatalogAlbum? {
        let name = normalized(query.album)
        return albums.first { normalized($0.name) == name } ?? albums.first
    }

    /// Lowercased, without accents, with "&" read as "and", apostrophes and periods dropped, and every other run
    /// of non-alphanumerics turned into one space. "Beyoncé & JAY-Z" becomes "beyonce and jay z".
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

    /// The title without bracketed parts or a " - " suffix: "Song (feat. X)" and "Song - Remastered 2011"
    /// both give "Song". A title that is all brackets is kept whole.
    static func titleCore(_ title: String) -> String {
        var core = title.replacingOccurrences(of: #"\s*[(\[][^)\]]*[)\]]"#, with: "", options: .regularExpression)
        if let dash = core.range(of: #"\s+[-–—]\s+"#, options: .regularExpression) {
            core = String(core[..<dash.lowerBound])
        }
        core = core.trimmingCharacters(in: .whitespaces)
        return core.isEmpty ? title : core
    }

    /// The first artist of a credit: "Daft Punk, Pharrell Williams" and "Daft Punk feat. Pharrell" both give
    /// "Daft Punk". Both sides of a comparison go through this, so a band such as "Simon & Garfunkel" still matches itself.
    static func leadArtist(_ artist: String) -> String {
        let lowered = artist.lowercased()
        guard let cut = artistSeparators.compactMap({ lowered.range(of: $0)?.lowerBound }).min() else { return artist }
        let lead = lowered[..<cut].trimmingCharacters(in: .whitespaces)
        return lead.isEmpty ? artist : lead
    }

    private static let artistSeparators = [",", ";", " & ", " and ", " x ", " / ", " feat", " ft.", " with ", " vs"]
}

/// An Apple Music developer token: a JWT the user signs with their own MusicKit key.
/// Mentra cannot check the signature, so Apple Music decides whether the token works. Parsing reads the
/// algorithm and expiry, to turn away pasted text that is not a token and to explain one that expired.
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
