// Owner: noize-qa. UI test khói theo docs/08-KIEM-THU.md mục 2:
// mở app → phát → thêm lớp ở tab Âm thanh → kéo một dải ở tab Tần số → bật hẹn giờ ngủ 15 phút → lưu mix → thấy mix ở Đã lưu.
//
// Phần tử được tìm theo nhãn VoiceOver tiếng Việt mà App đã đặt (nút tab, nút Phát, ô âm, "Dải 125 Hz"…); danh sách
// `accessibilityIdentifier` nên thêm cho bền hơn nằm trong docs/progress/noize-qa.md.
// Bản Debug có móc khởi động (App/Features/Listen/ListenDebugHooks.swift): `-noizeSkipOnboarding`, `-noizeScenario empty|saved|eight`.
// Dữ liệu app nằm trong container của máy ảo và còn lại giữa các lần chạy, nên mỗi test tự đưa app về trạng thái đã biết.
import XCTest

final class NoizeUITests: XCTestCase {
    private var app: XCUIApplication!

    override func setUpWithError() throws {
        continueAfterFailure = false
        app = XCUIApplication()
    }

    override func tearDownWithError() throws {
        app?.terminate()
    }

    /// Mở app đã bỏ qua màn Lần đầu mở, với mix theo `scenario` ("empty", "saved", "eight").
    private func launch(scenario: String = "empty") {
        app.launchArguments = ["-noizeSkipOnboarding", "-noizeScenario", scenario]
        app.launch()
        XCTAssertTrue(tabButton("Nghe").waitForExistence(timeout: 15), "Không thấy thanh tab sau khi mở app")
    }

    // MARK: Khởi động

    func testAppLaunches() {
        app.launch()
        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 5))
    }

    func testTabBarHasFiveTabsAndSwitches() {
        launch()
        for title in ["Nghe", "Âm thanh", "Tần số", "Phiên", "Đã lưu"] {
            XCTAssertTrue(tabButton(title).exists, "Thiếu tab \(title)")
        }
        tapTab("Phiên")
        XCTAssertTrue(app.staticTexts["Phiên"].waitForExistence(timeout: 5))
        tapTab("Đã lưu")
        XCTAssertTrue(app.staticTexts["Đã lưu"].firstMatch.waitForExistence(timeout: 5))
    }

    // MARK: Khói

    func testSmokeFlow() throws {
        launch(scenario: "empty")
        let mixName = "QA \(Int(Date().timeIntervalSince1970) % 100_000)"

        // 1. Thêm lớp ở tab Âm thanh.
        tapTab("Âm thanh")
        let brown = soundTile("Nâu")
        XCTAssertTrue(brown.waitForExistence(timeout: 5), "Không thấy ô âm Nâu")
        XCTAssertEqual(brown.value as? String, "Chưa phát")
        brown.tap()
        dismissSoundHintIfShown()
        XCTAssertTrue(waitForValue(of: soundTile("Nâu"), toContain: "Đang phát", timeout: 3), "Ô Nâu không chuyển sang Đang phát")
        attachScreenshot("01-library-added")

        // 2. Phát ở tab Nghe.
        tapTab("Nghe")
        let play = button("Phát")
        XCTAssertTrue(play.waitForExistence(timeout: 5), "Không thấy nút Phát")
        play.tap()
        XCTAssertTrue(button("Tạm dừng").waitForExistence(timeout: 5), "Bấm Phát nhưng nút không chuyển sang Tạm dừng")
        attachScreenshot("02-playing")

        // 3. Tab Tần số, chế độ Nâng cao: kéo dải 125 Hz xuống.
        tapTab("Tần số")
        let advanced = button("Nâng cao")
        XCTAssertTrue(advanced.waitForExistence(timeout: 5), "Không thấy nút Nâng cao")
        advanced.tap()
        let band = element(labeled: "Dải 125 Hz")
        XCTAssertTrue(band.waitForExistence(timeout: 5), "Không thấy dải 125 Hz")
        let before = band.value as? String
        dragEQBand(label: "Dải 125 Hz", hz: 125, byPoints: 30)
        let after = element(labeled: "Dải 125 Hz").value as? String
        XCTAssertNotEqual(before, after, "Kéo dải 125 Hz mà giá trị dB không đổi (trước: \(before ?? "nil"), sau: \(after ?? "nil"))")
        attachScreenshot("03-eq-dragged")

        // 4. Hẹn giờ ngủ 15 phút (nút ở hàng điều khiển tab Nghe).
        tapTab("Nghe")
        let timer = button("Hẹn giờ ngủ")
        XCTAssertTrue(timer.waitForExistence(timeout: 5), "Không thấy nút Hẹn giờ ngủ")
        timer.tap()
        let fifteen = button("15 phút")
        XCTAssertTrue(fifteen.waitForExistence(timeout: 5), "Không thấy lựa chọn 15 phút")
        fifteen.tap()
        let start = button("Bắt đầu hẹn giờ")
        XCTAssertTrue(start.waitForExistence(timeout: 5), "Không thấy nút Bắt đầu hẹn giờ")
        start.tap()
        let timerAfter = button("Hẹn giờ ngủ")
        XCTAssertTrue(timerAfter.waitForExistence(timeout: 5))
        XCTAssertTrue(waitForValue(of: timerAfter, toContain: "Còn", timeout: 5),
                      "Sau khi bật hẹn giờ, nút phải báo 'Còn …' (thực tế: \(String(describing: timerAfter.value)))")
        attachScreenshot("04-sleep-timer")

        // 5. Lưu mix (nút ở tab Đã lưu).
        tapTab("Đã lưu")
        let save = button("Lưu mix")
        XCTAssertTrue(save.waitForExistence(timeout: 5), "Không thấy nút Lưu mix")
        save.tap()
        let nameField = app.textFields["Tên mix"]
        XCTAssertTrue(nameField.waitForExistence(timeout: 5), "Không thấy ô tên mix")
        nameField.tap()
        if let current = nameField.value as? String, !current.isEmpty, current != "Tên mix" {
            nameField.typeText(String(repeating: XCUIKeyboardKey.delete.rawValue, count: current.count))
        }
        nameField.typeText(mixName)
        let confirm = button("Lưu")
        XCTAssertTrue(confirm.waitForExistence(timeout: 5), "Không thấy nút Lưu")
        confirm.tap()

        // 6. Thấy mix ở Đã lưu.
        let saved = app.staticTexts[mixName].firstMatch
        XCTAssertTrue(saved.waitForExistence(timeout: 8), "Mix '\(mixName)' không xuất hiện ở tab Đã lưu")
        attachScreenshot("05-saved")
    }

    // MARK: Hồi quy cho AC cụ thể

    /// AC-F01-3: mix rỗng, chạm Phát thì không phát và hiện thông báo.
    func testPlayOnEmptyMixShowsToast() {
        launch(scenario: "empty")
        let play = button("Phát")
        XCTAssertTrue(play.waitForExistence(timeout: 5))
        play.tap()
        let toast = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Chưa có âm nào")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 3), "Không có thông báo mix rỗng")
        XCTAssertFalse(button("Tạm dừng").exists, "Mix rỗng mà nút đã chuyển sang Tạm dừng")
    }

    /// AC-F03-1 và AC-UI-5: đủ 8 lớp thì thêm lớp thứ 9 bị chặn kèm thông báo.
    func testNinthLayerIsBlockedWithToast() {
        launch(scenario: "eight")
        tapTab("Âm thanh")
        XCTAssertTrue(button("Trộn 8 trên 8 lớp").waitForExistence(timeout: 5),
                      "Mix chưa đủ 8 lớp")
        let tile = soundTile("Hồng")
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        XCTAssertEqual(tile.value as? String, "Chưa phát", "Hồng đã nằm trong mix 8 lớp mẫu; chọn âm khác")
        tile.tap()
        let toast = app.staticTexts.matching(NSPredicate(format: "label BEGINSWITH %@", "Tối đa 8 lớp")).firstMatch
        XCTAssertTrue(toast.waitForExistence(timeout: 3), "Không có thông báo tối đa 8 lớp")
        XCTAssertEqual(soundTile("Hồng").value as? String, "Chưa phát", "Lớp thứ 9 vẫn được thêm vào")
    }

    /// AC-F07-1/AC-F08: kịch bản "saved" dựng 3 mix; tab Đã lưu liệt kê đủ.
    func testSavedTabListsSavedMixes() {
        launch(scenario: "saved")
        tapTab("Đã lưu")
        for name in ["Ngủ sâu", "Tập trung", "Che ồn quán cà phê"] {
            XCTAssertTrue(app.staticTexts[name].firstMatch.waitForExistence(timeout: 5), "Thiếu mix đã lưu '\(name)'")
        }
    }

    /// Lỗi đã biết (QA-REPORT QA-001): sau khi đóng hộp "Lưu ý" ở khi ô tìm kiếm đang có chữ, bàn phím bật lại và che thanh tab.
    /// `XCTExpectFailure` giữ cho bộ test xanh; khi lỗi được sửa test này sẽ báo "expected failure not recorded": gỡ XCTExpectFailure đi.
    func testSearchFocusIsNotRestoredAfterHintAlert() {
        launch(scenario: "empty")
        tapTab("Âm thanh")
        let search = app.textFields["Tìm âm"]
        XCTAssertTrue(search.waitForExistence(timeout: 5))
        search.tap()
        search.typeText("don tan")
        let tile = soundTile("Âm đơn tần")
        XCTAssertTrue(tile.waitForExistence(timeout: 5))
        tile.tap()
        let ok = app.alerts.buttons["Đã hiểu"]
        guard ok.waitForExistence(timeout: 3) else { return XCTFail("Không thấy hộp Lưu ý của âm tần số") }
        ok.tap()
        XCTExpectFailure("QA-001: ô tìm kiếm lấy lại tiêu điểm sau hộp Lưu ý, bàn phím che thanh tab") {
            XCTAssertFalse(app.keyboards.firstMatch.waitForExistence(timeout: 2), "Bàn phím hiện lại sau khi đóng hộp Lưu ý")
        }
    }

    // MARK: Hỗ trợ

    private func tapTab(_ title: String, file: StaticString = #filePath, line: UInt = #line) {
        let tab = tabButton(title)
        XCTAssertTrue(tab.waitForExistence(timeout: 5), "Không thấy tab \(title)", file: file, line: line)
        tab.tap()
        // Nội dung tab đổi sau hoạt ảnh; đợi nút tab được đánh dấu đã chọn.
        let selected = NSPredicate(format: "isSelected == true")
        _ = XCTWaiter().wait(for: [XCTNSPredicateExpectation(predicate: selected, object: tab)], timeout: 3)
    }

    /// Nút tab của thanh tab nổi. Cây trợ năng có hai Button lồng nhau cùng nhãn (ngoài: nhãn + "Tab n trên 5"; trong: biểu tượng + chữ), nên lấy cái đầu.
    private func tabButton(_ title: String) -> XCUIElement { button(title) }

    /// Nút theo nhãn trợ năng; lấy phần tử đầu vì SwiftUI hay lồng hai Button cùng nhãn.
    private func button(_ label: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func soundTile(_ name: String) -> XCUIElement {
        app.buttons.matching(NSPredicate(format: "label == %@", name)).firstMatch
    }

    private func element(labeled label: String) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label == %@", label)).firstMatch
    }

    private func dismissSoundHintIfShown() {
        let ok = app.alerts.buttons["Đã hiểu"]
        if ok.waitForExistence(timeout: 1) { ok.tap() }
    }

    private func waitForValue(of element: XCUIElement, toContain text: String, timeout: TimeInterval) -> Bool {
        let predicate = NSPredicate(format: "value CONTAINS %@", text)
        let expectation = XCTNSPredicateExpectation(predicate: predicate, object: element)
        return XCTWaiter().wait(for: [expectation], timeout: timeout) == .completed
    }

    /// Kéo điểm của dải 125 Hz trên đồ thị EQ xuống `points` điểm.
    /// Các phần tử trợ năng "Dải …" nằm chồng thành một cột nên khung của chúng không trùng chỗ điểm vẽ; tính vị trí từ hình học đồ thị
    /// (`EQGraphGeometry`: khung cao 238, vùng vẽ cách trái 40, phải 14, trên 36, cao 168; trục tần số log 20 Hz–20 kHz, trục dB +6…−18).
    /// Khung đồ thị lấy từ phần tử "Dải 31,5 Hz" (đầu cột, trùng góc trên trái của đồ thị).
    private func dragEQBand(label: String, hz: Double, byPoints points: CGFloat) {
        let anchor = element(labeled: "Dải 31,5 Hz").frame
        let plotWidth = anchor.width - 40 - 14
        let x = anchor.minX + 40 + plotWidth * CGFloat(log10(hz / 20) / 3)
        let y = anchor.minY + 36 + 168 * 6 / 24            // đường 0 dB
        let origin = app.coordinate(withNormalizedOffset: .zero)
        let start = origin.withOffset(CGVector(dx: x, dy: y))
        let end = origin.withOffset(CGVector(dx: x, dy: y + points))
        start.press(forDuration: 0.1, thenDragTo: end)
    }

    private func attachScreenshot(_ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
