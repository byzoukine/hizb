import AVFoundation
import XCTest
@testable import Hizb

/// Les pannes qui obligeaient à fermer l'app : le service audio d'iOS redémarre, ou le serveur des tilawat ne répond pas.
@MainActor
final class RecoveryTests: XCTestCase {
    private func wait(_ what: String, _ seconds: Double, _ p: Player, _ ready: () -> Bool) async throws {
        let end = Date().addingTimeInterval(seconds)
        while !ready() {
            if Date() > end { XCTFail("Trop long : \(what). temps \(p.time), lecture \(p.isPlaying), message \(p.library.message ?? "aucun")"); throw CancellationError() }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
    }
    private func sound(_ seconds: Double) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("panne-\(UUID().uuidString).wav")
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)!, n = Int(seconds * 44_100)
        let b = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(n))!
        b.frameLength = AVAudioFrameCount(n)
        for i in 0..<n { b.floatChannelData![0][i] = Float(0.2 * sin(2 * .pi * 300 * Double(i) / 44_100)) }
        try AVAudioFile(forWriting: url, settings: format.settings).write(from: b)
        return url
    }

    func testServicesReset() async throws {
        let library = Library(), player = Player(library: library), all = Quran.bounds(60)
        let p = try await library.addPassage(try sound(60), name: "panne", from: all.lowerBound, to: all.upperBound)
        defer { player.stop(); library.deletePassage(p) }
        player.open(60, at: 20, plan: [Piece(passage: p.id, from: p.from, to: p.to)], inTour: false)
        try await wait("départ", 15, player) { player.isPlaying && player.time > 21 }
        // Pendant la lecture : elle reprend seule, au même endroit.
        var at = player.time
        NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        try await wait("reprise", 15, player) { player.isPlaying && player.time > at + 1 }
        XCTAssertLessThan(player.time, at + 6); XCTAssertNil(library.message)
        // En pause : rien ne part tout seul, et le bouton lecture marche.
        player.pause(); at = player.time
        NotificationCenter.default.post(name: AVAudioSession.mediaServicesWereResetNotification, object: nil)
        try await Task.sleep(nanoseconds: 800_000_000)
        XCTAssertFalse(player.isPlaying)
        player.play()
        try await wait("lecture après pause", 15, player) { player.isPlaying && player.time > at + 1 }
        XCTAssertLessThan(player.time, at + 6)
    }

    func testFailedItem() async throws {
        let library = Library(), player = Player(library: library), all = Quran.bounds(60)
        let p = try await library.addPassage(try sound(60), name: "panne", from: all.lowerBound, to: all.upperBound)
        defer { player.stop(); library.deletePassage(p); library.message = nil }
        player.open(60, at: 10, plan: [Piece(passage: p.id, from: p.from, to: p.to)], inTour: false)
        try await wait("départ", 15, player) { player.isPlaying && player.time > 11 }
        // En ligne, sinon le message parle à raison de la connexion.
        library.startMonitoring()
        try await wait("réseau", 10, player) { library.online }
        let at = player.time, broken = NSError(domain: AVFoundationErrorDomain, code: -11819)
        player.failed(broken)
        try await wait("nouvel essai", 15, player) { player.isPlaying && player.time > at + 1 }
        XCTAssertNil(library.message)
        player.failed(broken)
        XCTAssertFalse(player.isPlaying)
        XCTAssertFalse(try XCTUnwrap(library.message).contains("الاتصال"), "La connexion n'y est pour rien.")
        try await Task.sleep(nanoseconds: 300_000_000)
        XCTAssertTrue(try String(contentsOf: Journal.file, encoding: .utf8).contains("-11819"))
    }

    /// Le serveur des tilawat est en panne et le hizb n'est pas sur l'iPhone : la récitation se télécharge et la lecture part.
    func testServerDown() async throws {
        let library = Library(), player = Player(library: library)
        library.startMonitoring()
        try await wait("réseau", 10, player) { library.online }
        let found = (1...60).reversed().lazy.filter { library.files[$0] == nil }.compactMap { h in
            library.allRemoteDakheel.first { Quran.bounds(h).contains($0.from) && Quran.bounds(h).contains($0.to) }.map { (h, $0) }
        }.first
        let (n, tilawa) = try XCTUnwrap(found), range = Quran.bounds(n)
        Library.otherServer = "https://127.0.0.1:9/"
        defer { Library.otherServer = nil; player.stop() }
        player.open(n, plan: [Piece(passage: tilawa.id, from: range.lowerBound, to: range.upperBound)], inTour: false)
        try await wait("récitation de secours", 90, player) { player.isPlaying && player.time > 0.5 }
        XCTAssertNil(library.message); XCTAssertNotNil(library.files[n])
        XCTAssertTrue(player.spans.allSatisfy { $0.piece.passage == nil })
        XCTAssertGreaterThan(player.verse(at: player.duration - 5), range.lowerBound + 3, "Les repères des versets sont là.")
    }
}
