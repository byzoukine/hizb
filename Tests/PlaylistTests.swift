import AVFoundation
import XCTest
@testable import Hizb

@MainActor
final class PlaylistTests: XCTestCase {
    private var library: Library!
    private var player: Player!
    private let keys = ["baseDraw", "qatamiDraw", "dakheelDraw", "haramDraw", "mineDraw", "listShuffle", "listLoop", "listContinues", "favorites"]

    override func setUp() async throws {
        for k in keys { UserDefaults.standard.removeObject(forKey: k) }
        library = Library(); library.startMonitoring(); player = Player(library: library)
        try await wait("connexion", 10) { self.library.online }
    }
    override func tearDown() async throws { player.stop(); for k in keys { UserDefaults.standard.removeObject(forKey: k) } }

    private func wait(_ what: String, _ seconds: Double, _ ready: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !ready() {
            if Date() > end {
                XCTFail("Trop long : \(what). hizb \(String(describing: player?.hizb)) morceau \(player?.track?.id ?? "-") temps \(player?.time ?? -1)/\(player?.duration ?? -1) joue \(player?.isPlaying ?? false) charge \(player?.loadingKey ?? "-") message \(library?.message ?? "-")")
                throw CancellationError()
            }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }
    private func set(_ k: String, _ on: Bool) { UserDefaults.standard.set(on, forKey: k) }
    private func only(_ on: String...) { for k in ["baseDraw", "qatamiDraw", "dakheelDraw", "haramDraw", "mineDraw"] { set(k, on.contains(k)) } }

    func testQatamiCatalog() {
        XCTAssertEqual(Qatami.shared.byID.count, 158)
        for h in 1...60 {
            var v = Quran.bounds(h).lowerBound
            for p in Qatami.shared.parts[h - 1] {
                XCTAssertEqual(p.from, v); v = p.to + 1
                let m = p.marks!
                XCTAssertEqual(m.count, p.to - p.from + 1); XCTAssertEqual(m[0], 0)
                XCTAssertTrue(zip(m, m.dropFirst()).allSatisfy { $0 < $1 } && m.last! < p.end, "\(p.id)")
                XCTAssertNotNil(p.slice(p.from, p.to))
            }
            XCTAssertEqual(v, Quran.bounds(h).upperBound + 1)
        }
        XCTAssertEqual(Pack.remote.count, 114)
    }

    /// Chaque réglage : le hizb est toujours complet, dans l'ordre, et sans source désactivée.
    func testDrawSettings() {
        func plans(_ n: Int, _ check: (Int, [Piece]) -> Void) {
            for h in 1...60 { for _ in 0..<n {
                let p = player.makePlan(h)
                XCTAssertEqual(p.first?.from, Quran.bounds(h).lowerBound); XCTAssertGreaterThanOrEqual(p.last!.to, Quran.bounds(h).upperBound)
                XCTAssertTrue(zip(p, p.dropFirst()).allSatisfy { $0.to + 1 == $1.from }, "hizb \(h)")
                for x in p { if let id = x.passage { XCTAssertNotNil(library.passage(id)?.slice(x.from, x.to), "\(x)") } }
                check(h, p)
            } }
        }
        let qt: (Piece) -> Bool = { $0.passage?.hasPrefix(Qatami.prefix) == true }
        only("baseDraw"); plans(3) { _, p in XCTAssertEqual(p.count, 1); XCTAssertNil(p[0].passage) }
        only("qatamiDraw"); plans(3) { h, p in XCTAssertTrue(p.allSatisfy(qt)); XCTAssertEqual(p.count, Qatami.shared.parts[h - 1].count) }
        only(); plans(2) { _, p in XCTAssertEqual(p.count, 1); XCTAssertNil(p[0].passage) }
        var a = 0, b = 0
        only("baseDraw", "qatamiDraw"); plans(20) { h, p in
            for x in p where h != 0 { if qt(x) { a += 1 } else { b += 1 } }
            for part in Qatami.shared.parts[h - 1] { XCTAssertEqual(p.filter { $0.from <= part.to && $0.to >= part.from }.count, 1, "voix coupée au milieu d'une sourate") }
        }
        print("ESSAI القطامي \(a) morceaux, récitation \(b)"); XCTAssertGreaterThan(a, 500); XCTAssertGreaterThan(b, 300)
        var dk = 0, base = 0
        only("dakheelDraw", "qatamiDraw"); plans(10) { _, p in base += p.filter { $0.passage == nil }.count; dk += p.filter { $0.passage?.hasPrefix("dk:") == true }.count }
        XCTAssertEqual(base, 0); XCTAssertGreaterThan(dk, 100)
        // Récitation coupée : elle ne comble que là où aucune tilawa ne commence.
        only("dakheelDraw"); let first = library.candidates.first { $0.from == Quran.bounds(Quran.hizb(of: $0.from)).lowerBound }
        if let f = first { for _ in 0..<30 { XCTAssertNotNil(player.makePlan(Quran.hizb(of: f.from)).first?.passage) } }
    }

    /// Les vrais fichiers ont bien la durée prévue (une étiquette dans le MP3 la fausserait).
    func testQatamiFiles() async throws {
        let ids = ["qt:1:0", "qt:29:0", "qt:58:0", "qt:59:0", "qt:60:0", "qt:60:27"] + [75, 72, 89].compactMap { s in Qatami.shared.byID.values.first { Quran.place($0.from).surah == s }?.id }
        let pieces = ids.map { id in let p = Qatami.shared.byID[id]!; return Piece(passage: id, from: p.from, to: p.to) }
        let out = await library.ensure(pieces)
        XCTAssertEqual(out.map(\.passage), ids)
        for id in ids {
            let p = Qatami.shared.byID[id]!, asset = AVURLAsset(url: library.url(of: p), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            let d = try await asset.load(.duration).seconds
            print("ESSAI \(id) durée \(d) prévue \(p.end)"); XCTAssertEqual(d, p.end, accuracy: 0.3)
        }
    }

    /// Khatma avec القطامي seul, sans que la récitation soit téléchargée.
    func testKhatmaWithQatami() async throws {
        only("qatamiDraw"); player.setScope([57, 58])
        player.open(58, inTour: true)
        try await wait("القطامي", 90) { self.player.isPlaying && self.player.hizb == 58 && self.player.time > 1.5 }
        XCTAssertTrue(player.spans.allSatisfy { $0.piece.passage?.hasPrefix("qt:") == true }); XCTAssertNil(library.files[58])
        for (i, s) in player.spans.enumerated().dropFirst() {
            player.seek(to: s.start - 2); XCTAssertEqual(player.verse(at: player.time), s.piece.from - 1)
            try await wait("raccord \(i)", 15) { self.player.time > s.start + 1 }
            XCTAssertEqual(player.verse(at: s.start + 0.2), s.piece.from)
        }
        let rounds = player.tour.rounds, key = player.currentKey
        XCTAssertTrue(key?.hasPrefix("qt:") == true); player.pause()
        // Reprise au même endroit après fermeture.
        let t = player.time; player.stop(); let again = Player(library: Library()); player = again; again.library.startMonitoring(); library = again.library
        try await wait("connexion", 10) { self.library.online }
        again.resumeTour(); try await wait("reprise", 40) { again.isPlaying }; XCTAssertEqual(again.time, t, accuracy: 2)
        // Fin du hizb : le suivant du محفوظ part tout seul.
        again.seek(to: again.duration - 40); try await wait("hizb suivant", 100) { again.hizb == 57 && again.time > 1 }; XCTAssertTrue(again.tour.done.contains(58) || again.tour.rounds > rounds)
        again.stop(); player.setScope(Set(1...60))
    }

    /// Favoris de toutes les sources, puis leur playlist : enchaînement, arrêt, répétition, mélange.
    func testFavoritesPlaylist() async throws {
        only("qatamiDraw"); player.setScope(Set(1...60)); player.open(60, inTour: true)
        try await wait("khatma", 90) { self.player.isPlaying && self.player.time > 1 }
        XCTAssertFalse(player.liked); player.toggleLike(); XCTAssertTrue(player.liked); let first = player.currentKey!
        player.seek(to: player.spans[2].start + 1); XCTAssertFalse(player.liked)
        player.pause(); let place = player.tour.time, plan = player.tour.plan
        let dk = library.keys(in: .dakheel).compactMap(library.track).filter { $0.to - $0.from < 12 }.min { $0.to - $0.from < $1.to - $1.from }!
        for k in [dk.id, "hm:\(Quran.verse(112, 1))-\(Quran.verse(112, 4))", "hm:\(Quran.verse(108, 1))-\(Quran.verse(108, 3))"] { library.toggleFavorite(k); XCTAssertNotNil(library.track(k), k) }
        XCTAssertEqual(library.favorites.count, 4); XCTAssertEqual(Library().favorites, library.favorites)
        let list = library.keys(in: .favorites); XCTAssertEqual(list.last, first)
        player.play(.favorites, keys: list)
        try await wait("Haram en ligne", 40) { self.player.track?.id == list[0] && self.player.time > 1.5 }
        XCTAssertNotNil(player.track?.stream); XCTAssertTrue(player.liked)
        XCTAssertEqual(player.tour.time, place); XCTAssertEqual(player.tour.plan, plan)
        try await wait("suite automatique", 60) { self.player.track?.id == list[1] && self.player.time > 1 }
        player.step(1); try await wait("Dakheel", 60) { self.player.track?.id == dk.id && self.player.isPlaying && self.player.time > 0.5 }
        print("ESSAI Dakheel \(dk.title), \(dk.detail), durée \(player.duration)")
        player.seek(to: player.duration - 3); try await wait("القطامي après le Dakheel", 60) { self.player.track?.id == first && self.player.time > 0.5 }
        // Dernier de la liste, sans répétition : arrêt.
        player.seek(to: player.duration - 2); try await wait("arrêt en fin de liste", 20) { !self.player.isPlaying }; XCTAssertEqual(player.track?.id, first)
        player.nextLoop(); XCTAssertEqual(player.loop, .all); player.play(); player.seek(to: player.duration - 2)
        try await wait("retour au début", 40) { self.player.track?.id == list[0] && self.player.time > 0.5 }
        player.nextLoop(); player.seek(to: player.duration - 2); try await Task.sleep(nanoseconds: 1_000_000_000)
        try await wait("répéter un seul", 40) { self.player.track?.id == list[0] && self.player.time > 0.3 && self.player.time < 5 }
        player.nextLoop(); XCTAssertEqual(player.loop, .off); player.continues = false; player.seek(to: player.duration - 2)
        try await wait("sans suite", 20) { !self.player.isPlaying }; XCTAssertEqual(player.track?.id, list[0])
        player.continues = true; player.toggleShuffle(); XCTAssertEqual(Set(player.queue!.order), Set(0..<4)); XCTAssertEqual(player.queue!.current, list[0])
        // La khatma n'a pas bougé.
        player.resumeTour(); try await wait("retour à la khatma", 60) { self.player.inTour && self.player.isPlaying && self.player.queue == nil }
        XCTAssertEqual(player.hizb, 60); XCTAssertEqual(player.time, place, accuracy: 2)
    }

    /// Un favori survit au téléchargement puis à l'effacement du fichier.
    func testKeysSurvive() async throws {
        let set = Recordings.dakheel!, item = set.items.filter { !$0.runs.isEmpty && $0.sz > 0 && !library.recordings(in: set.name).contains($0.u) }.min { $0.sz < $1.sz }!
        let key = "dk:\(item.u):\(item.runs[0].from)-\(item.runs[0].to)"
        XCTAssertTrue(library.track(key)!.pieces[0].passage!.hasPrefix("dk:"))
        library.downloadRecordings([item], of: set); try await wait("tilawa", 120) { self.library.packName == nil }
        XCTAssertFalse(library.track(key)!.pieces[0].passage!.hasPrefix("dk:")); XCTAssertTrue(library.keys(in: .dakheel).contains(key))
        for p in library.passages where p.source == item.u { library.deletePassage(p) }
        XCTAssertNotNil(library.track(key))
        for l in Playlist.allCases where l != .favorites && l != .mine { let k = library.keys(in: l); XCTAssertEqual(k.compactMap(library.track).count, k.count, l.rawValue); XCTAssertEqual(Set(k).count, k.count); print("ESSAI playlist \(l.title) : \(k.count)") }
        for bad in ["", "x", "base:", "base:5-1", "qt:0-9", "hm:3-4", "me:absent:1-7", "dk:absent:1-7"] { XCTAssertNil(library.track(bad), bad) }
        // Téléchargement définitif de القطامي, puis effacement.
        library.downloadQatami([60]); try await wait("القطامي hizb 60", 240) { self.library.packName == nil }
        XCTAssertNil(library.message); XCTAssertTrue(library.keptQatami(60)); XCTAssertTrue(Library().keptQatami(60))
        library.deleteQatami([60]); XCTAssertFalse(library.keptQatami(60))
    }

    /// Playlist de la récitation de base : le hizb manquant se télécharge puis part.
    func testBasePlaylist() async throws {
        let keys = library.keys(in: .base); player.play(.base, keys: keys, start: keys[58])
        try await wait("hizb 59", 420) { self.player.isPlaying && self.player.time > 1 }
        XCTAssertEqual(player.track?.title, "الحزب 59"); XCTAssertEqual(player.spans.count, 1); XCTAssertNil(player.spans[0].piece.passage)
        let before = player.stats.counts[59] ?? 0; player.seek(to: player.duration - 90)
        try await wait("hizb 60 prêt d'avance", 420) { self.library.files[60] != nil }
        player.seek(to: player.duration - 25); try await wait("hizb 60", 60) { self.player.hizb == 60 && self.player.time > 1 }; XCTAssertEqual(player.stats.counts[59], before + 1)
    }
}

final class WidgetStateTests: XCTestCase {
    func testPacking() {
        for s in [WidgetState(hizb: 60, surah: 114, done: 60, total: 60, playing: true, theme: 6), WidgetState(hizb: 1, surah: 1, done: 0, total: 1)] {
            XCTAssertEqual(WidgetState(packed: s.packed), s)
        }
        XCTAssertNil(WidgetState(packed: 0))
        XCTAssertEqual(WidgetState.names, Quran.shared.surahs.map(\.ar))
    }
}
