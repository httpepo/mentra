import CryptoKit
import Foundation
import ImageIO
import UniformTypeIdentifiers

struct ClipContents: Codable, Equatable, Sendable {
    struct Flavor: Codable, Equatable, Sendable {
        let type: String
        let data: Data
    }

    var items: [[Flavor]]

    var size: Int { items.joined().reduce(0) { $0 + $1.data.count } }

    fileprivate func data(of type: UTType) -> [Data] {
        items.compactMap { item in item.first { $0.type == type.identifier }?.data }
    }

    fileprivate func strings(of type: UTType) -> [String] {
        data(of: type).map { String(decoding: $0, as: UTF8.self) }
    }
}

struct Clip: Identifiable, Codable, Equatable, Sendable {
    enum Kind: Codable, Equatable, Sendable {
        case text(lines: Int)
        case link(URL)
        case image(width: Int, height: Int)
        case files([URL])
    }

    private(set) var id = UUID()
    let kind: Kind
    let title: String
    let thumbnail: Data?
    let digest: Data
    let types: [String]
    let size: Int
    let source: String?
    var copiedAt: Date

    func replacing(_ older: Clip) -> Clip {
        var clip = self
        clip.id = older.id
        return clip
    }
}

extension Clip {
    private static let titleLength = 300

    init?(_ contents: ClipContents, from source: String?, at date: Date) {
        let kind: Kind, title: String, copied: Data
        var thumbnail: Data?
        let files = contents.strings(of: .fileURL).compactMap(URL.init(string:))
        let text = contents.strings(of: .utf8PlainText).joined(separator: "\n")
        if let first = files.first {
            kind = .files(files)
            title = FileManager.default.displayName(atPath: first.path)
            copied = Data(files.map(\.absoluteString).joined(separator: "\n").utf8)
        } else if let visible = text.visiblePart {
            if let link = visible.link {
                kind = .link(link)
                title = visible.withoutScheme
                copied = Data(link.absoluteString.utf8)
            } else {
                kind = .text(lines: visible.reduce(1) { $1.isNewline ? $0 + 1 : $0 })
                title = visible.firstLine(ofAtMost: Self.titleLength)
                copied = Data(text.utf8)
            }
        } else if let address = contents.strings(of: .url).first, let link = URL(string: address) {
            kind = .link(link)
            title = address[...].withoutScheme
            copied = Data(link.absoluteString.utf8)
        } else if let png = contents.data(of: .png).first, let picture = Picture(png) {
            kind = .image(width: picture.width, height: picture.height)
            title = "Image"
            copied = png
            thumbnail = picture.thumbnail
        } else {
            return nil
        }
        self.init(kind: kind, title: String(title.prefix(Self.titleLength)), thumbnail: thumbnail,
                  digest: Data(SHA256.hash(data: copied)), types: contents.items.count == 1 ? contents.items[0].map(\.type) : [],
                  size: contents.size, source: source, copiedAt: date)
    }
}

private struct Picture {
    let width: Int
    let height: Int
    let thumbnail: Data?

    private static let thumbnailSide = 120

    init?(_ png: Data) {
        guard let source = CGImageSourceCreateWithData(png as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                       kCGImageSourceThumbnailMaxPixelSize: Self.thumbnailSide] as CFDictionary
        self.width = width
        self.height = height
        thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, options).flatMap { small in
            Data.png { CGImageDestinationAddImage($0, small, nil) }
        }
    }
}

extension Data {
    func convertedToPNG() -> Data? {
        guard let source = CGImageSourceCreateWithData(self as CFData, nil), CGImageSourceGetCount(source) > 0 else { return nil }
        return Data.png { CGImageDestinationAddImageFromSource($0, source, 0, nil) }
    }

    fileprivate static func png(_ addImage: (CGImageDestination) -> Void) -> Data? {
        let png = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(png, UTType.png.identifier as CFString, 1, nil) else { return nil }
        addImage(destination)
        return CGImageDestinationFinalize(destination) ? png as Data : nil
    }
}

private extension String {
    var visiblePart: Substring? {
        guard let first = firstIndex(where: \.isVisible), let last = lastIndex(where: \.isVisible) else { return nil }
        return self[first...last]
    }
}

private extension Substring {
    var link: URL? {
        let start = prefix(8).lowercased()
        guard ["https://", "http://", "mailto:"].contains(where: start.hasPrefix), !contains(where: \.isWhitespace),
              let url = URL(string: String(self)) else { return nil }
        return start.hasPrefix("mailto:") || url.host()?.isEmpty == false ? url : nil
    }

    var withoutScheme: String {
        String(replacing(#/^[a-z][a-z0-9+.\-]*:(//)?(www\.)?|/$/#.ignoresCase(), with: ""))
    }

    func firstLine(ofAtMost length: Int) -> String {
        prefix(10 * length).prefix { !$0.isNewline }.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}

private extension Character {
    private static let invisible = CharacterSet.whitespacesAndNewlines.union(.controlCharacters)
        .union(CharacterSet(charactersIn: "\u{FFFC}"))

    var isVisible: Bool { !unicodeScalars.allSatisfy(Self.invisible.contains) }
}
