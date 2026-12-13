// Chỗ giữ chỗ do lead tạo. Chủ sở hữu: noize-qa.
// Nơi đặt test công cụ: đo độ to để hiệu chỉnh gainDb, xuất file nghe thử (docs/04-DSP-NEN-TANG.md, docs/08-KIEM-THU.md).
import XCTest
import NoizeCore
import NoizeDSP

final class ToolsPlaceholderTests: XCTestCase {
    func testCatalogLoadsForTools() throws {
        let (catalog, _) = try CatalogLoader.loadBundled()
        XCTAssertFalse(catalog.sounds.isEmpty)
    }
}
