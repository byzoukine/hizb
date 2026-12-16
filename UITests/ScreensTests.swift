import XCTest

final class ScreensTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/captures/\(name).png"))
    }

    func testScreens() throws {
        let app = XCUIApplication()
        app.launch()
        sleep(3)
        try shot("1-accueil")
        app.buttons["المظهر"].tap(); sleep(1)
        try shot("2-themes")
        app.buttons["ورق المصحف"].tap(); sleep(1)
        app.swipeDown(velocity: .fast); sleep(1)
        try shot("3-papier")
        app.buttons["المظهر"].tap(); sleep(1)
        app.buttons["سيف وان"].tap(); sleep(1)
        app.swipeDown(velocity: .fast); sleep(1)
        app.buttons["الإحصائيات"].tap(); sleep(2)
        try shot("4-stats")
        app.buttons["محفوظي"].tap(); sleep(1)
        try shot("5-mahfoudi")
        app.buttons["تعديل"].tap(); sleep(1)
        try shot("6-taadil")
        app.buttons["إضافة مقطع"].tap(); sleep(1)
        try shot("7-ajout")
        app.buttons["إغلاق"].firstMatch.tap(); sleep(1)
        for _ in 0..<12 { for t in ["الختمة", "الإحصائيات", "محفوظي", "تعديل"] { app.buttons[t].firstMatch.tap() } }
        app.buttons["الختمة"].firstMatch.tap(); sleep(1)
        app.swipeUp(); sleep(1)
        try shot("8-liste")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Les essais précédents ont laissé la tournée sur un hizb téléchargé.
    func testPlayer() throws {
        let app = XCUIApplication()
        app.launch()
        sleep(2)
        let resume = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'متابعة'")).firstMatch
        guard resume.waitForExistence(timeout: 5) else { throw XCTSkip("Aucun hizb téléchargé") }
        resume.tap(); sleep(4)
        try shot("9-lecteur")
        XCUIDevice.shared.press(.home); sleep(4)
        app.activate(); sleep(2)
        try shot("10-retour")
        XCTAssertEqual(app.state, .runningForeground)
    }
}
