import AVFoundation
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
            let rounds = 2000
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
            try await wait("ouverture", 20) { player.hizb == 59 && player.isPlaying }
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
        try await wait("lecture", 20) { player.isPlaying && player.hizb == 59 }
        try await Task.sleep(nanoseconds: 4_000_000_000)
        print("ESSAI position après 4 s :", player.time)
        XCTAssertGreaterThan(player.time, 2)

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
            try await wait("ouverture", 20) { player.hizb == 59 }
            if player.spans.contains(where: { $0.piece.passage == p.id }) { hits += 1 }
        }
        print("ESSAI tirage :", hits, "/", tries)
        while !player.spans.contains(where: { $0.piece.passage == p.id }) {
            player.stop(); player.open(59, inTour: false)
            try await wait("ouverture", 20) { player.hizb == 59 }
        }
        XCTAssertEqual(player.spans.count, 3)
        let low = Quran.bounds(59).lowerBound
        let cut = marks[to + 1 - low] - marks[from - low]
        XCTAssertEqual(player.duration, real - cut + (p.end - p.start), accuracy: 0.3)
        XCTAssertEqual(player.spans[1].start, marks[from - low], accuracy: 0.05)

        // Traverser les deux raccords.
        player.seek(to: player.spans[1].start - 1)
        let t0 = Date()
        try await wait("raccords", 20) { player.time > player.spans[2].start + 1 }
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
}
