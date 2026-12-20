import XCTest

final class ScreensTests: XCTestCase {
    private func shot(_ name: String) throws {
        try XCUIScreen.main.screenshot().pngRepresentation.write(to: URL(fileURLWithPath: "/tmp/captures/\(name).png"))
    }

    /// Ferme la page du dessus : celles de derrière ont aussi leur bouton.
    private func close(_ app: XCUIApplication) {
        app.buttons.matching(NSPredicate(format: "label == 'إغلاق'")).allElementsBoundByIndex.first { $0.isHittable }?.tap()
        sleep(1)
    }

    func testScreens() throws {
        let app = XCUIApplication()
        app.launch()
        sleep(3)
        try shot("1-accueil")
        app.buttons["المظهر"].tap(); sleep(1)
        try shot("2-themes")
        app.swipeUp(); sleep(1)
        try shot("2b-icones")
        app.terminate(); app.launch(); sleep(3)
        app.buttons["المظهر"].tap(); sleep(1)
        app.buttons["ورق المصحف"].tap(); sleep(1)
        app.swipeDown(velocity: .fast); sleep(1)
        try shot("3-papier")
        app.buttons["المظهر"].tap(); sleep(1)
        app.buttons["سيف وان"].tap(); sleep(1)
        app.swipeDown(velocity: .fast); sleep(1)
        app.buttons["الإحصائيات"].tap(); sleep(2)
        try shot("4-stats")
        app.buttons["30 يومًا"].tap(); sleep(1)
        try shot("4b-mois")
        app.swipeUp(); sleep(1)
        try shot("4c-grille")
        app.swipeDown(); app.swipeDown(); sleep(1)
        app.buttons["خيارات"].tap(); sleep(1)
        app.buttons["تصفير الإحصائيات"].firstMatch.tap(); sleep(1)
        try shot("4d-confirmation")
        app.alerts.buttons["إلغاء"].tap(); sleep(1)
        app.buttons["محفوظي"].tap(); sleep(1)
        try shot("5-mahfoudi")
        app.buttons["تعديل"].tap(); sleep(1)
        try shot("6-taadil")
        app.buttons["bidayat"].firstMatch.tap(); sleep(1)
        app.buttons.matching(NSPredicate(format: "identifier BEGINSWITH 'bidaya-'")).firstMatch.tap(); sleep(2)
        try shot("6c-instant")
        close(app)
        if app.buttons["تم"].exists { app.buttons["تم"].tap(); sleep(1) }
        app.buttons.matching(identifier: "bidayat").element(boundBy: 1).tap(); sleep(1)
        try shot("6b-debuts")
        app.buttons["bidaya-3"].tap(); sleep(2)
        let field = app.textFields["lahza"]
        field.tap(); field.typeText("0:12\n"); sleep(1)
        app.buttons["الحزب 3 يبدأ هنا"].tap(); sleep(3)
        try shot("6d-marque")
        app.buttons["تم"].tap(); sleep(1)
        app.buttons["إضافة مقطع"].tap(); sleep(1)
        try shot("7-ajout")
        // Les listes doivent défiler jusqu'au bout.
        app.buttons["choix-0"].tap(); sleep(1)
        let last = app.buttons["surah-114"]
        for _ in 0..<25 where !(last.exists && last.isHittable) { app.swipeUp(velocity: .fast) }
        XCTAssertTrue(last.isHittable, "La liste des sourates ne défile pas")
        try shot("7b-sourates")
        for _ in 0..<25 where !(app.buttons["surah-2"].exists && app.buttons["surah-2"].isHittable) { app.swipeDown(velocity: .fast) }
        app.buttons["surah-2"].tap(); sleep(1)
        app.buttons["choix-3"].tap(); sleep(1)
        try shot("7c-ayas")
        for _ in 0..<25 where !(app.buttons["ayah-60"].exists && app.buttons["ayah-60"].isHittable) { app.swipeDown() }
        app.buttons["ayah-60"].tap(); sleep(1)
        XCTAssertEqual(app.buttons["choix-3"].value as? String, "60")
        try shot("7d-choisi")
        close(app)
        for _ in 0..<4 { for t in ["الختمة", "الإحصائيات", "محفوظي", "تعديل"] { app.buttons[t].firstMatch.tap() } }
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
        let resume = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'متابعة' OR label BEGINSWITH 'ابدأ'")).firstMatch
        guard resume.waitForExistence(timeout: 5) else { throw XCTSkip("Aucun hizb téléchargé") }
        resume.tap()
        _ = app.buttons["إيقاف مؤقت"].firstMatch.waitForExistence(timeout: 60)
        sleep(2)
        try shot("9-lecteur")
        XCUIDevice.shared.press(.home); sleep(4)
        app.activate(); sleep(2)
        try shot("10-retour")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// La carte « جامع الدخيل » et sa liste, par hizb et à classer.
    func testDakheel() throws {
        let app = XCUIApplication()
        app.launch()
        sleep(3)
        app.buttons["تعديل"].tap(); sleep(2)
        try shot("6-taadil-dakheel")
        let choisir = app.buttons["اختيار حسب الحزب، أو تصنيف تلاوات"]
        XCTAssertTrue(choisir.waitForExistence(timeout: 5))
        choisir.tap(); sleep(2)
        try shot("6e-dakheel-ahzab")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'غير مصنفة'")).firstMatch.tap(); sleep(2)
        try shot("6f-dakheel-a-classer")
        app.buttons.matching(NSPredicate(format: "label BEGINSWITH '2. '")).firstMatch.tap(); sleep(1)
        try shot("6g-dakheel-baqara")
        let tel = app.buttons["تنزيل وتحديد الآيات"].firstMatch
        if tel.exists {
            tel.tap()
            _ = app.staticTexts["تحديد الآيات"].waitForExistence(timeout: 60)
            sleep(2)
            try shot("6h-dakheel-classer")
        }
    }
}
