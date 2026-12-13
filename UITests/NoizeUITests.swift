// Chỗ giữ chỗ do lead tạo. Chủ sở hữu: noize-qa (viết UI test khói theo docs/08-KIEM-THU.md).
import XCTest

final class NoizeUITests: XCTestCase {
    func testAppLaunches() {
        let app = XCUIApplication()
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }
}
