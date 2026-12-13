import Foundation

/// Lưu bốn file JSON của người dùng trong Application Support/Noize/ (docs/05). Ghi nguyên tử, có vỏ schemaVersion.
/// An toàn khi gọi từ nhiều luồng (khóa nội bộ); AppModel chịu trách nhiệm đẩy việc ghi ra hàng đợi nền.
public final class FileStore: PersistenceStoring {
    public let rootDirectory: URL
    public let importedDirectory: URL

    private let fileManager = FileManager.default
    private let lock = NSLock()

    /// Dùng thư mục tùy ý (test dùng thư mục tạm). Tạo thư mục nếu chưa có; lỗi tạo sẽ lộ ra ở lần ghi đầu.
    public init(rootDirectory: URL) {
        self.rootDirectory = rootDirectory
        self.importedDirectory = rootDirectory.appendingPathComponent("Imported", isDirectory: true)
        ensureDirectories()
    }

    /// Thư mục mặc định `Application Support/Noize/`.
    public convenience init() {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.init(rootDirectory: support.appendingPathComponent("Noize", isDirectory: true))
    }

    public func url(for file: StoreFile) -> URL {
        rootDirectory.appendingPathComponent(file.rawValue)
    }

    /// Đường dẫn file hỏng sau khi đổi tên: `<tên>.broken`.
    public func brokenURL(for file: StoreFile) -> URL {
        rootDirectory.appendingPathComponent(file.rawValue + ".broken")
    }

    @discardableResult
    private func ensureDirectories() -> Error? {
        do {
            try fileManager.createDirectory(at: importedDirectory, withIntermediateDirectories: true)
            return nil
        } catch {
            return error
        }
    }

    // MARK: PersistenceStoring

    public func load<T: Decodable>(_ type: T.Type, from file: StoreFile) throws -> T? {
        lock.lock()
        defer { lock.unlock() }
        let url = self.url(for: file)
        guard fileManager.fileExists(atPath: url.path) else { return nil }

        let raw: Data
        do {
            raw = try Data(contentsOf: url)
        } catch {
            // Lỗi quyền hoặc đĩa: không đổi tên file (docs/05, "Đọc file hỏng" mục 4).
            throw StoreError.unreadable(file, underlying: error)
        }

        do {
            return try decode(type, from: raw)
        } catch {
            quarantine(file)
            throw StoreError.corrupted(file)
        }
    }

    public func save<T: Encodable>(_ value: T, to file: StoreFile) throws {
        lock.lock()
        defer { lock.unlock() }
        do {
            if let error = ensureDirectories() { throw error }
            let envelope = StoredFileWriter(schemaVersion: StoreCoding.currentSchemaVersion, savedAt: Date(), data: value)
            let data = try StoreCoding.makeEncoder().encode(envelope)
            try data.write(to: url(for: file), options: Self.writeOptions)
        } catch {
            throw StoreError.unreadable(file, underlying: error)
        }
    }

    // MARK: Nội bộ

    private static var writeOptions: Data.WritingOptions {
        #if os(iOS)
        return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
        return [.atomic]
        #endif
    }

    private func decode<T: Decodable>(_ type: T.Type, from raw: Data) throws -> T {
        let decoder = StoreCoding.makeDecoder()
        let header = try decoder.decode(StoredFileHeader.self, from: raw)
        // R-D-3: phiên bản trên đĩa mới hơn bản app hiểu thì coi như đọc lỗi.
        guard header.schemaVersion >= 1, header.schemaVersion <= StoreCoding.currentSchemaVersion else {
            throw CocoaError(.coderReadCorrupt)
        }
        do {
            return try decoder.decode(StoredFileReader<T>.self, from: raw).data
        } catch {
            guard T.self == AppSettings.self else { throw error }
            // Khoan dung cho cài đặt: thiếu khóa thì lấy mặc định, enum lạ bị bỏ.
            guard let root = try JSONSerialization.jsonObject(with: raw) as? [String: Any], let inner = root["data"] else { throw error }
            let settings = try AppSettingsRepair.decode(fromObject: inner)
            guard let result = settings as? T else { throw error }
            return result
        }
    }

    /// Đổi tên file hỏng thành `.broken`, ghi đè bản `.broken` cũ (R-DATA-3).
    private func quarantine(_ file: StoreFile) {
        let source = url(for: file)
        let target = brokenURL(for: file)
        try? fileManager.removeItem(at: target)
        do {
            try fileManager.moveItem(at: source, to: target)
        } catch {
            try? fileManager.removeItem(at: source)
        }
    }
}
