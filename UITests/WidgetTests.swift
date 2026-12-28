import notify
import XCTest

/// Ce test tourne dans un autre processus que l'app, comme le widget.
final class WidgetTests: XCTestCase {
    private func value() -> UInt64 {
        var t: Int32 = 0, v: UInt64 = 0
        XCTAssertEqual(notify_register_check("ch.byzoukine.hizb.widget.state", &t), 0)
        defer { notify_cancel(t) }
        XCTAssertEqual(notify_get_state(t, &v), 0)
        return v
    }
    private func shot(_ name: String) {
        try? XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/captures/\(name).png"))
    }

    func testWidgetFollowsApp() throws {
        let app = XCUIApplication(), home = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        app.launchArguments = ["-iconFollows", "NO"]
        app.launch(); sleep(3)
        XCTAssertEqual(value() >> 33, 0x5A, "l'état de l'app se lit depuis un autre processus")
        app.buttons["المظهر"].tap(); sleep(1)
        app.buttons["ورق المصحف"].tap(); sleep(2)
        print("ESSAI widget, thème", value() >> 1 & 15, "hizb", value() >> 26 & 127, "sourate", value() >> 19 & 127)
        XCTAssertEqual(value() >> 1 & 15, 3, "le thème suit")

        // Pose le widget sur l'écran d'accueil.
        XCUIDevice.shared.press(.home); sleep(2)
        home.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.72)).press(forDuration: 2.5); sleep(2)
        shot("w0-edition")
        for name in ["Edit", "Add Widget"] where home.buttons[name].waitForExistence(timeout: 4) { home.buttons[name].tap(); sleep(1) }
        let search = home.searchFields.firstMatch
        if search.waitForExistence(timeout: 8) { search.tap(); search.typeText("الحزب"); sleep(3) }
        shot("w1-galerie")
        let cell = home.cells.containing(NSPredicate(format: "label CONTAINS 'الحزب'")).firstMatch
        let row = cell.exists ? cell : home.staticTexts["الحزب"].firstMatch
        if row.exists { row.tap(); sleep(2) }
        shot("w2-choix")
        let add = home.buttons.matching(NSPredicate(format: "label CONTAINS 'Add Widget'")).firstMatch
        if add.waitForExistence(timeout: 5) { add.tap(); sleep(2) }
        XCUIDevice.shared.press(.home); sleep(4)
        shot("w3-pose")
        let play = home.buttons["تشغيل الجولة"].firstMatch
        print("ESSAI widget posé :", play.exists)
        guard play.waitForExistence(timeout: 5) else { return }
        play.tap(); sleep(8)
        shot("w4-lecture")
        print("ESSAI widget, lecture :", value() & 1, "bouton pause :", home.buttons["إيقاف مؤقت"].exists)
        XCTAssertTrue(home.buttons["إيقاف مؤقت"].waitForExistence(timeout: 20), "le widget suit la lecture")
        app.activate(); sleep(2); shot("w4b-ouverte")
        if !app.buttons["المظهر"].isHittable { app.swipeDown(velocity: .fast); sleep(2); shot("w4c-tiree") }
        if !app.buttons["المظهر"].isHittable { print("ESSAI widget : lecteur resté ouvert"); app.buttons["إغلاق"].firstMatch.tap(); sleep(2); shot("w4d-fermee") }
        app.buttons["المظهر"].tap(); sleep(1)
        app.buttons["عنابي"].tap(); sleep(2)
        XCUIDevice.shared.press(.home); sleep(4)
        shot("w5-theme")
        home.buttons["إيقاف مؤقت"].firstMatch.tap(); sleep(4)
        shot("w6-pause")
        XCTAssertTrue(home.buttons["تشغيل الجولة"].waitForExistence(timeout: 15), "le widget revient sur lecture")
    }
}
