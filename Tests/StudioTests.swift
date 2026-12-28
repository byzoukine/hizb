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
