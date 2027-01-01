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
        app.launchArguments = ["-iconFollows", "NO"]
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
        for _ in 0..<4 { for t in ["الختمة", "الإحصائيات", "محفوظي", "القوائم", "تعديل"] { app.buttons[t].firstMatch.tap() } }
        app.buttons["الختمة"].firstMatch.tap(); sleep(1)
        app.swipeUp(); sleep(1)
        try shot("8-liste")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Télécharge le premier hizb s'il le faut, puis lecteur, nouveau tirage et passage d'un hizb à l'autre.
    func testPlayer() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-iconFollows", "NO"]
        app.launch()
        sleep(2)
        let resume = app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'متابعة' OR label BEGINSWITH 'ابدأ' OR label BEGINSWITH 'تنزيل واستماع'")).firstMatch
        XCTAssertTrue(resume.waitForExistence(timeout: 5))
        resume.tap(); sleep(3); try shot("9-attente")
        if !app.buttons["إيقاف مؤقت"].firstMatch.waitForExistence(timeout: 200) { try shot("9-bloque"); XCTFail("La lecture n'a pas démarré") }
        if app.buttons["mini"].waitForExistence(timeout: 5) { app.buttons["mini"].tap() }
        sleep(2)
        try shot("9-lecteur")
        // Nouveau tirage, puis passage au hizb suivant pris en plein mouvement.
        app.buttons["تلاوة أخرى"].firstMatch.tap(); sleep(3); try shot("9b-rafraichi")
        let ok = app.alerts.buttons["حسنًا"]
        if ok.exists { ok.tap(); sleep(1) }
        app.buttons["الحزب التالي"].firstMatch.tap(); try shot("9c-passage"); sleep(3); try shot("9d-suivant")
        // Glisser l'arche vers la droite ramène au précédent ; vers le bas, la feuille se ferme toujours.
        let l = app.coordinate(withNormalizedOffset: CGVector(dx: 0.25, dy: 0.3)), r = app.coordinate(withNormalizedOffset: CGVector(dx: 0.8, dy: 0.3))
        l.press(forDuration: 0.05, thenDragTo: r); try shot("9e-glisse"); sleep(3); try shot("9f-precedent")
        app.swipeDown(velocity: .fast); sleep(2)
        XCTAssertFalse(app.buttons["تلاوة أخرى"].exists, "Le lecteur doit se fermer vers le bas")
        try shot("9g-ferme")
        XCUIDevice.shared.press(.home); sleep(4)
        app.activate(); sleep(2)
        try shot("10-retour")
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// القوائم, favoris, lecteur d'une playlist, et القطامي dans تعديل.
    func testPlaylists() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-iconFollows", "NO"]
        app.launch(); sleep(3)
        app.buttons["القوائم"].firstMatch.tap(); sleep(1); try shot("20-listes")
        app.buttons["المفضلة"].firstMatch.tap(); sleep(1); try shot("21-favoris-vide")
        app.buttons["رجوع إلى القوائم"].tap(); sleep(1)
        app.buttons["الحرم المكي"].firstMatch.tap(); sleep(1); try shot("22-haram")
        app.buttons.matching(identifier: "track").firstMatch.tap(); sleep(9); try shot("23-haram-joue")
        app.buttons["إضافة إلى المفضلة"].firstMatch.tap(); sleep(1)
        app.buttons["mini"].tap(); sleep(2); try shot("24-lecteur-liste")
        app.swipeDown(velocity: .fast); sleep(2); try shot("24b-ferme")
        app.buttons["رجوع إلى القوائم"].tap(); sleep(1); try shot("25-listes-joue")
        app.buttons["المفضلة"].firstMatch.tap(); sleep(1); try shot("26-favoris")
        app.buttons["رجوع إلى القوائم"].tap(); sleep(1); app.buttons["جامع الدخيل"].firstMatch.tap(); sleep(1); try shot("27-dakheel")
        app.buttons["تعديل"].firstMatch.tap(); sleep(1); try shot("28-taadil")
        app.switches.firstMatch.coordinate(withNormalizedOffset: CGVector(dx: 0.09, dy: 0.5)).tap(); sleep(1); try shot("29-taadil-base")
        app.swipeUp(); sleep(1); try shot("30-taadil-bas")
        let shelf = app.buttons.matching(NSPredicate(format: "label CONTAINS 'ناصر القطامي'")).allElementsBoundByIndex.last { $0.isHittable }
        shelf?.tap(); sleep(1); try shot("31-qatami")
        app.swipeDown(velocity: .fast); sleep(1)
        let light = XCUIApplication(); light.launchArguments = ["-theme", "3"]; light.launch(); sleep(3)
        light.buttons["القوائم"].firstMatch.tap(); sleep(1); try shot("32-listes-clair")
        XCTAssertEqual(light.state, .runningForeground)
    }

    /// Le studio : page, conseils, puis une courte prise avec le micro du simulateur s'il répond.
    func testStudio() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-iconFollows", "NO", "-theme", "1"]
        app.launch(); sleep(3)
        app.buttons["الاستوديو"].firstMatch.tap(); sleep(1); try shot("40-studio")
        app.buttons["نصائح"].tap(); sleep(1); try shot("41-conseils"); close(app)
        app.buttons["ابدأ التسجيل"].firstMatch.tap(); sleep(2)
        let allow = XCUIApplication(bundleIdentifier: "com.apple.springboard").alerts.buttons.element(boundBy: 1)
        if allow.waitForExistence(timeout: 10) { try shot("42-permission"); allow.tap() }
        sleep(8); try shot("43-prise")
        if app.buttons["إنهاء التسجيل"].firstMatch.exists {
            app.buttons["تعديل"].firstMatch.tap(); sleep(1); try shot("44-barre")
            app.buttons["إنهاء التسجيل"].firstMatch.tap(); sleep(1)
            app.buttons["الاستوديو"].firstMatch.tap(); sleep(3); try shot("45-ecoute")
            let play = app.buttons["تشغيل"].firstMatch
            _ = play.waitForExistence(timeout: 5)
            for _ in 0..<40 where !play.isEnabled { sleep(1) }
            try shot("45b-pret")
            app.swipeUp(); sleep(1); try shot("45c-bas")
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'الصدى' AND label CONTAINS '%'")).firstMatch.tap(); sleep(1); try shot("45d-son")
            app.buttons["المسجد"].firstMatch.tap(); sleep(2); try shot("45e-mosquee")
            app.buttons["رجوع"].firstMatch.tap(); sleep(1)
            app.buttons.matching(NSPredicate(format: "label CONTAINS 'اخترها'")).firstMatch.tap(); sleep(1); try shot("45f-versets")
            close(app); try shot("46-liste")
            app.terminate(); app.launch(); sleep(3)
            app.buttons["الاستوديو"].firstMatch.tap(); sleep(1); app.swipeUp(); sleep(1)
            try shot("46a-prise-en-bas")
            app.buttons.matching(identifier: "take").firstMatch.tap(); sleep(2); try shot("46b-rouverte")
            let again = app.buttons["تشغيل"].firstMatch
            XCTAssertTrue(again.exists, "La prise se rouvre."); XCTAssertTrue(again.exists && again.isEnabled, "Le son gardé est prêt dès l'ouverture.")
            app.swipeUp(); sleep(1); try shot("46c-exports")
            let m4a = app.buttons.matching(NSPredicate(format: "label CONTAINS 'M4A'")).firstMatch
            XCTAssertTrue(m4a.exists && m4a.isEnabled, "On peut exporter sans nouveau calcul.")
            close(app)
            app.buttons["تعديل"].firstMatch.tap(); sleep(1); app.swipeUp(); sleep(1)
            app.buttons.matching(NSPredicate(format: "label BEGINSWITH 'مقاطعي'")).allElementsBoundByIndex.last { $0.isHittable }?.tap(); sleep(1); try shot("47-maqatii")
        }
        app.terminate(); app.launch(); sleep(3); app.buttons["الاستوديو"].firstMatch.tap(); sleep(1)
        app.buttons.matching(NSPredicate(format: "label CONTAINS 'استيراد ملف'")).firstMatch.tap(); sleep(4); try shot("41b-fichiers")
        let cancel = app.buttons.matching(NSPredicate(format: "label IN {'Cancel', 'إلغاء'}")).firstMatch
        XCTAssertTrue(cancel.waitForExistence(timeout: 60), "Le choix d'un fichier s'ouvre."); cancel.tap(); sleep(2)
        XCTAssertEqual(app.state, .runningForeground)
    }

    /// Sauvegarde dans « Fichiers », changement de thème, puis restauration : le thème d'avant doit revenir.
    func testBackup() throws {
        let app = XCUIApplication()
        app.launchArguments = ["-iconFollows", "NO"]
        app.launch(); sleep(3)
        func theme(_ name: String) { app.buttons["المظهر"].tap(); sleep(1); app.buttons[name].tap(); sleep(1); app.swipeDown(velocity: .fast); sleep(1) }
        func open() {
            app.buttons["الإحصائيات"].firstMatch.tap(); sleep(1)
            app.buttons["خيارات"].firstMatch.tap(); sleep(1); app.buttons["النسخ الاحتياطي والاستعادة"].tap(); sleep(1)
        }
        theme("ورق المصحف")
        open(); try shot("60-donnees")
        app.buttons.matching(NSPredicate(format: "label == 'إنشاء نسخة احتياطية' OR label == 'تحديث النسخة'")).firstMatch.tap()
        XCTAssertTrue(app.staticTexts["النسخة محفوظة"].waitForExistence(timeout: 20)); try shot("61-copie")
        close(app)
        app.buttons["الختمة"].firstMatch.tap(); sleep(1)
        theme("سيف وان"); try shot("62-autre-theme")
        open(); app.buttons["استعادة نسخة من مجلد آخر"].tap(); sleep(4); try shot("63-fichiers")
        let folder = app.cells.matching(NSPredicate(format: "label CONTAINS 'نسخة احتياطية'")).firstMatch
        // La première ouverture de « Fichiers » est lente sur un iPhone simulé tout neuf.
        let there = folder.waitForExistence(timeout: 90); try shot("63b-fichiers")
        if !there { print("ESSAI fichiers", app.debugDescription) }
        XCTAssertTrue(there)
        folder.tap(); sleep(2); try shot("64-dossier")
        let go = app.buttons.matching(NSPredicate(format: "label IN {'Open', 'فتح'}")).firstMatch
        XCTAssertTrue(go.waitForExistence(timeout: 5)); go.tap(); sleep(2); try shot("65-confirmer")
        app.alerts.buttons["استعادة"].tap()
        XCTAssertTrue(app.buttons["إغلاق التطبيق"].waitForExistence(timeout: 20)); try shot("66-pret")
        app.buttons["إغلاق التطبيق"].tap()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 20), "Le bouton ferme l'app.")
        app.launch(); sleep(3); try shot("67-restaure")
        app.buttons["المظهر"].tap(); sleep(1); try shot("68-theme-revenu")
        XCTAssertTrue(app.buttons["ورق المصحف"].isSelected, "Le thème de la copie doit revenir.")
        // Même chose sans passer par « Fichiers » : la copie posée dans le dossier de l'app.
        app.buttons["سيف وان"].tap(); sleep(1); app.swipeDown(velocity: .fast); sleep(1)
        open(); try shot("69-sur-place"); app.buttons["استعادة هذه النسخة"].tap(); sleep(1); try shot("69b-confirmer")
        app.alerts.buttons["استعادة"].tap()
        XCTAssertTrue(app.buttons["إغلاق التطبيق"].waitForExistence(timeout: 20))
        app.buttons["إغلاق التطبيق"].tap()
        XCTAssertTrue(app.wait(for: .notRunning, timeout: 20))
        app.launch(); sleep(3); app.buttons["المظهر"].tap(); sleep(1)
        XCTAssertTrue(app.buttons["ورق المصحف"].isSelected, "La copie sur place doit revenir aussi.")
    }
}
