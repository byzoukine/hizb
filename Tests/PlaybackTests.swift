import AVFoundation
import SwiftUI
import XCTest
@testable import Hizb

@MainActor
final class PlaybackTests: XCTestCase {
    private func wait(_ what: String, _ seconds: Double, _ ready: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !ready() {
            if Date() > end { XCTFail("Trop long : \(what). \(state())"); throw CancellationError() }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    private var player: Player?
    private func state() -> String {
        guard let p = player else { return "" }
        return "ESSAI état : hizb \(String(describing: p.hizb)), lecture \(p.isPlaying), temps \(p.time)/\(p.duration), morceaux \(p.spans.count), message \(p.library.message ?? "aucun")"
    }

    /// Un son avec une seconde de silence avant et après.
    private func makeSound(_ voice: Double, level: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("essai-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let total = Int((voice + 2) * 44_100)
        let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(total))!
        buffer.frameLength = AVAudioFrameCount(total)
        for i in 0..<total {
            let t = Double(i) / 44_100
            buffer.floatChannelData![0][i] = t > 1 && t < voice + 1 ? Float(level * sin(2 * .pi * 300 * t)) : 0
        }
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        try file.write(from: buffer)
        return url
    }

    func testNumbering() {
        XCTAssertEqual(Quran.ayahCounts.reduce(0, +), 6236)
        for h in 1...60 {
            XCTAssertEqual(Quran.hizb(of: Quran.bounds(h).lowerBound), h)
            XCTAssertEqual(Quran.hizb(of: Quran.bounds(h).upperBound), h)
        }
        let p = Quran.place(Quran.verse(11, 6))
        XCTAssertEqual(p.surah, 11); XCTAssertEqual(p.ayah, 6)
        XCTAssertEqual(Quran.bounds(60).upperBound, 6236)
    }

    func testFonts() {
        for name in ["KFGQPCUthmanicScriptHAFS", "surah-name-v4", "ArefRuqaa-Bold", "Alexandria-Regular", "Alexandria-SemiBold"] {
            XCTAssertNotNil(UIFont(name: name, size: 20), name)
        }
    }

    func testContinuous() {
        let c = Continuous.shared
        XCTAssertEqual(c.hizbs.count, 60)
        for h in 1...60 {
            let cut = c.hizbs[h - 1]
            XCTAssertEqual(cut.marks.count, Quran.bounds(h).count)
            XCTAssertEqual(cut.parts.map(\.s), Quran.shared.hizb(h).parts.map(\.s))
            XCTAssertTrue(zip(cut.marks, cut.marks.dropFirst()).allSatisfy { $0 < $1 } && cut.marks.last! < cut.length)
        }
    }

    func testTour() {
        var t = Tour()
        t.scope = [58, 59, 60]
        XCTAssertEqual(t.next(after: 1), 58)
        t.done = [58, 60]
        XCTAssertEqual(t.next(after: 60), 59)
        t.done = [58, 59, 60]
        XCTAssertNil(t.next(after: 60))
    }

    /// Plusieurs morceaux pour les mêmes ayas : chacun doit sortir aussi souvent que les autres.
    func testDrawAmongSeveral() async throws {
        let library = Library(), player = Player(library: library)
        self.player = player
        for p in library.passages { library.deletePassage(p) }
        if library.files[59] == nil { library.download(59) }
        try await wait("téléchargement", 420) { library.files[59] != nil || library.message != nil }
        let low = Quran.bounds(59).lowerBound, high = Quran.bounds(59).upperBound
        let from = Quran.verse(78, 6), to = Quran.verse(78, 10)
        for count in 1...4 {
            try await library.addPassage(try makeSound(1, level: 0.1), name: "morceau \(count)", from: from, to: to)
            var hits: [String: Int] = [:], previous = "", same = 0
            let rounds = 1000
            UserDefaults.standard.set(false, forKey: "dakheelDraw")
            for _ in 0..<rounds {
                let plan = player.makePlan(59)
                // Toutes les ayas, dans l'ordre, sans trou ni doublon.
                XCTAssertEqual(plan.first?.from, low)
                XCTAssertEqual(plan.last?.to, high)
                XCTAssertTrue(zip(plan, plan.dropFirst()).allSatisfy { $0.to + 1 == $1.from })
                let name = plan.first { $0.passage != nil }?.passage.flatMap { library.passage($0)?.name } ?? "récitation"
                hits[name, default: 0] += 1
                if name == previous { same += 1 }
                previous = name
            }
            print("ESSAI tirage avec \(count) morceau(x) :", hits.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: ", "), "| deux fois de suite :", same)
            XCTAssertEqual(hits.count, count + 1)
            let expected = Double(rounds) / Double(count + 1)
            for n in hits.values { XCTAssertEqual(Double(n), expected, accuracy: 5 * expected.squareRoot()) }
        }
        // Un autre morceau, plus long, qui commence au même endroit, et un qui commence au milieu.
        try await library.addPassage(try makeSound(1, level: 0.1), name: "long", from: from, to: Quran.verse(78, 20))
        try await library.addPassage(try makeSound(1, level: 0.1), name: "milieu", from: Quran.verse(78, 8), to: Quran.verse(78, 12))
        var seen: Set<String> = []
        for _ in 0..<2000 {
            let plan = player.makePlan(59)
            XCTAssertTrue(zip(plan, plan.dropFirst()).allSatisfy { $0.to + 1 == $1.from } && plan.last?.to == high)
            plan.compactMap { $0.passage.flatMap { library.passage($0)?.name } }.forEach { seen.insert($0) }
        }
        print("ESSAI morceaux qui se chevauchent, tous sortis :", seen.sorted())
        XCTAssertEqual(seen.count, 6)

        // Vraie lecture : ce qui est joué correspond au tirage.
        var played: Set<String> = []
        for _ in 0..<40 where played.count < 4 {
            player.stop(); player.open(59, inTour: false)
            try await wait("ouverture", 60) { player.hizb == 59 && player.isPlaying }
            if let i = player.spans.firstIndex(where: { $0.piece.passage != nil }) {
                player.seek(to: player.spans[i].start + 0.3)
                if let name = player.currentPassage?.name { played.insert(name) }
            }
        }
        print("ESSAI morceaux réellement joués :", played.sorted())
        XCTAssertGreaterThanOrEqual(played.count, 4)
        player.stop()
        for p in library.passages { library.deletePassage(p) }
    }

    /// Les statistiques enregistrées par les versions d'avant doivent être conservées.
    func testStats() throws {
        let today = Stats.key(Date()), old = Stats.key(Stats.day(9))
        let json = "{\"days\":{\"\(today)\":1200,\"\(old)\":600},\"counts\":{\"5\":3}}"
        // Ancien format exact : un dictionnaire à clés entières.
        var s = try JSONDecoder().decode(Stats.self, from: Data(json.utf8))
        XCTAssertEqual(s.counts[5], 3)
        XCTAssertEqual(s.oldRounds, -1)
        s.oldRounds = 2
        s.heard(5); s.heard(7, on: old)
        let week = s.summary(.week), month = s.summary(.month), all = s.summary(.all)
        XCTAssertEqual(week.seconds, 1200); XCTAssertEqual(week.before, 600)
        XCTAssertEqual(week.counts, [5: 1])
        XCTAssertEqual(month.seconds, 1800); XCTAssertEqual(month.completed, 2); XCTAssertEqual(month.activeDays, 2)
        XCTAssertEqual(all.counts, [5: 4, 7: 1]); XCTAssertEqual(all.rounds, 2)
        XCTAssertEqual(s.streak, 1); XCTAssertEqual(month.longest, 1)
        s.days[Stats.key(Stats.day(1))] = 90
        XCTAssertEqual(s.streak, 2); XCTAssertEqual(s.summary(.week).longest, 2)
        XCTAssertEqual(s.weakest([5, 6, 7]), [6, 7, 5])
        XCTAssertEqual(s.bars(.week).count, 7); XCTAssertEqual(s.bars(.month).count, 30); XCTAssertEqual(s.bars(.year).count, 12)
        XCTAssertEqual(s.bars(.year).last?.now, true)
        XCTAssertEqual(try JSONDecoder().decode(Stats.self, from: JSONEncoder().encode(s)).log, s.log)
    }

    func testPack() {
        let pack = Pack.haram
        XCTAssertEqual(pack.surahs.map(\.s), Array(1...114))
        XCTAssertEqual(Set(pack.surahs.map(\.file)).count, 114)
        let old = "{\"id\":\"a\",\"name\":\"b\",\"file\":\"c.mp3\",\"from\":8,\"to\":293,\"start\":0.5,\"end\":7000,\"level\":-20}"
        XCTAssertNil(try JSONDecoder().decode(Passage.self, from: Data(old.utf8)).group)
    }

    func testTyping() {
        XCTAssertEqual(seconds("1:05:30"), 3930)
        XCTAssertEqual(seconds("65:30"), 3930)
        XCTAssertEqual(seconds("٦٥:٣٠"), 3930)
        XCTAssertNil(seconds("abc")); XCTAssertNil(seconds("1:")); XCTAssertNil(seconds("-3"))
    }

    /// Un ancien morceau, sans instants, reste lisible et inchangé.
    func testOldPassage() throws {
        let json = "{\"id\":\"a\",\"name\":\"b\",\"file\":\"c.mp3\",\"from\":8,\"to\":293,\"start\":0.5,\"end\":7000,\"level\":-20}"
        var p = try JSONDecoder().decode(Passage.self, from: Data(json.utf8))
        XCTAssertNil(p.cuts)
        XCTAssertEqual(p.crossed, [2, 3, 4, 5])
        XCTAssertEqual(p.segments, [8...293])
        p.cuts = [3: 3000]
        let third = Quran.bounds(3).lowerBound
        XCTAssertEqual(p.segments, [8...(third - 1), third...293])
        XCTAssertEqual(p.slice(8, third - 1)?.end, 3000)
        XCTAssertEqual(p.slice(third, 293)?.start, 3000)
        XCTAssertNil(p.slice(8, 100))
    }

    func testOpenings() {
        for s in Quran.shared.surahs { XCTAssertFalse(s.open.isEmpty) }
        for h in Quran.shared.hizbs where h.parts[0].a == 1 { XCTAssertEqual(Quran.shared.surahs[h.parts[0].s - 1].open, h.open) }
        XCTAssertEqual(Continuous.verse(at: 0, from: 8, to: 293), 8)
        XCTAssertEqual(Continuous.verse(at: 0.9999, from: 8, to: 293), 293)
    }

    func testDownloadPlayAndPassage() async throws {
        let library = Library(), player = Player(library: library)
        self.player = player
        // Hizb 59 : vrai téléchargement de l'audio continu.
        if library.files[59] == nil { library.download(59) }
        try await wait("téléchargement", 420) { library.files[59] != nil || library.message != nil }
        XCTAssertNil(library.message)
        let marks = try XCTUnwrap(library.marks(59))
        XCTAssertEqual(marks.count, Quran.bounds(59).count)
        XCTAssertEqual(marks, marks.sorted())
        let file = try XCTUnwrap(library.files[59])
        let real = try await AVURLAsset(url: file).load(.duration).seconds
        print("ESSAI durée du hizb 59 :", real, "dernier repère :", marks.last!)
        XCTAssertGreaterThan(real, marks.last!)
        XCTAssertEqual(real, Continuous.shared.hizbs[58].length, accuracy: 0.15)

        player.open(59, inTour: false)
        try await wait("lecture", 60) { player.isPlaying && player.hizb == 59 }
        try await wait("les premières secondes", 40) { player.time > 2 }

        // Passage ajouté : silences coupés, tirage, reprise au bon verset.
        let from = Quran.verse(78, 6), to = Quran.verse(78, 10)
        try await library.addPassage(try makeSound(3, level: 0.1), name: "essai", from: from, to: to)
        let p = try XCTUnwrap(library.passages.last)
        print("ESSAI voix détectée de", p.start, "à", p.end, "niveau", p.level)
        XCTAssertEqual(p.start, 0.88, accuracy: 0.06)
        XCTAssertEqual(p.end, 4.35, accuracy: 0.06)

        var hits = 0, tries = 0
        while hits == 0 || hits == tries {
            tries += 1
            if tries > 40 { XCTFail("Le tirage ne varie pas : \(hits)/\(tries)"); break }
            player.stop()
            player.open(59, inTour: false)
            try await wait("ouverture", 60) { player.hizb == 59 }
            if player.spans.contains(where: { $0.piece.passage == p.id }) { hits += 1 }
        }
        print("ESSAI tirage :", hits, "/", tries)
        while !player.spans.contains(where: { $0.piece.passage == p.id }) {
            player.stop(); player.open(59, inTour: false)
            try await wait("ouverture", 60) { player.hizb == 59 }
        }
        XCTAssertEqual(player.spans.count, 3)
        let low = Quran.bounds(59).lowerBound
        let cut = marks[to + 1 - low] - marks[from - low]
        XCTAssertEqual(player.duration, real - cut + (p.end - p.start), accuracy: 0.3)
        XCTAssertEqual(player.spans[1].start, marks[from - low], accuracy: 0.05)

        // Traverser les deux raccords.
        player.seek(to: player.spans[1].start - 1)
        let t0 = Date()
        try await wait("raccords", 40) { player.time > player.spans[2].start + 1 }
        let expected = p.end - p.start + 2
        print("ESSAI raccords en", Date().timeIntervalSince(t0), "s, attendu", expected)
        XCTAssertLessThan(Date().timeIntervalSince(t0), expected + 1.5)

        // Fin du hizb, en boucle : mesure du blanc.
        player.repeats = true
        player.seek(to: player.duration - 12)
        try await Task.sleep(nanoseconds: 8_000_000_000)
        try await wait("reprise", 20) { player.time > 0.6 && player.time < 8 }
        print("ESSAI boucle reprise, position", player.time, "écoutes", player.stats.counts[59] ?? 0)
        XCTAssertTrue(player.isPlaying)

        // Position retrouvée après une pause dans la tournée.
        player.repeats = false
        player.continueTourHere()
        player.seek(to: 100)
        player.pause()
        XCTAssertEqual(player.tour.time, 100, accuracy: 0.5)
        player.stop()
        let again = Player(library: library)
        XCTAssertEqual(again.tour.hizb, 59)
        again.resumeTour()
        try await wait("reprise de la tournée", 20) { again.hizb == 59 }
        XCTAssertEqual(again.time, 100, accuracy: 1.5)
        again.stop()
        library.deletePassage(p)
    }

    /// La sourate affichée change pendant le hizb, et un morceau à cheval sur deux hizbs se coupe au bon endroit.
    func testZSurahAndCuts() async throws {
        let library = Library(), player = Player(library: library)
        self.player = player
        for p in library.passages { library.deletePassage(p) }
        for h in [59, 60] where library.files[h] == nil {
            library.download(h)
            try await wait("téléchargement \(h)", 420) { library.files[h] != nil || library.message != nil }
        }
        player.open(59, inTour: true)
        try await wait("ouverture", 60) { player.hizb == 59 }
        player.pause()
        let marks = try XCTUnwrap(library.marks(59)), low = Quran.bounds(59).lowerBound
        var shown: [Int] = []
        for s in 78...86 {
            player.seek(to: marks[Quran.verse(s, 1) - low] + 1)
            shown.append(player.surah.id)
            XCTAssertEqual(Quran.place(player.verse(at: player.time)).ayah, 1)
            if s > 78 { XCTAssertEqual(player.surah(at: marks[Quran.verse(s, 1) - low] - 1).id, s - 1) }
        }
        print("ESSAI sourates affichées pendant le hizb 59 :", shown)
        XCTAssertEqual(shown, Array(78...86))
        player.stop()

        // Du début de la sourate 86 (hizb 59) à la fin de la 88 (hizb 60), un creux de silence au milieu.
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("long-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!
        let total = 20 * 44_100, buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(20 * 44_100))!
        buffer.frameLength = AVAudioFrameCount(total)
        for i in 0..<total {
            let t = Double(i) / 44_100
            buffer.floatChannelData![0][i] = t > 7.9 && t < 8.3 ? 0 : Float(0.1 * sin(2 * .pi * 300 * t))
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: buffer)
        let p = try await library.addPassage(url, name: "المقطع الطويل", from: Quran.verse(86, 1), to: Quran.verse(88, 26))
        XCTAssertEqual(p.crossed, [60])
        let edge = Quran.bounds(60).lowerBound
        // Sans instant : tel quel, il déborde sur le hizb suivant et n'existe pas dans le hizb 60.
        XCTAssertTrue((0..<200).contains { _ in player.makePlan(59).last?.to == p.to })
        XCTAssertFalse((0..<200).contains { _ in player.makePlan(60).contains { $0.passage != nil } })
        do { try await library.setCut(p.id, hizb: 60, at: 19.9); XCTFail("Instant impossible accepté") } catch {}
        try await library.setCut(p.id, hizb: 60, at: 8.6)
        let cut = try XCTUnwrap(library.passage(p.id)?.cuts?[60])
        print("ESSAI instant donné 8.6, calé sur", cut)
        XCTAssertTrue(cut > 7.9 && cut < 8.3)
        XCTAssertTrue((0..<200).allSatisfy { _ in player.makePlan(59).last?.to == edge - 1 })
        XCTAssertTrue((0..<200).contains { _ in player.makePlan(60).first?.passage == p.id })
        // Lecture du hizb 60 avec la deuxième moitié du morceau.
        for _ in 0..<40 {
            player.stop(); player.open(60, inTour: false)
            try await wait("ouverture", 60) { player.hizb == 60 }
            if player.spans.first?.piece.passage == p.id { break }
        }
        XCTAssertEqual(player.spans.first?.piece.passage, p.id)
        XCTAssertEqual(player.spans.first?.length ?? 0, (library.passage(p.id)?.end ?? 0) - cut, accuracy: 0.05)
        print("ESSAI moitié jouée dans le hizb 60 :", player.spans.first?.length ?? 0, "s")
        player.stop()
        XCTAssertNotNil(Library().passage(p.id)?.cuts?[60])

        // Laisse de quoi photographier les écrans.
        try await library.addPassage(try makeSound(30, level: 0.1), name: "البقرة كاملة", from: Quran.verse(2, 1), to: Quran.verse(2, 286))
        var s = Stats()
        for i in 0..<45 where i % 6 != 4 { s.days[Stats.key(Stats.day(i))] = Double(600 + (i * 977) % 3200) }
        for i in 0..<40 { s.heard((i * 7) % 60 + 1, on: Stats.key(Stats.day(i / 2))) }
        UserDefaults.standard.set(try JSONEncoder().encode(s), forKey: "stats")
        var t = Tour()
        t.hizb = 59; t.verse = Quran.verse(81, 1); t.done = [1, 2, 3, 57, 58]
        UserDefaults.standard.set(try JSONEncoder().encode(t), forKey: "tour")
    }

    /// Catalogue du Dakheel : lu en entier, passages cohérents.
    func testDakheelCatalog() throws {
        let set = try XCTUnwrap(Recordings.dakheel)
        let sorted = set.items.filter { !$0.runs.isEmpty }
        print("ESSAI dakheel : \(set.items.count) tilawat, \(sorted.count) classées, \(set.unsorted.count) à classer")
        XCTAssertGreaterThan(sorted.count, 150); XCTAssertTrue(set.items.allSatisfy { $0.y >= 1430 })
        for r in sorted { for run in r.runs { XCTAssertLessThanOrEqual(run.from, run.to); XCTAssertTrue((1...6236).contains(run.to)) } }
        XCTAssertFalse(set.touching([60]).isEmpty)
    }

    /// Un vrai téléchargement d'une tilawa du Dakheel, puis son tirage dans la composition du hizb.
    func testDakheelDownload() async throws {
        let set = try XCTUnwrap(Recordings.dakheel)
        let item = try XCTUnwrap(set.items.filter { !$0.runs.isEmpty && $0.sz > 0 }.min { $0.sz < $1.sz })
        let library = Library()
        let before = library.passages.count
        library.downloadRecordings([item], of: set)
        let end = Date().addingTimeInterval(120)
        while library.packName != nil && Date() < end { try await Task.sleep(nanoseconds: 300_000_000) }
        let added = library.passages.filter { $0.source == item.u }
        print("ESSAI dakheel téléchargé \(item.u) \(item.t) : \(added.map { "\($0.name) \($0.start)–\($0.end)" }) message \(library.message ?? "aucun")")
        XCTAssertEqual(library.passages.count, before + item.runs.count)
        XCTAssertFalse(added.isEmpty)
        for p in added { XCTAssertLessThan(p.start, p.end); XCTAssertEqual(p.group, set.name) }
        for p in added { library.deletePassage(p) }
    }

    /// Un passage pris au milieu d'une nuit entière : seule sa part du fichier arrive, et elle se lit.
    func testPartOfNight() async throws {
        let set = try XCTUnwrap(Recordings.dakheel), parts = set.items.filter { $0.bytes != nil }
        XCTAssertFalse(parts.isEmpty)
        for r in parts { XCTAssertEqual(r.bytes?.count, r.sz, r.u); XCTAssertEqual(r.runs.count, 1, r.u); XCTAssertTrue(set.url(r).lastPathComponent.hasSuffix(".mp3")) }
        XCTAssertEqual(Set(set.items.map(\.u)).count, set.items.count, "Un identifiant par tilawa.")
        // La plus petite, et une part d'une nuit à débit variable : sa durée ne se devine pas d'après son début.
        for item in [parts.min { $0.sz < $1.sz }!, try XCTUnwrap(set.byID["taraweeh-3056.1"])] { try await part(item) }
    }

    private func part(_ item: Recording) async throws {
        let library = Library(), run = item.runs[0]
        let id = Library.remotePrefix + item.u + ":0"
        let out = await library.ensure([Piece(passage: id, from: run.from, to: run.to)])
        XCTAssertEqual(out.first?.passage, id, "La part n'est pas arrivée.")
        let file = library.url(of: try XCTUnwrap(library.passage(id)))
        XCTAssertEqual(try Data(contentsOf: file).count, item.sz)
        let length = try await AVURLAsset(url: file, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]).load(.duration).seconds
        print("ESSAI part \(item.u) : \(item.sz) octets, \(length) s, passage \(run.start)–\(run.end)")
        XCTAssertGreaterThan(length, run.end - 1); XCTAssertLessThan(length, run.end + 8)
    }

    /// Images de l'écran verrouillé et du bouton, pour les regarder.
    func testArtwork() throws {
        try FileManager.default.createDirectory(atPath: "/tmp/captures", withIntermediateDirectories: true)
        for (i, h) in [(0, 12), (1, 7), (3, 45), (5, 60)] {
            let r = ImageRenderer(content: CoverArt(hizb: h, surah: Quran.shared.surahs[17], theme: Theme.at(i)))
            r.scale = 2
            try XCTUnwrap(r.uiImage?.pngData()).write(to: URL(fileURLWithPath: "/tmp/captures/verrou-\(i).png"))
        }
        for active in [false, true] {
            let r = ImageRenderer(content: Medal(icon: active ? "pause.fill" : "play.fill", label: "", active: active) {}
                .padding(20).background(Theme.at(0).bg).environment(\.theme, Theme.at(0)))
            r.scale = 2
            try XCTUnwrap(r.uiImage?.pngData()).write(to: URL(fileURLWithPath: "/tmp/captures/bouton-\(active).png"))
        }
    }

    /// En ligne, une tilawa du Dakheel non téléchargée peut être tirée, puis est récupérée avant la lecture.
    func testDakheelOnline() async throws {
        let library = Library()
        library.startMonitoring()
        try await Task.sleep(nanoseconds: 1_000_000_000)
        print("ESSAI en ligne : \(library.online), candidats \(library.candidates.count), dont Dakheel \(library.candidates.filter { $0.id.hasPrefix(Library.remotePrefix) }.count)")
        XCTAssertTrue(library.online)
        let p = try XCTUnwrap(library.candidates.filter { $0.id.hasPrefix(Library.remotePrefix) }.min { $0.to - $0.from < $1.to - $1.from })
        let out = await library.ensure([Piece(passage: p.id, from: p.from, to: p.to)])
        let got = try XCTUnwrap(library.passage(p.id))
        print("ESSAI récupéré \(p.name) : \(out.first?.passage ?? "remplacé") voix \(got.start)–\(got.end) niveau \(got.level)")
        XCTAssertEqual(out.first?.passage, p.id)
        XCTAssertTrue(FileManager.default.fileExists(atPath: library.url(of: got).path))
        XCTAssertLessThan(got.end, 100_000)
    }

    /// Case décochée : plus aucune tilawa du Dakheel dans le tirage.
    func testDakheelOff() {
        let library = Library()
        UserDefaults.standard.set(false, forKey: "dakheelDraw")
        defer { UserDefaults.standard.removeObject(forKey: "dakheelDraw") }
        XCTAssertFalse(library.candidates.contains { $0.id.hasPrefix(Library.remotePrefix) || $0.group == Recordings.dakheel?.name })
    }
}
