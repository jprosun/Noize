// HỢP ĐỒNG LƯU TRỮ — chủ sở hữu: lead. noize-core hiện thực `FileStore` trong Sources/NoizeCore/Persistence/.

import Foundation

public enum StoreFile: String, CaseIterable, Sendable {
    case settings = "settings.json"
    case savedMixes = "saved-mixes.json"
    case lastMix = "last-mix.json"
    case importedSounds = "imported-sounds.json"
}

public enum StoreError: Error {
    /// File có nhưng giải mã không được: AppModel đổi tên thành .broken, dùng mặc định, báo một lần.
    case corrupted(StoreFile)
    /// Không đọc hoặc ghi được đĩa (hết dung lượng, quyền truy cập).
    case unreadable(StoreFile, underlying: Error)
}

public protocol PersistenceStoring: AnyObject {
    /// Thư mục Application Support/Noize/ (tạo nếu chưa có).
    var rootDirectory: URL { get }
    /// Thư mục Application Support/Noize/Imported/ chứa file âm người dùng nhập.
    var importedDirectory: URL { get }
    /// Trả nil nếu file chưa có. Ném lỗi nếu file hỏng (AppModel sẽ đổi tên file hỏng thành .broken và dùng mặc định).
    func load<T: Decodable>(_ type: T.Type, from file: StoreFile) throws -> T?
    /// Ghi nguyên tử.
    func save<T: Encodable>(_ value: T, to file: StoreFile) throws
}

/// Nội dung file sao lưu `Noize-sao-luu-YYYYMMDD.json`.
public struct BackupFile: Codable, Sendable {
    public var schemaVersion: Int
    public var exportedAt: Date
    public var settings: AppSettings
    public var savedMixes: [SavedMix]
    public var lastMix: MixState?

    public init(schemaVersion: Int = 1, exportedAt: Date = Date(), settings: AppSettings, savedMixes: [SavedMix], lastMix: MixState?) {
        self.schemaVersion = schemaVersion
        self.exportedAt = exportedAt
        self.settings = settings
        self.savedMixes = savedMixes
        self.lastMix = lastMix
    }
}

/// Đọc catalog và bộ âm có sẵn đóng gói trong module. noize-core bổ sung kiểm tra hợp lệ ở CatalogValidator.
public enum CatalogLoader {
    public static func loadBundled() throws -> (catalog: Catalog, scenes: [ScenePreset]) {
        guard let catalogURL = Bundle.module.url(forResource: "catalog", withExtension: "json"),
              let scenesURL = Bundle.module.url(forResource: "scenes", withExtension: "json") else {
            throw CocoaError(.fileNoSuchFile)
        }
        let decoder = JSONDecoder()
        let catalog = try decoder.decode(Catalog.self, from: Data(contentsOf: catalogURL))
        let scenes = try decoder.decode(ScenesFile.self, from: Data(contentsOf: scenesURL)).scenes
        return (catalog, scenes)
    }
}
