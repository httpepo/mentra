import Foundation

struct FaceEmbedding: Equatable {
    let values: [Float]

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

struct FaceTemplate: Codable, Equatable {
    struct Sample: Codable, Equatable {
        var embedding: FaceEmbedding
        var pose: FacePose
    }

    var samples: [Sample]
    var enrolledAt: Date

    func score(_ embedding: FaceEmbedding) -> Float {
        samples.map { $0.embedding.similarity(to: embedding) }.max() ?? -1
    }

    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(self)
    }

    static func decode(_ data: Data) -> FaceTemplate? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        guard let template = try? decoder.decode(FaceTemplate.self, from: data),
              let length = template.samples.first?.embedding.values.count,
              template.samples.allSatisfy({ $0.embedding.values.count == length }) else { return nil }
        return template
    }
}

struct FaceSighting {
    var embedding: FaceEmbedding
    var pose: FacePose
    var eyeOpenness: Double
    var widthFraction: Double
}

enum FrameReading {
    case noFace
    case faceTooSmall
    case face(FaceSighting)

    static let minimumWidthFraction = 0.12
}
