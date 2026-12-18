import Foundation

/// An SFace embedding scaled to unit length, so the dot product of two is their cosine similarity.
struct FaceEmbedding: Equatable {
    let values: [Float]

    /// Nil when `raw` has no direction: all zeros, or not finite.
    init?(raw: [Float]) {
        let length = Self.length(raw)
        guard length.isFinite, length > 0 else { return nil }
        values = raw.map { $0 / length }
    }

    func similarity(to other: FaceEmbedding) -> Float {
        zip(values, other.values).reduce(0) { $0 + $1.0 * $1.1 }
    }

    private static func length(_ values: [Float]) -> Float {
        values.reduce(0) { $0 + $1 * $1 }.squareRoot()
    }
}

extension FaceEmbedding: Codable {
    /// Stored embeddings are already unit length. They come back exactly as saved, or not at all.
    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let values = try container.decode([Float].self)
        guard abs(Self.length(values) - 1) < 1e-3 else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Embedding is not unit length")
        }
        self.values = values
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(values)
    }
}

/// The face enrolled for Face Unlock: an embedding of each good frame from enrollment, with the pose it was taken at.
struct FaceTemplate: Codable, Equatable {
    struct Sample: Codable, Equatable {
        var embedding: FaceEmbedding
        var pose: FacePose
    }

    var samples: [Sample]
    var enrolledAt: Date

    /// The similarity of `embedding` to the closest enrolled sample.
    func score(_ embedding: FaceEmbedding) -> Float {
        samples.map { $0.embedding.similarity(to: embedding) }.max() ?? -1
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    /// Parses stored JSON. Nil for anything but a template with samples whose embeddings share one length.
    static func decode(_ data: Data) -> FaceTemplate? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let template = try? decoder.decode(FaceTemplate.self, from: data),
              let length = template.samples.first?.embedding.values.count,
              template.samples.allSatisfy({ $0.embedding.values.count == length }) else { return nil }
        return template
    }
}

/// The largest face in one camera frame, measured.
struct FaceSighting {
    var embedding: FaceEmbedding
    var pose: FacePose
    /// See `FaceLandmarks.eyeOpenness`.
    var eyeOpenness: Double
    /// The face's width as a fraction of the frame's.
    var widthFraction: Double
}

/// What the analyzer found in one camera frame.
enum FrameReading {
    case noFace
    /// The largest face is narrower than `minimumWidthFraction` of the frame, too small to trust.
    case faceTooSmall
    case face(FaceSighting)

    static let minimumWidthFraction = 0.12
}
