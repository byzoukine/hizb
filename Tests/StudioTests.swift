import AVFoundation
import XCTest
@testable import Hizb

@MainActor
final class StudioTests: XCTestCase {
    private func folder() throws -> URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("studio-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }
    private func tone(_ seconds: Double, rate: Double, level: Float = 0.25) -> [Float] {
        (0..<Int(seconds * rate)).map { level * Float(sin(2 * .pi * 300 * Double($0) / rate)) }
    }
    private func feed(_ c: Capture, _ s: [Float]) { s.withUnsafeBufferPointer { c.take($0) } }

    /// App fermée en pleine prise : le fichier n'est jamais refermé, la prise doit revenir puis être compressée.
    func testCrashRecovery() async throws {
        let dir = try folder(), raw = dir.appendingPathComponent("prise.caf")
        let c = try Capture(raw, rate: 44_100)
        feed(c, [Float](repeating: 0, count: 88_200)); feed(c, tone(3, rate: 44_100))
        XCTAssertEqual(try XCTUnwrap(Capture.length(of: raw)), 5, accuracy: 0.001)
        XCTAssertEqual(Double(try AVAudioFile(forReading: raw).length) / 44_100, 5, accuracy: 0.01)
        try Data([1, 2]).write(to: dir.appendingPathComponent("tmp-x.m4a"))
        let store = StudioStore(folder: dir)
        XCTAssertEqual(store.takes.count, 1)
        XCTAssertEqual(store.takes[0].duration, 3, accuracy: 0.01)
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("tmp-x.m4a").path))
        for _ in 0..<100 where store.takes[0].file.hasSuffix(".caf") { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(store.takes[0].file.hasSuffix(".m4a"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: raw.path))
        let packed = try AVAudioFile(forReading: store.url(of: store.takes[0]))
        XCTAssertEqual(packed.fileFormat.settings[AVFormatIDKey] as? UInt32, kAudioFormatAppleLossless)
        XCTAssertEqual(Double(packed.length) / packed.processingFormat.sampleRate, 5, accuracy: 0.05)
        // Relancé, le studio retrouve la même prise, une seule fois.
        XCTAssertEqual(StudioStore(folder: dir).takes, store.takes)
    }

    func testLevels() throws {
        let c = try Capture(try folder().appendingPathComponent("n.caf"), rate: 48_000)
        feed(c, tone(2, rate: 48_000, level: 0.001))
        XCTAssertEqual(c.now.level, 0)
        feed(c, tone(1, rate: 48_000, level: 0.5))
        XCTAssertGreaterThan(c.now.level, 0.7); XCTAssertFalse(c.now.hot)
        c.hold(true); feed(c, tone(1, rate: 48_000)); XCTAssertEqual(c.now.seconds, 3, accuracy: 0.001)
        c.hold(false); feed(c, tone(1, rate: 48_000, level: 1))
        XCTAssertTrue(c.now.hot); XCTAssertEqual(c.now.advice, .loud)
        c.close()
    }

    /// Stéréo : le canal le plus fort est gardé. Puis renommer, relire, effacer.
    func testImport() async throws {
        let dir = try folder(), src = dir.appendingPathComponent("سورة.wav"), format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
        do {
            let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 88_200)!; b.frameLength = 88_200
            for i in 0..<88_200 { b.floatChannelData![0][i] = 0.01; b.floatChannelData![1][i] = 0.5 * Float(sin(2 * .pi * 300 * Double(i) / 44_100)) }
            try AVAudioFile(forWriting: src, settings: format.settings).write(from: b)
        }
        let store = StudioStore(folder: dir.appendingPathComponent("s"))
        let brought = await store.bring(src), t = try XCTUnwrap(brought)
        XCTAssertEqual(t.name, "سورة"); XCTAssertEqual(t.duration, 2, accuracy: 0.05)
        let f = try AVAudioFile(forReading: store.url(of: t)), b = AVAudioPCMBuffer(pcmFormat: f.processingFormat, frameCapacity: AVAudioFrameCount(f.length))!
        try f.read(into: b)
        XCTAssertEqual(f.processingFormat.channelCount, 1)
        XCTAssertEqual((0..<Int(b.frameLength)).map { abs(b.floatChannelData![0][$0]) }.max()!, 0.5, accuracy: 0.02)
        let bars = await StudioAudio.peaks(store.url(of: t), from: 0, count: 84)
        XCTAssertEqual(bars.count, 84); XCTAssertGreaterThan(bars.min()!, 0.5)
        store.rename(t.id, "  الملك "); XCTAssertEqual(StudioStore(folder: dir.appendingPathComponent("s")).takes.first?.name, "الملك")
        store.delete(t); XCTAssertTrue(store.takes.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(of: t).path))
        let bad = dir.appendingPathComponent("x.mp3"); try Data("rien".utf8).write(to: bad)
        let none = await store.bring(bad); XCTAssertNil(none); XCTAssertNotNil(store.message)
    }
}

/// Le chemin complet d'une prise : rendu studio, coupe, versets, tirage, export. Et le nouveau tirage du lecteur.
@MainActor
final class StudioDeskTests: XCTestCase {
    private func voice(_ seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("voix-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 1)!, n = Int(seconds * 48_000)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n {
            let t = Double(i) / 48_000, on = t > 1 && t < seconds - 1 && t.truncatingRemainder(dividingBy: 0.6) < 0.45
            let tone = (1...8).reduce(0.0) { $0 + sin(2 * .pi * 140 * Double($1) * t) / Double($1) }
            b.floatChannelData![0][i] = Float((on ? 0.12 * tone : 0) + Double.random(in: -0.0008...0.0008))
        }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: b)
        return url
    }

    func testTakeToDraw() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("desk-\(UUID().uuidString)", isDirectory: true)
        let store = StudioStore(folder: dir), library = Library(), player = Player(library: library), desk = StudioDesk()
        let brought = await store.bring(try voice(8)), t = try XCTUnwrap(brought)
        desk.prepare(store.url(of: t), t)
        await desk.settle()
        XCTAssertNil(desk.failure); XCTAssertNil(desk.progress)
        let first = try XCTUnwrap(desk.ready), a = try XCTUnwrap(desk.analysis)
        XCTAssertTrue(a.voiced); XCTAssertEqual(a.start, 0.8, accuracy: 0.4)
        let measured = try await SoundProfile.measure(first.studio)
        XCTAssertGreaterThan(measured.level, -26)
        // Un réglage changé en plein calcul : seul le dernier compte.
        store.edit(t.id) { $0.sound = StudioSound(space: .haram, amount: 56) }
        desk.prepare(store.url(of: t), store.takes[0])
        store.edit(t.id) { $0.sound = StudioSound(space: .cabine, amount: 45); $0.cut = [2, 6] }
        desk.prepare(store.url(of: t), store.takes[0])
        await desk.settle()
        let last = try XCTUnwrap(desk.ready)
        XCTAssertTrue(last.key.hasPrefix("cabine")); XCTAssertEqual(last.start, 2)
        let file = try AVAudioFile(forReading: last.studio)
        XCTAssertEqual(file.processingFormat.channelCount, 2)
        XCTAssertGreaterThan(Double(file.length) / 48_000, 4)

        // Versets, tirage, puis autre son sans perdre le morceau.
        let from = Quran.verse(112, 1), to = Quran.verse(112, 4)
        let made = try await store.publish(t.id, last, from: from, to: to, library: library, player: player), p = try XCTUnwrap(made)
        XCTAssertTrue(library.candidates.contains { $0.id == p.id })
        XCTAssertEqual(p.from, from)
        XCTAssertEqual(StudioStore(folder: dir).takes[0].passage, p.id)
        store.edit(t.id) { $0.sound = StudioSound(space: .studio, amount: 20) }
        desk.prepare(store.url(of: t), store.takes[0])
        await desk.settle()
        let again = try await store.publish(t.id, try XCTUnwrap(desk.ready), from: from, to: to, library: library, player: player)
        XCTAssertEqual(again?.id, p.id); XCTAssertNotEqual(again?.file, p.file)
        XCTAssertFalse(FileManager.default.fileExists(atPath: library.url(of: p).path))

        for format in [StudioAudio.Format.aac, .wav] {
            let out = dir.appendingPathComponent(format == .wav ? "x.wav" : "x.m4a")
            try await StudioAudio.transcode(try XCTUnwrap(desk.ready).studio, to: out, format)
            let f = try AVAudioFile(forReading: out)
            XCTAssertEqual(f.fileFormat.channelCount, 2)
            if format == .wav { XCTAssertEqual(f.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int, 24) }
        }
        if let now = library.passage(p.id) { library.deletePassage(now) }
        desk.close()
        XCTAssertNil(desk.ready)
    }

    /// Le bouton rafraîchir : même verset, autre voix ; et un message quand il n'y a rien d'autre.
    /// Rouvrir une prise : le son déjà calculé est là tout de suite. Un autre réglage le refait, une prise effacée l'emporte.
    func testKept() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("garde-\(UUID().uuidString)", isDirectory: true)
        let store = StudioStore(folder: dir), brought = await store.bring(try voice(8)), t = try XCTUnwrap(brought)
        store.edit(t.id) { $0.sound = StudioSound(space: .mosquee, amount: 58) }
        let one = StudioDesk()
        one.prepare(store.url(of: t), store.takes[0]); XCTAssertNotNil(one.progress)
        await one.settle()
        let first = try XCTUnwrap(one.ready), bytes = try Data(contentsOf: first.studio)
        one.close()
        // App fermée puis rouverte : rien en mémoire, et le ménage du lancement est passé.
        Kept.sweep()
        let two = StudioDesk(), began = Date()
        two.prepare(store.url(of: t), StudioStore(folder: dir).takes[0])
        XCTAssertNil(two.progress, "Aucune attente à la réouverture."); XCTAssertEqual(two.ready, first)
        XCTAssertLessThan(Date().timeIntervalSince(began), 0.3)
        XCTAssertEqual(try Data(contentsOf: first.studio), bytes)
        XCTAssertEqual(two.analysis?.start, one.analysis?.start); XCTAssertEqual(two.analysis?.voiced, true)
        let listener = StudioListener()
        listener.open(first.studio, from: 0)
        XCTAssertTrue(listener.ready); XCTAssertGreaterThan(listener.duration, 4)
        // Autre réglage : refait, gardé à son tour, et l'ancien fichier disparaît.
        store.edit(t.id) { $0.sound = StudioSound(space: .cabine, amount: 45) }
        two.prepare(store.url(of: t), store.takes[0]); XCTAssertNotNil(two.progress)
        await two.settle()
        let second = try XCTUnwrap(two.ready)
        XCTAssertTrue(second.key.hasPrefix("cabine")); XCTAssertEqual(Kept.find(t.id)?.key, second.key)
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.studio.path))
        two.close()
        store.delete(store.takes[0])
        XCTAssertNil(Kept.find(t.id)); XCTAssertFalse(FileManager.default.fileExists(atPath: second.studio.path))
    }

    /// Quitter la page pendant le calcul : il continue, et la page rouverte le retrouve.
    func testLeaveWhileComputing() async throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("quitte-\(UUID().uuidString)", isDirectory: true)
        let store = StudioStore(folder: dir), brought = await store.bring(try voice(8)), t = try XCTUnwrap(brought)
        let desk = StudioDesk.of(t.id)
        desk.users = 1; desk.prepare(store.url(of: t), t); desk.users = 0
        XCTAssertTrue(StudioDesk.of(t.id) === desk)
        await desk.settle(); StudioDesk.release(t.id)
        XCTAssertFalse(StudioDesk.of(t.id) === desk); XCTAssertNotNil(Kept.find(t.id))
        StudioDesk.release(t.id); Kept.forget(t.id)
    }

    func testRedraw() async throws {
        let library = Library(), player = Player(library: library)
        for p in library.passages { library.deletePassage(p) }
        for k in ["dakheelDraw", "haramDraw", "qatamiDraw"] { UserDefaults.standard.set(false, forKey: k) }
        UserDefaults.standard.set(true, forKey: "mineDraw"); UserDefaults.standard.set(true, forKey: "baseDraw")
        defer { for k in ["dakheelDraw", "haramDraw", "qatamiDraw", "mineDraw", "baseDraw"] { UserDefaults.standard.removeObject(forKey: k) } }
        let all = Quran.bounds(60), url = try voice(12)
        let one = try await library.addPassage(url, name: "un", from: all.lowerBound, to: all.upperBound)
        player.open(60, plan: [Piece(passage: one.id, from: all.lowerBound, to: all.upperBound)], inTour: false)
        for _ in 0..<100 where !player.isPlaying { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertTrue(player.isPlaying)
        player.pause()
        player.seek(to: player.duration / 2)
        try await Task.sleep(nanoseconds: 700_000_000)
        let at = player.time, before = player.verse(at: at)
        if library.files[60] == nil {
            // Sans la récitation de fond sur l'appareil, aucune autre voix : on le dit, et la lecture ne bouge pas.
            player.redraw()
            XCTAssertNotNil(library.message); library.message = nil
        }
        let two = try await library.addPassage(url, name: "deux", from: all.lowerBound, to: all.upperBound)
        player.redraw()
        for _ in 0..<100 where player.currentPassage?.id != two.id && player.loadingKey != nil { try await Task.sleep(nanoseconds: 100_000_000) }
        XCTAssertNotEqual(player.currentPassage?.id, one.id)
        player.pause()
        // Un hizb entier tient ici en 12 s : dans un morceau, on compare les secondes (l'app recule de 2 s exprès) ; dans la récitation, les versets.
        if player.currentPassage?.id == two.id { XCTAssertEqual(player.time, at - 1, accuracy: 2.5) }
        else { XCTAssertEqual(Double(player.verse(at: player.time)), Double(before), accuracy: 2) }
        XCTAssertGreaterThan(player.time, player.duration * 0.2)
        player.stop()
        for p in library.passages { library.deletePassage(p) }
    }
}
