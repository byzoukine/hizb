import XCTest
@testable import Hizb

@MainActor
final class BackupTests: XCTestCase {
    private let fm = FileManager.default

    /// Une installation factice : ses dossiers et ses réglages à elle.
    private func install(_ name: String) throws -> Backup {
        let root = fm.temporaryDirectory.appendingPathComponent("sauvegarde-\(UUID().uuidString)", isDirectory: true)
        let suite = "essai-\(name)-\(UUID().uuidString)"
        let b = Backup(support: root.appendingPathComponent("support"), documents: root.appendingPathComponent("documents"),
                       domain: suite, defaults: try XCTUnwrap(UserDefaults(suiteName: suite)))
        for d in [b.support, b.documents] { try fm.createDirectory(at: d, withIntermediateDirectories: true) }
        return b
    }
    private func write(_ text: String, _ path: String, in b: Backup) throws {
        let u = b.support.appendingPathComponent(path)
        try fm.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: u)
    }
    private func read(_ path: String, in b: Backup) -> String? { (try? Data(contentsOf: b.support.appendingPathComponent(path))).map { String(decoding: $0, as: UTF8.self) } }

    private func filled() throws -> Backup {
        let a = try install("ancienne")
        try write("son du morceau", "Recitations/passages/p1.m4a", in: a)
        try write("hizb 7", "Recitations/dossari-continu/07.mp3", in: a)
        try write("prise", "Studio/t1.m4a", in: a)
        try write("inutile", "Studio/tmp-x.m4a", in: a)
        let take = Take(id: "t1", name: "تلاوة", file: "t1.m4a", date: Date(), duration: 3, silence: 0)
        try JSONEncoder().encode([take]).write(to: a.support.appendingPathComponent("Studio/takes.json"))
        var tour = Tour(); tour.hizb = 12; tour.time = 34.5; tour.done = [10, 11]; tour.rounds = 3; tour.scope = Set(5...30)
        var stats = Stats(); stats.oldRounds = 3
        let p = Passage(id: "P1", name: "مقطع", file: "p1.m4a", from: 1, to: 7, start: 0, end: 20, level: -18, cuts: nil, group: "مجلدي")
        a.defaults.set(try JSONEncoder().encode(tour), forKey: "tour")
        a.defaults.set(try JSONEncoder().encode(stats), forKey: "stats")
        a.defaults.set(try JSONEncoder().encode([p]), forKey: "passages")
        a.defaults.set(["me:P1:1-7"], forKey: "favorites")
        a.defaults.set(3, forKey: "theme")
        a.defaults.set(false, forKey: "mineDraw")
        a.defaults.set(-19.25, forKey: "level-dossari-continu")
        a.defaults.set(Data([1]), forKey: "dakheelCache")
        return a
    }

    /// Copie posée à la main dans le dossier de l'app avec « Fichiers », parfois renommée.
    func testPlacedByHand() throws {
        let a = try filled(), b = try install("nouvelle")
        b.invite()
        XCTAssertTrue(fm.fileExists(atPath: b.documents.appendingPathComponent(Backup.hint).path)); XCTAssertNil(b.found())
        let info = try a.make()
        try fm.copyItem(at: a.kept, to: b.documents.appendingPathComponent(Backup.name + " 2"))
        let here = try XCTUnwrap(b.found())
        XCTAssertEqual(here.info, info)
        try b.prepare(here.url); b.apply()
        XCTAssertEqual(read("Recitations/passages/p1.m4a", in: b), "son du morceau")
        XCTAssertEqual(b.defaults.data(forKey: "tour"), a.defaults.data(forKey: "tour"))
        XCTAssertNotNil(b.found(), "La copie reste là.")
    }

    /// Le passage d'une installation à une autre : tout arrive, rien ne reste de la nouvelle.
    func testMove() throws {
        let a = try filled(), b = try install("nouvelle")
        try write("à remplacer", "Recitations/passages/autre.m4a", in: b)
        b.defaults.set(5, forKey: "theme"); b.defaults.set(true, forKey: "listShuffle")
        let info = try a.make()
        XCTAssertEqual([info.hizb, info.done, info.scope, info.passages, info.takes, info.favorites], [12, 2, 26, 1, 1, 1])
        XCTAssertEqual(info.files, 4)
        XCTAssertEqual(try Backup.peek(a.documents), info, "Le dossier qui contient la copie doit suffire.")

        try b.prepare(a.kept)
        XCTAssertEqual(read("Recitations/passages/autre.m4a", in: b), "à remplacer", "Rien ne change avant le prochain lancement.")
        b.apply()
        for path in ["Recitations/passages/p1.m4a", "Recitations/dossari-continu/07.mp3", "Studio/t1.m4a", "Studio/takes.json"] {
            XCTAssertNotNil(read(path, in: b), path); XCTAssertEqual(read(path, in: b), read(path, in: a), path)
        }
        XCTAssertNil(read("Recitations/passages/autre.m4a", in: b))
        XCTAssertNil(read("Studio/tmp-x.m4a", in: b))
        XCTAssertEqual(read("BeforeRestore/Recitations/passages/autre.m4a", in: b), "à remplacer")
        for k in ["tour", "stats", "passages"] { XCTAssertEqual(b.defaults.data(forKey: k), a.defaults.data(forKey: k), k) }
        XCTAssertEqual(b.defaults.stringArray(forKey: "favorites"), ["me:P1:1-7"])
        XCTAssertEqual(b.defaults.integer(forKey: "theme"), 3)
        XCTAssertEqual(b.defaults.object(forKey: "mineDraw") as? Bool, false)
        XCTAssertEqual(b.defaults.double(forKey: "level-dossari-continu"), -19.25)
        XCTAssertNil(b.defaults.object(forKey: "listShuffle")); XCTAssertNil(b.defaults.object(forKey: "dakheelCache"))
        let store = StudioStore(folder: b.support.appendingPathComponent("Studio"))
        XCTAssertEqual(store.takes.map(\.name), ["تلاوة"])
        // Relancée, l'app ne recommence pas.
        b.defaults.set(1, forKey: "theme"); b.apply()
        XCTAssertEqual(b.defaults.integer(forKey: "theme"), 1)
        // L'ancienne installation n'a pas bougé.
        XCTAssertEqual(read("Recitations/passages/p1.m4a", in: a), "son du morceau")
        XCTAssertEqual(a.defaults.integer(forKey: "theme"), 3)
    }

    /// Une copie à laquelle il manque un fichier est refusée, et rien ne change.
    func testIncomplete() throws {
        let a = try filled(), b = try install("nouvelle")
        try write("à garder", "Recitations/passages/autre.m4a", in: b)
        try a.make()
        try fm.removeItem(at: a.kept.appendingPathComponent("Recitations/passages/p1.m4a"))
        XCTAssertThrowsError(try b.prepare(a.kept))
        b.apply()
        XCTAssertEqual(read("Recitations/passages/autre.m4a", in: b), "à garder")
        XCTAssertThrowsError(try Backup.peek(b.documents))
    }

    /// App fermée au milieu de la mise en place : le lancement suivant finit le travail.
    func testInterrupted() throws {
        let a = try filled(), b = try install("nouvelle")
        try write("à remplacer", "Recitations/passages/autre.m4a", in: b)
        try write("à remplacer", "Studio/vieux.m4a", in: b)
        try a.make(); try b.prepare(a.kept)
        let wait = b.support.appendingPathComponent("Restore"), old = b.support.appendingPathComponent("BeforeRestore")
        try fm.createDirectory(at: old, withIntermediateDirectories: true)
        try fm.moveItem(at: b.support.appendingPathComponent("Recitations"), to: old.appendingPathComponent("Recitations"))
        try fm.moveItem(at: wait.appendingPathComponent("Recitations"), to: b.support.appendingPathComponent("Recitations"))
        try fm.moveItem(at: b.support.appendingPathComponent("Studio"), to: old.appendingPathComponent("Studio"))
        b.apply()
        XCTAssertEqual(read("Recitations/passages/p1.m4a", in: b), "son du morceau")
        XCTAssertEqual(read("Studio/t1.m4a", in: b), "prise")
        XCTAssertEqual(b.defaults.integer(forKey: "theme"), 3)
        XCTAssertFalse(fm.fileExists(atPath: wait.path))
    }

    /// Une deuxième copie remplace la première.
    func testTwice() throws {
        let a = try filled()
        try a.make()
        try write("nouveau", "Recitations/passages/p2.m4a", in: a)
        XCTAssertEqual(try a.make().files, 5)
        XCTAssertEqual(try fm.contentsOfDirectory(atPath: a.documents.path), [Backup.name])
    }
}
