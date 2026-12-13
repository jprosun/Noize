import Foundation

/// Vỏ bên trong FileStore: phiên bản định dạng file, thời điểm ghi, dữ liệu.
struct StoredFileHeader: Decodable {
    var schemaVersion: Int
}

struct StoredFileReader<T: Decodable>: Decodable {
    var schemaVersion: Int
    var savedAt: Date?
    var data: T

    enum CodingKeys: String, CodingKey { case schemaVersion, savedAt, data }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = try c.decode(Int.self, forKey: .schemaVersion)
        savedAt = try c.decodeIfPresent(Date.self, forKey: .savedAt)
        data = try c.decode(T.self, forKey: .data)
    }
}

struct StoredFileWriter<T: Encodable>: Encodable {
    var schemaVersion: Int
    var savedAt: Date
    var data: T
}

enum StoreCoding {
    static let currentSchemaVersion = 1

    static func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    static func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
