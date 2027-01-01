import AVFoundation
import SwiftUI

/// Une récitation enregistrée ou importée dans le studio. Le fichier garde le son brut.
struct Take: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var file: String
    let date: Date
    /// Durée utile, sans le silence du début.
    let duration: Double
    /// Secondes de silence au début du fichier : elles serviront à mesurer le bruit de la pièce.
    let silence: Double
    /// Réglages du son. Rien : ceux d'origine.
    var sound: StudioSound?
    /// Début et fin gardés, en secondes dans le fichier. Rien : trouvés par l'analyse.
    var cut: [Double]?
    /// Le morceau de مقاطعي tiré de cette prise, une fois ses versets choisis.
    var passage: String?
    /// Son et coupe de ce morceau, pour savoir s'il faut le refaire.
    var mixed: String?
    var mixedStart: Double?
}

/// Les prises du studio, dans leur propre dossier, à côté des récitations.
@MainActor
final class StudioStore: ObservableObject {
    @Published private(set) var takes: [Take] = []
    @Published private(set) var importing = false
    /// Change seulement au début et à la fin : l'écran principal ne se redessine pas pendant la prise.
    @Published fileprivate(set) var recording = false
    @Published var message: String?
    let recorder = Recorder()
    private let folder: URL
    private var index: URL { folder.appendingPathComponent("takes.json") }
    private var packing = false

    init(folder: URL? = nil) {
        let fm = FileManager.default
        self.folder = folder ?? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Studio", isDirectory: true)
        try? fm.createDirectory(at: self.folder, withIntermediateDirectories: true)
        if let data = try? Data(contentsOf: index) {
            if let saved = try? JSONDecoder().decode([Take].self, from: data) { takes = saved }
            // Index illisible : mis de côté, jamais écrasé.
            else { try? fm.copyItem(at: index, to: self.folder.appendingPathComponent("takes-\(Int(Date().timeIntervalSince1970)).json")) }
        }
        try? fm.removeItem(at: StudioDesk.folder)
        if folder == nil { Kept.sweep() }
        recorder.store = self
        recover()
        pack()
    }

    func url(of t: Take) -> URL { folder.appendingPathComponent(t.file) }
    func fresh() -> URL { folder.appendingPathComponent(UUID().uuidString + ".caf") }

    private func persist() {
        do { try JSONEncoder().encode(takes).write(to: index, options: .atomic) }
        catch { message = "تعذر حفظ قائمة التسجيلات. تحقق من المساحة المتاحة." }
    }

    /// Après une fermeture brutale : efface les conversions inachevées, retrouve les prises jamais rangées.
    private func recover() {
        let fm = FileManager.default, known = Set(takes.map(\.file))
        for name in (try? fm.contentsOfDirectory(atPath: folder.path)) ?? [] {
            let file = folder.appendingPathComponent(name)
            if name.hasPrefix("tmp-") { try? fm.removeItem(at: file); continue }
            guard name.hasSuffix(".caf"), !known.contains(name) else { continue }
            // Déjà compressée, mais l'original n'a pas eu le temps d'être effacé.
            if known.contains(name.replacingOccurrences(of: ".caf", with: ".m4a")) { try? fm.removeItem(at: file); continue }
            if let total = Capture.length(of: file), total >= Recorder.lead + 0.7 { add(file, total: total, silence: Recorder.lead, name: "تسجيل مستعاد") }
        }
    }

    func edit(_ id: String, _ change: (inout Take) -> Void) {
        guard let i = takes.firstIndex(where: { $0.id == id }) else { return }
        var t = takes[i]
        change(&t)
        guard t != takes[i] else { return }
        takes[i] = t
        persist()
    }

    /// Le son choisi pour une prise sert aussi aux suivantes.
    static var usual: StudioSound {
        get { UserDefaults.standard.data(forKey: "studioSound").flatMap { try? JSONDecoder().decode(StudioSound.self, from: $0) } ?? StudioSound() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: "studioSound") }
    }

    // MARK: مقاطعي

    func passage(of t: Take, in library: Library) -> Passage? { t.passage.flatMap { library.passage($0) } }

    /// Met le rendu studio dans مقاطعي avec ses versets, ou remplace celui qui y est.
    @discardableResult
    func publish(_ id: String, _ render: StudioDesk.Render, from: Int, to: Int, library: Library, player: Player) async throws -> Passage? {
        guard let t = takes.first(where: { $0.id == id }) else { return nil }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".m4a")
        defer { try? FileManager.default.removeItem(at: tmp) }
        try await StudioAudio.transcode(render.studio, to: tmp, .aac)
        let old = passage(of: t, in: library)
        if let old, player.spans.contains(where: { $0.piece.passage == old.id }) { player.stop() }
        var done = old?.id
        if let old, old.from == from, old.to == to {
            if t.mixed != render.key { try await library.replaceAudio(old.id, with: tmp, shift: (t.mixedStart ?? render.start) - render.start) }
        } else {
            done = try await library.addPassage(tmp, name: t.name, from: from, to: to, move: true).id
            if let old { library.deletePassage(old) }
        }
        edit(id) { $0.passage = done; $0.mixed = render.key; $0.mixedStart = render.start }
        return done.flatMap { library.passage($0) }
    }

    @discardableResult
    func add(_ file: URL, total: Double, silence: Double, name: String? = nil) -> Take {
        let now = Date(), c = Calendar(identifier: .gregorian).dateComponents([.day, .month, .hour, .minute], from: now)
        let standard = "تلاوة \(c.day ?? 1)-\(c.month ?? 1) " + String(format: "%d.%02d", c.hour ?? 0, c.minute ?? 0)
        var t = Take(id: file.deletingPathExtension().lastPathComponent, name: name ?? standard, file: file.lastPathComponent,
                     date: now, duration: total - silence, silence: silence)
        t.sound = Self.usual
        takes.insert(t, at: 0)
        persist()
        return t
    }

    func rename(_ id: String, _ name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, let i = takes.firstIndex(where: { $0.id == id }), takes[i].name != clean else { return }
        takes[i].name = clean
        persist()
    }

    func delete(_ t: Take) {
        guard let now = takes.first(where: { $0.id == t.id }) else { return }
        takes.removeAll { $0.id == t.id }
        persist()
        try? FileManager.default.removeItem(at: url(of: now))
        Kept.forget(t.id)
    }

    /// Compresse sans perte (ALAC) les prises brutes, l'une après l'autre. En cas d'échec, l'original reste.
    func pack() {
        guard !packing, takes.contains(where: { $0.file.hasSuffix(".caf") }) else { return }
        packing = true
        let seen = Set(takes.map(\.id))
        Task {
            for t in takes where t.file.hasSuffix(".caf") {
                let raw = url(of: t), tmp = folder.appendingPathComponent("tmp-\(t.id).m4a"), done = folder.appendingPathComponent(t.id + ".m4a")
                let length = try? await StudioAudio.convert(raw, to: tmp)
                guard let length, abs(length - t.duration - t.silence) < 0.25, let i = takes.firstIndex(where: { $0.id == t.id }),
                      (try? FileManager.default.moveItem(at: tmp, to: done)) != nil else {
                    try? FileManager.default.removeItem(at: tmp)
                    continue
                }
                takes[i].file = done.lastPathComponent
                persist()
                try? FileManager.default.removeItem(at: raw)
            }
            packing = false
            if takes.contains(where: { !seen.contains($0.id) }) { pack() }
        }
    }

    /// Copie le son d'un fichier audio ou vidéo, en entier.
    @discardableResult
    func bring(_ source: URL) async -> Take? {
        guard !importing else { return nil }
        importing = true
        defer { importing = false }
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let id = UUID().uuidString, tmp = folder.appendingPathComponent("tmp-\(id).m4a"), dest = folder.appendingPathComponent(id + ".m4a")
        do {
            let length = try await StudioAudio.convert(source, to: tmp)
            guard length >= 0.5 else { throw AppError("الملف قصير جدًا.") }
            try FileManager.default.moveItem(at: tmp, to: dest)
            return add(dest, total: length, silence: 0, name: source.deletingPathExtension().lastPathComponent)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            message = (error as? AppError)?.errorDescription ?? "تعذرت قراءة هذا الملف. جرّب m4a أو mp3 أو wav."
            return nil
        }
    }

    /// Place libre sur l'iPhone, en octets.
    var free: Int64 {
        (try? folder.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
    }
}

/// Lecture et conversion des sons du studio : tout est rangé en mono 48 kHz, sans perte.
enum StudioAudio {
    static let rate = 48_000.0

    /// Lit le son par blocs, sans jamais garder le fichier entier en mémoire.
    private static func each(_ asset: AVAsset, _ track: AVAssetTrack, channels: Int, _ body: ([Float]) throws -> Void) throws {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? AppError("تعذرت قراءة الملف.") }
        var more = true
        while more {
            try autoreleasepool {
                guard let buffer = output.copyNextSampleBuffer() else { more = false; return }
                guard let block = CMSampleBufferGetDataBuffer(buffer) else { return }
                var samples = [Float](repeating: 0, count: CMBlockBufferGetDataLength(block) / 4)
                guard !samples.isEmpty else { return }
                CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 4, destination: &samples)
                try body(samples)
            }
        }
        if reader.status == .failed { throw reader.error ?? AppError("تعذرت قراءة الملف.") }
    }

    private static func open(_ url: URL) async throws -> (AVURLAsset, AVAssetTrack, Int) {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { throw AppError("لا يحتوي هذا الملف على صوت.") }
        let format = try await track.load(.formatDescriptions).first.flatMap { CMAudioFormatDescriptionGetStreamBasicDescription($0)?.pointee }
        return (asset, track, min(2, max(1, Int(format?.mChannelsPerFrame ?? 1))))
    }

    /// Écrit le son en ALAC 24 bits et rend sa durée. En stéréo, garde le canal le plus fort.
    static func convert(_ source: URL, to dest: URL) async throws -> Double {
        let (asset, track, channels) = try await open(source)
        return try await Task.detached(priority: .userInitiated) {
            var pick = 0
            if channels == 2 {
                var left = 0.0, right = 0.0
                try each(asset, track, channels: 2) { s in
                    for i in stride(from: 0, to: s.count - 1, by: 14) { left += Double(s[i] * s[i]); right += Double(s[i + 1] * s[i + 1]) }
                }
                if right > left * 1.5 { pick = 1 }
            }
            let file = try AVAudioFile(forWriting: dest, settings: [
                AVFormatIDKey: kAudioFormatAppleLossless, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVEncoderBitDepthHintKey: 24,
            ], commonFormat: .pcmFormatFloat32, interleaved: false)
            var frames = 0
            try each(asset, track, channels: channels) { s in
                let n = s.count / channels
                guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData?[0] else { return }
                b.frameLength = AVAudioFrameCount(n)
                for i in 0..<n { out[i] = s[i * channels + pick] }
                try file.write(from: b)
                frames += n
            }
            return Double(frames) / rate
        }.value
    }

    enum Format { case lossless, wav, aac }

    /// Écrit un son par blocs entrelacés. Le fichier est complet quand l'objet disparaît.
    final class Writer {
        private let file: AVAudioFile
        private let channels: Int
        init(_ url: URL, _ format: Format, channels: Int) throws {
            self.channels = channels
            var s: [String: Any] = [AVSampleRateKey: rate, AVNumberOfChannelsKey: channels]
            switch format {
            case .lossless: s[AVFormatIDKey] = kAudioFormatAppleLossless; s[AVEncoderBitDepthHintKey] = 24
            case .aac: s[AVFormatIDKey] = kAudioFormatMPEG4AAC; s[AVEncoderBitRateKey] = 160_000 * channels
            case .wav:
                s[AVFormatIDKey] = kAudioFormatLinearPCM; s[AVLinearPCMBitDepthKey] = 24
                s[AVLinearPCMIsFloatKey] = false; s[AVLinearPCMIsBigEndianKey] = false
            }
            file = try AVAudioFile(forWriting: url, settings: s, commonFormat: .pcmFormatFloat32, interleaved: false)
        }
        func write(_ s: [Float]) throws {
            let n = s.count / channels
            guard n > 0, let b = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(n)), let out = b.floatChannelData else { return }
            b.frameLength = AVAudioFrameCount(n)
            for c in 0..<channels { let o = out[c]; for i in 0..<n { o[i] = s[i * channels + c] } }
            try file.write(from: b)
        }
        func write(_ b: AVAudioPCMBuffer) throws { try file.write(from: b) }
    }

    /// Change le format d'un fichier déjà à 48 kHz : partage, qualité maximale, ou مقاطعي.
    static func transcode(_ source: URL, to dest: URL, _ format: Format) async throws {
        try await Task.detached(priority: .userInitiated) {
            try? FileManager.default.removeItem(at: dest)
            let input = try AVAudioFile(forReading: source), out = try Writer(dest, format, channels: Int(input.processingFormat.channelCount))
            guard let b = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 65_536) else { throw AppError("تعذر تجهيز الصوت.") }
            while input.framePosition < input.length {
                try input.read(into: b)
                if b.frameLength == 0 { break }
                try out.write(b)
            }
        }.value
    }

    /// Toute la prise en flottants, dans un fichier temporaire, pour le moteur.
    static func load(_ url: URL) async throws -> Samples {
        let (asset, track, _) = try await open(url)
        let length = try await track.load(.timeRange).duration.seconds
        return try await Task.detached(priority: .userInitiated) {
            let room = Int((length + 1) * rate), x = try Samples(count: room)
            var n = 0
            try each(asset, track, channels: 1) { s in
                for v in s where n < room { x.p[n] = v; n += 1 }
            }
            guard n > 4800 else { throw AppError("هذا التسجيل فارغ.") }
            x.shrink(to: n)
            return x
        }.value
    }

    /// Hauteur de l'onde en `count` barres, de 0 à 1.
    static func peaks(_ url: URL, from start: Double, count: Int) async -> [Float] {
        guard let (asset, track, _) = try? await open(url), let length = try? await track.load(.timeRange).duration.seconds, length > start else { return [] }
        return await Task.detached(priority: .userInitiated) {
            var out = [Float](repeating: 0, count: count), at = 0
            let first = Int(start * rate), width = max(1, (length - start) * rate / Double(count))
            try? each(asset, track, channels: 1) { s in
                for v in s {
                    if at >= first { let i = min(count - 1, Int(Double(at - first) / width)); out[i] = max(out[i], abs(v)) }
                    at += 1
                }
            }
            let top = max(out.max() ?? 0, 1e-6)
            return out.map { pow($0 / top, 0.7) }
        }.value
    }
}

/// Écrit le micro au fil de l'eau (CAF 24 bits, lisible même si l'app est fermée d'un coup) et mesure la voix.
final class Capture: @unchecked Sendable {
    enum Advice { case loud, far, good }
    struct State {
        var seconds = 0.0
        var level = 0.0
        var hot = false
        var advice: Advice?
        var failed = false
    }

    private static let headerSize = 68
    private let lock = NSLock()
    private let handle: FileHandle
    private let rate: Double
    private var state = State()
    private var frames = 0, paused = false, closed = false
    private var floorSum = 0.0, floorCount = 0, noise: Double?
    private var best = -99.0, warned = 0.0

    init(_ url: URL, rate: Double) throws {
        self.rate = rate
        guard FileManager.default.createFile(atPath: url.path, contents: Self.header(rate)) else { throw AppError("تعذر إنشاء ملف التسجيل.") }
        handle = try FileHandle(forWritingTo: url)
        try handle.seekToEnd()
    }

    /// En-tête CAF. La taille des données vaut −1 : « jusqu'à la fin du fichier ».
    private static func header(_ rate: Double) -> Data {
        var d = Data()
        func put<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.bigEndian) { d.append(contentsOf: $0) } }
        d.append(contentsOf: Array("caff".utf8)); put(UInt16(1)); put(UInt16(0))
        d.append(contentsOf: Array("desc".utf8)); put(Int64(32)); put(rate.bitPattern)
        d.append(contentsOf: Array("lpcm".utf8)); put(UInt32(2)); put(UInt32(3)); put(UInt32(1)); put(UInt32(1)); put(UInt32(24))
        d.append(contentsOf: Array("data".utf8)); put(Int64(-1)); put(UInt32(0))
        return d
    }

    /// Durée d'un fichier brut, même jamais refermé.
    static func length(of url: URL) -> Double? {
        guard let h = try? FileHandle(forReadingFrom: url), let head = try? h.read(upToCount: headerSize), head.count == headerSize,
              let size = try? h.seekToEnd() else { return nil }
        let bits = head[20..<28].reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        let rate = Double(bitPattern: bits)
        guard rate >= 8_000, rate <= 200_000 else { return nil }
        return Double((Int(size) - headerSize) / 3) / rate
    }

    var now: State { lock.lock(); defer { lock.unlock() }; return state }
    func hold(_ on: Bool) { lock.lock(); paused = on; if on { state.level = 0; state.hot = false }; lock.unlock() }
    func close() { lock.lock(); closed = true; try? handle.close(); lock.unlock() }

    func take(_ buffer: AVAudioPCMBuffer) {
        guard let data = buffer.floatChannelData?[0] else { return }
        take(UnsafeBufferPointer(start: data, count: Int(buffer.frameLength)))
    }

    func take(_ samples: UnsafeBufferPointer<Float>) {
        lock.lock()
        defer { lock.unlock() }
        guard !paused, !closed, !state.failed, !samples.isEmpty else { return }
        var bytes = [UInt8]()
        bytes.reserveCapacity(samples.count * 3)
        for s in samples {
            let v = Int32((max(-1, min(1, s)) * 8_388_607).rounded())
            bytes.append(UInt8(truncatingIfNeeded: v)); bytes.append(UInt8(truncatingIfNeeded: v >> 8)); bytes.append(UInt8(truncatingIfNeeded: v >> 16))
        }
        do { try handle.write(contentsOf: Data(bytes)) } catch { state.failed = true; return }
        var i = 0
        while i < samples.count { let n = min(2048, samples.count - i); measure(samples[i..<(i + n)]); i += n }
    }

    /// Mêmes règles que le studio web : bruit mesuré pendant le silence, puis niveau au-dessus de ce bruit.
    private func measure(_ part: Slice<UnsafeBufferPointer<Float>>) {
        var energy = 0.0, peak: Float = 0
        for s in part { energy += Double(s) * Double(s); peak = max(peak, abs(s)) }
        energy /= Double(part.count)
        frames += part.count
        let t = Double(frames) / rate, level = 10 * log10(energy + 1e-12)
        state.seconds = t
        if t < Recorder.lead {
            if t > 0.4 { floorSum += energy; floorCount += 1 }
            return
        }
        if noise == nil {
            let n = 10 * log10(floorSum / Double(max(1, floorCount)) + 1e-12)
            noise = n > -28 ? -45 : n
        }
        let floor = noise ?? -60
        state.level = max(min(1, max(0, (level - floor - 5) / (-14 - floor))), state.level * 0.8)
        state.hot = peak > 0.97
        best = max(best - 0.01, level)
        if peak > 0.97 { warned = t; state.advice = .loud }
        else if t > 8, best - floor < 20 { warned = t; state.advice = .far }
        else if warned > 0, t - warned > 3 { warned = 0; state.advice = .good }
    }
}

/// Le micro : son brut, sans traitement d'appel ni Bluetooth.
@MainActor
final class Recorder: ObservableObject {
    enum Phase { case idle, opening, on, paused }
    /// Silence demandé au début, en secondes.
    nonisolated static let lead = 2.0

    @Published private(set) var phase = Phase.idle
    @Published private(set) var state = Capture.State()
    @Published private(set) var notice: String?
    @Published private(set) var denied = false
    /// La prise qui vient d'être rangée, pour l'ouvrir.
    @Published var latest: Take?
    fileprivate weak var store: StudioStore?
    /// Entendre sa voix dans une salle, au casque filaire seulement.
    @Published private(set) var echo = false
    private var engine: AVAudioEngine?
    private var capture: Capture?
    private var file: URL?
    private var rate = 0.0
    private var ticker: Timer?
    private var ticks = 0
    private var observers: [NSObjectProtocol] = []

    var active: Bool { phase != .idle }
    /// Encore dans les deux secondes de silence.
    var listening: Bool { phase == .on && state.seconds < Self.lead }
    var voiceTime: Double { max(0, state.seconds - Self.lead) }

    func start() async {
        guard phase == .idle, let store else { return }
        phase = .opening
        notice = nil
        guard await AVAudioApplication.requestRecordPermission() else {
            denied = true
            notice = "الميكروفون غير مسموح. فعّله من إعدادات iPhone."
            phase = .idle
            return
        }
        denied = false
        guard store.free > 500_000_000 else {
            notice = "المساحة غير كافية للتسجيل. احذف بعض الملفات أولًا."
            phase = .idle
            return
        }
        let url = store.fresh()
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker])
            try? session.setPreferredSampleRate(48_000)
            try session.setActive(true)
            let engine = AVAudioEngine(), format = engine.inputNode.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else { throw AppError("لا يوجد ميكروفون.") }
            let capture = try Capture(url, rate: format.sampleRate)
            self.capture = capture
            file = url
            rate = format.sampleRate
            try run(engine, format, capture)
        } catch {
            capture?.close()
            capture = nil
            try? FileManager.default.removeItem(at: url)
            restore()
            notice = (error as? AppError)?.errorDescription ?? "تعذر فتح الميكروفون. أعد المحاولة."
            phase = .idle
            return
        }
        state = Capture.State()
        phase = .on
        store.recording = true
        UIApplication.shared.isIdleTimerDisabled = true
        observe()
        ticks = 0
        ticker = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    /// Hors du fil principal : le son arrive sur un fil à lui.
    nonisolated private static func listen(_ input: AVAudioInputNode, _ format: AVAudioFormat, _ capture: Capture) {
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, _ in capture.take(buffer) }
    }

    private func tick() {
        guard active, let capture else { return }
        state = capture.now
        ticks += 1
        if state.failed { finish("امتلأت المساحة، وتسجيلك محفوظ.") }
        else if ticks % 100 == 0, let store, store.free < 200_000_000 { finish("المساحة أوشكت على الامتلاء، وتسجيلك محفوظ.") }
    }

    func pause(_ reason: String? = nil) {
        guard phase == .on, !listening || reason != nil else { return }
        capture?.hold(true)
        notice = reason
        phase = .paused
    }

    func resume() {
        guard phase == .paused else { return }
        guard engine?.isRunning == true || revive() else { return finish("انقطع الميكروفون، وتسجيلك محفوظ.") }
        notice = nil
        capture?.hold(false)
        phase = .on
    }

    /// Relance le micro après un appel ou un changement de branchement, si son format est resté le même.
    private func revive() -> Bool {
        guard let engine, let capture else { return false }
        try? AVAudioSession.sharedInstance().setActive(true)
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        self.engine = nil
        let fresh = AVAudioEngine(), format = fresh.inputNode.outputFormat(forBus: 0)
        guard format.sampleRate == rate, format.channelCount > 0 else { return false }
        return (try? run(fresh, format, capture)) != nil
    }

    private func run(_ engine: AVAudioEngine, _ format: AVAudioFormat, _ capture: Capture) throws {
        Self.listen(engine.inputNode, format, capture)
        // Sur le haut-parleur, le micro s'entendrait lui-même : retour branché seulement au casque filaire.
        if wired {
            let hall = AVAudioUnitReverb()
            hall.loadFactoryPreset(.largeHall)
            hall.wetDryMix = 40
            engine.attach(hall)
            engine.connect(engine.inputNode, to: hall, format: format)
            engine.connect(hall, to: engine.mainMixerNode, format: nil)
            engine.mainMixerNode.outputVolume = echo ? 1 : 0
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    private var wired: Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .headphones || $0.portType == .usbAudio }
    }

    func toggleEcho() {
        echo.toggle()
        if active, wired { engine?.mainMixerNode.outputVolume = echo ? 1 : 0 }
        if !active { notice = echo ? "ضع سماعة سلكية لتسمع صدى المكان وأنت تتلو." : nil }
    }

    /// Arrête et range la prise. Trop courte, elle est jetée.
    func finish(_ message: String? = nil) {
        guard phase == .on || phase == .paused, let store else { return }
        ticker?.invalidate()
        for o in observers { NotificationCenter.default.removeObserver(o) }
        observers = []
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        capture?.close()
        capture = nil
        phase = .idle
        state = Capture.State()
        notice = message
        UIApplication.shared.isIdleTimerDisabled = false
        restore()
        store.recording = false
        guard let file else { return }
        self.file = nil
        if let total = Capture.length(of: file), total >= Self.lead + 0.7 {
            latest = store.add(file, total: total, silence: Self.lead)
            store.pack()
        } else {
            try? FileManager.default.removeItem(at: file)
            notice = message ?? "التسجيل قصير جدًا. اضغط، اصمت ثانيتين، ثم اتلُ."
        }
    }

    /// Remet la session d'écoute, sinon la lecture ne marche plus écran verrouillé.
    private func restore() { try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default) }

    private func observe() {
        let nc = NotificationCenter.default
        observers = [
            nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
                let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
                Task { @MainActor in self?.pause("توقف التسجيل مؤقتًا. اضغط «متابعة» لتكمل.") }
            },
            nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.finish("انقطع الميكروفون، وتسجيلك محفوظ.") }
            },
            nc.addObserver(forName: .AVAudioEngineConfigurationChange, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in
                    guard let self, self.phase == .on, self.engine?.isRunning != true, !self.revive() else { return }
                    self.finish("انقطع الميكروفون، وتسجيلك محفوظ.")
                }
            },
        ]
    }
}

/// Dernier son studio de chaque prise, gardé d'une ouverture à l'autre. iOS peut l'effacer si la place manque : il est alors refait.
struct Kept: Codable {
    let version: Int
    let key: String
    let start: Double
    let end: Double
    let studio: String
    let raw: String
    let analysis: StudioAnalysis

    static let folder = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("StudioSons", isDirectory: true)
    /// Place maximale de tous les sons gardés.
    static let limit: Int64 = 2_000_000_000
    private static func card(_ id: String) -> URL { folder.appendingPathComponent(id + ".json") }

    var render: StudioDesk.Render {
        StudioDesk.Render(studio: Self.folder.appendingPathComponent(studio), raw: Self.folder.appendingPathComponent(raw), key: key, start: start, end: end)
    }

    /// Rien si le moteur a changé ou si un fichier manque.
    static func find(_ id: String) -> Kept? {
        guard let data = try? Data(contentsOf: card(id)), let k = try? JSONDecoder().decode(Kept.self, from: data), k.version == StudioEngine.version,
              [k.render.studio, k.render.raw].allSatisfy({ FileManager.default.fileExists(atPath: $0.path) }) else { return nil }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: card(id).path)
        return k
    }

    static func save(_ id: String, _ r: StudioDesk.Render, _ a: StudioAnalysis) {
        let k = Kept(version: StudioEngine.version, key: r.key, start: r.start, end: r.end, studio: r.studio.lastPathComponent, raw: r.raw.lastPathComponent, analysis: a)
        try? JSONEncoder().encode(k).write(to: card(id), options: .atomic)
    }

    static func forget(_ id: String) {
        if let k = find(id) { for u in [k.render.studio, k.render.raw] { try? FileManager.default.removeItem(at: u) } }
        try? FileManager.default.removeItem(at: card(id))
    }

    /// Au lancement : efface les calculs interrompus, puis les sons les moins écoutés au-delà de la limite.
    static func sweep() {
        let fm = FileManager.default, all = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey, .fileSizeKey])) ?? []
        func size(_ u: URL) -> Int64 { Int64((try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0) }
        let cards = all.filter { $0.pathExtension == "json" }.map { u in
            (u, (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? .distantPast)
        }.sorted { $0.1 > $1.1 }
        var used = Set<String>(), total: Int64 = 0
        for (u, _) in cards {
            guard let k = (try? Data(contentsOf: u)).flatMap({ try? JSONDecoder().decode(Kept.self, from: $0) }), k.version == StudioEngine.version else { continue }
            total += size(k.render.studio) + size(k.render.raw)
            if total > limit { break }
            used.formUnion([u.lastPathComponent, k.studio, k.raw])
        }
        for u in all where !used.contains(u.lastPathComponent) { try? fm.removeItem(at: u) }
    }
}

/// Quelques dizaines de secondes de plus quand l'app passe en arrière-plan, rendues à temps.
@MainActor
final class Awake {
    private var id = UIBackgroundTaskIdentifier.invalid
    init() { id = UIApplication.shared.beginBackgroundTask { [weak self] in MainActor.assumeIsolated { self?.end() } } }
    func end() {
        guard id != .invalid else { return }
        UIApplication.shared.endBackgroundTask(id)
        id = .invalid
    }
}

/// Prépare le son studio d'une prise ouverte. Un nouveau réglage arrête le calcul en cours et repart de l'étape utile.
@MainActor
final class StudioDesk: ObservableObject {
    struct Render: Equatable { let studio: URL; let raw: URL; let key: String; let start: Double; let end: Double }
    /// Drapeau d'arrêt, lu par le moteur sur un autre fil.
    private final class Halt: @unchecked Sendable {
        private let lock = NSLock()
        private var on = false, shown = -1.0
        var stopped: Bool { lock.lock(); defer { lock.unlock() }; return on }
        func stop() { lock.lock(); on = true; lock.unlock() }
        /// Vrai s'il faut montrer cette avancée : une fois par centième.
        func passes(_ p: Double) throws -> Bool {
            lock.lock(); defer { lock.unlock() }
            if on { throw CancellationError() }
            guard abs(p - shown) >= 0.01 else { return false }
            shown = p
            return true
        }
    }

    nonisolated static let folder = FileManager.default.temporaryDirectory.appendingPathComponent("studio-ecoute", isDirectory: true)
    @Published private(set) var analysis: StudioAnalysis?
    @Published private(set) var ready: Render?
    /// Avancée du calcul, de 0 à 1. Rien : rien à calculer.
    @Published private(set) var progress: Double?
    @Published private(set) var failure: String?
    private var engine: StudioEngine?
    private var job: Task<Void, Never>?
    private var halt = Halt()
    /// Pages ouvertes sur cette prise. À zéro, le calcul en cours se termine, puis tout est rendu.
    var users = 0
    private static var live: [String: StudioDesk] = [:]

    /// Le calcul d'une prise continue quand on quitte sa page : la rouvrir le retrouve.
    static func of(_ id: String) -> StudioDesk {
        if let d = live[id] { return d }
        let d = StudioDesk()
        live[id] = d
        return d
    }
    static func release(_ id: String) {
        guard let d = live[id], d.users <= 0 else { return }
        live[id] = nil
        d.close()
    }

    static func key(_ s: StudioSound, _ start: Double, _ end: Double) -> String {
        "\(s.space.rawValue),\(s.amount),\(s.warm),\(s.clear),\(s.clean ?? -1)," + String(format: "%.3f,%.3f", start, end)
    }

    /// `soon` : attend un instant, le temps que le doigt ait fini de régler.
    func prepare(_ url: URL, _ t: Take, soon: Bool = false) {
        halt.stop()
        let halt = Halt(), before = job, sound = t.sound ?? StudioSound()
        self.halt = halt
        failure = nil
        // Déjà calculé lors d'une ouverture précédente : rien à attendre.
        if engine == nil, let k = Kept.find(t.id) {
            let cut = t.cut ?? [max(t.silence, k.analysis.start), k.analysis.end]
            if k.key == Self.key(sound, cut[0], max(cut[1], cut[0] + 0.1)) {
                analysis = k.analysis
                if ready?.key != k.key { ready = k.render }
                progress = nil
                return
            }
        }
        progress = progress ?? 0
        let report: StudioEngine.Progress = { [weak self] p in
            guard try halt.passes(p) else { return }
            Task { @MainActor in if let self, self.halt === halt, self.progress != nil { self.progress = p } }
        }
        // App quittée pendant le calcul : iOS laisse quelques dizaines de secondes, le reste se fait au retour.
        let awake = Awake()
        job = Task {
            defer { awake.end() }
            await before?.value
            if soon { try? await Task.sleep(nanoseconds: 300_000_000) }
            do {
                if halt.stopped { return }
                let first = engine == nil
                if engine == nil {
                    let x = try await StudioAudio.load(url), silence = t.silence
                    engine = try await Task.detached(priority: .userInitiated) { try StudioEngine(x, silence: silence) { try report($0 * 0.1) } }.value
                    analysis = engine?.analysis
                }
                guard let engine else { return }
                let a = engine.analysis, cut = t.cut ?? [max(t.silence, a.start), a.end], start = cut[0], end = max(cut[1], cut[0] + 0.1)
                let key = Self.key(sound, start, end)
                if ready?.key != key {
                    try FileManager.default.createDirectory(at: Kept.folder, withIntermediateDirectories: true)
                    let name = UUID().uuidString
                    let r = Render(studio: Kept.folder.appendingPathComponent(name + ".m4a"), raw: Kept.folder.appendingPathComponent(name + "-brut.m4a"), key: key, start: start, end: end)
                    try await Task.detached(priority: .userInitiated) { try Self.make(r, engine, sound) { try report(first ? 0.1 + 0.9 * $0 : $0) } }.value
                    if halt.stopped { Self.erase(r); return }
                    let old = ready ?? Kept.find(t.id)?.render
                    Kept.save(t.id, r, a)
                    if let old { Self.erase(old) }
                    ready = r
                }
            } catch is CancellationError {
                return
            } catch { if self.halt === halt { failure = (error as? AppError)?.errorDescription ?? "تعذر تجهيز الصوت. تحقق من المساحة المتاحة." } }
            if self.halt === halt { progress = nil }
        }
    }

    nonisolated private static func make(_ r: Render, _ engine: StudioEngine, _ sound: StudioSound, _ report: @escaping StudioEngine.Progress) throws {
        do {
            let voice = try StudioAudio.Writer(r.studio, .lossless, channels: 2)
            _ = try engine.render(sound, from: r.start, to: r.end, progress: report) { try voice.write($0) }
            let raw = try StudioAudio.Writer(r.raw, .lossless, channels: 1)
            try engine.raw(from: r.start, to: r.end) { try raw.write($0) }
        } catch { erase(r); throw error }
    }
    nonisolated private static func erase(_ r: Render) {
        try? FileManager.default.removeItem(at: r.studio)
        try? FileManager.default.removeItem(at: r.raw)
    }

    var busyOrReady: Bool { progress != nil || ready != nil }
    /// Attend la fin du calcul en cours.
    func settle() async { await job?.value }

    func close() {
        halt.stop()
        ready = nil
        progress = nil
        engine = nil
    }
}

/// Écoute d'une prise, sans toucher à la khatma.
@MainActor
final class StudioListener: ObservableObject {
    @Published private(set) var playing = false
    @Published private(set) var time = 0.0
    private var audio: AVAudioPlayer?
    private var start = 0.0
    private var url: URL?
    private var ticker: Timer?
    var duration: Double { max(0, (audio?.duration ?? start) - start) }
    var ready: Bool { audio != nil }

    func open(_ url: URL, from start: Double) {
        self.start = start
        self.url = url
        audio = try? AVAudioPlayer(contentsOf: url)
        audio?.prepareToPlay()
        audio?.currentTime = start
        time = 0
    }

    /// Remplace le son sans perdre l'endroit ni couper l'écoute.
    func swap(_ url: URL, at t: Double) {
        let on = playing
        pause()
        open(url, from: 0)
        seek(t)
        if on { play() }
    }

    func toggle() { if playing { pause() } else { play() } }

    func play() {
        guard audio != nil else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        try? AVAudioSession.sharedInstance().setActive(true)
        if time >= duration - 0.05 { seek(0) }
        if audio?.play() != true {
            // iOS a redémarré son service audio : ce lecteur ne marchera plus, un neuf oui.
            guard let url else { return }
            let t = time
            open(url, from: start)
            seek(t)
            guard audio?.play() == true else { Journal.note("écoute studio impossible"); return }
        }
        playing = true
        ticker?.invalidate()
        ticker = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
    }

    func pause() { audio?.pause(); playing = false; ticker?.invalidate() }

    func seek(_ t: Double) {
        time = min(max(0, t), max(0, duration - 0.02))
        audio?.currentTime = start + time
    }

    private func tick() {
        guard playing, let audio else { return }
        if audio.isPlaying { time = max(0, audio.currentTime - start) } else {
            // Fini, ou coupé par un appel.
            let ended = audio.currentTime < start + 0.05 || audio.currentTime > audio.duration - 0.1
            pause()
            if ended { seek(0) }
        }
    }
}
