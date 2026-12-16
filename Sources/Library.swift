import AVFoundation
import SwiftUI

struct Recitation: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var detail: String
    /// Adresse des fichiers par verset. Vide pour une récitation importée.
    var remote: String?
}

/// Un enregistrement ajouté par l'utilisateur, pour un passage précis.
struct Passage: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    let file: String
    /// Premier et dernier verset, en numérotation continue.
    let from: Int
    let to: Int
    /// Début et fin de la voix dans le fichier, sans les silences.
    let start: Double
    let end: Double
    let level: Double
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Récitations et fichiers audio : un fichier par hizb, gardé sur l'iPhone.
@MainActor
final class Library: ObservableObject {
    static let builtIn = Recitation(
        id: "dossari-hafs", name: "ياسر الدوسري", detail: "رواية حفص عن عاصم، مصحف مرتل",
        remote: "https://everyayah.com/data/Yasser_Ad-Dussary_128kbps/")
    nonisolated static let audioTypes: Set<String> = ["m4a", "mp3", "aac", "wav"]

    @Published private(set) var recitations: [Recitation]
    @Published private(set) var selectedID: String
    @Published private(set) var files: [Int: URL] = [:]
    @Published private(set) var passages: [Passage]
    @Published private(set) var downloading: Int?
    @Published private(set) var progress = 0.0
    @Published private(set) var isDownloadingAll = false
    @Published var message: String?

    private var job: Task<Void, Never>?
    private let root: URL

    var selected: Recitation { recitations.first { $0.id == selectedID } ?? Self.builtIn }

    init() {
        let fm = FileManager.default
        var dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Recitations", isDirectory: true)
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        root = dir
        let d = UserDefaults.standard
        let saved = d.data(forKey: "recitations")
            .flatMap { try? JSONDecoder().decode([Recitation].self, from: $0) } ?? []
        recitations = [Self.builtIn] + saved
        selectedID = d.string(forKey: "recitation") ?? Self.builtIn.id
        passages = d.data(forKey: "passages").flatMap { try? JSONDecoder().decode([Passage].self, from: $0) } ?? []
        scan()
    }

    private func folder(_ id: String) -> URL { root.appendingPathComponent(id, isDirectory: true) }

    private func scan() {
        let all = (try? FileManager.default.contentsOfDirectory(
            at: folder(selectedID), includingPropertiesForKeys: nil)) ?? []
        files = Self.numbered(all)
    }

    /// Associe chaque fichier au premier nombre de son nom : « 07.mp3 » ou « Hizb 7.m4a ».
    nonisolated static func numbered(_ urls: [URL]) -> [Int: URL] {
        var out: [Int: URL] = [:]
        for u in urls where audioTypes.contains(u.pathExtension.lowercased()) {
            let name = u.deletingPathExtension().lastPathComponent
            guard let r = name.range(of: "[0-9]+", options: .regularExpression),
                  let n = Int(name[r]), (1...60).contains(n), out[n] == nil else { continue }
            out[n] = u
        }
        return out
    }

    private func persist() {
        let d = UserDefaults.standard
        d.set(try? JSONEncoder().encode(recitations.filter { $0.id != Self.builtIn.id }), forKey: "recitations")
        d.set(selectedID, forKey: "recitation")
        d.set(try? JSONEncoder().encode(passages), forKey: "passages")
    }

    // MARK: Passages ajoutés

    func passage(_ id: String) -> Passage? { passages.first { $0.id == id } }
    func url(of passage: Passage) -> URL { folder("passages").appendingPathComponent(passage.file) }

    /// Copie le fichier dans l'app après avoir vérifié qu'il contient bien du son.
    func addPassage(_ source: URL, name: String, from: Int, to: Int) async throws {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let sound = try await SoundProfile.measure(source)
        let id = UUID().uuidString, fm = FileManager.default
        let p = Passage(id: id, name: name, file: id + "." + source.pathExtension.lowercased(), from: from, to: to,
                        start: sound.start, end: sound.end, level: sound.level)
        try fm.createDirectory(at: folder("passages"), withIntermediateDirectories: true)
        try fm.copyItem(at: source, to: url(of: p))
        passages.append(p)
        persist()
    }

    /// Volume de la récitation choisie, mesuré une seule fois sur quelques minutes.
    func baseLevel(_ file: URL) async -> Double? {
        let key = "level-" + selectedID
        if let known = UserDefaults.standard.object(forKey: key) as? Double { return known }
        guard let level = try? await SoundProfile.measure(file, limit: 180).level else { return nil }
        UserDefaults.standard.set(level, forKey: key)
        return level
    }

    func deletePassage(_ p: Passage) {
        try? FileManager.default.removeItem(at: url(of: p))
        passages.removeAll { $0.id == p.id }
        persist()
    }

    /// Début de chaque verset du hizb, en secondes. Absent si la récitation importée n'a pas de repères.
    func marks(_ hizb: Int) -> [Double]? {
        guard let file = files[hizb] else { return nil }
        let url = file.deletingLastPathComponent().appendingPathComponent(String(format: "%02d.json", hizb))
        guard let data = try? Data(contentsOf: url), let marks = try? JSONDecoder().decode([Double].self, from: data),
              marks.count == Quran.bounds(hizb).count else { return nil }
        return marks
    }

    func select(_ id: String) {
        cancel()
        selectedID = id
        persist()
        scan()
    }

    func importFolder(_ url: URL) {
        Task {
            do {
                let id = UUID().uuidString
                let dest = folder(id)
                let count = try await Task.detached { try Self.copy(from: url, to: dest) }.value
                recitations.append(Recitation(id: id, name: url.lastPathComponent,
                                              detail: "عدد الأحزاب: \(count) من 60", remote: nil))
                select(id)
            } catch { message = error.localizedDescription }
        }
    }

    nonisolated private static func copy(from url: URL, to dest: URL) throws -> Int {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default
        let found = numbered(try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil))
        guard !found.isEmpty else {
            throw AppError("لا يوجد في هذا المجلد ملف صوتي مرقم من 1 إلى 60.")
        }
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            for (n, file) in found {
                let name = String(format: "%02d", n) + "." + file.pathExtension.lowercased()
                try fm.copyItem(at: file, to: dest.appendingPathComponent(name))
                // Repères des versets, s'ils sont fournis avec l'audio.
                let marks = file.deletingPathExtension().appendingPathExtension("json")
                if fm.fileExists(atPath: marks.path) {
                    try fm.copyItem(at: marks, to: dest.appendingPathComponent(String(format: "%02d.json", n)))
                }
            }
        } catch {
            try? fm.removeItem(at: dest)
            throw error
        }
        return found.count
    }

    /// Supprime l'audio d'une récitation. La tournée n'est pas touchée.
    func delete(_ id: String) {
        if id == selectedID { cancel() }
        try? FileManager.default.removeItem(at: folder(id))
        if id != Self.builtIn.id {
            recitations.removeAll { $0.id == id }
            if selectedID == id { selectedID = Self.builtIn.id }
        }
        persist()
        scan()
    }

    // MARK: Téléchargement

    func cancel() { job?.cancel() }

    func download(_ hizb: Int, then done: (() -> Void)? = nil) { run([hizb], all: false, done) }

    func downloadAll() { run((1...60).filter { files[$0] == nil }, all: true, nil) }

    private func run(_ list: [Int], all: Bool, _ done: (() -> Void)?) {
        guard downloading == nil, let remote = selected.remote, let base = URL(string: remote) else { return }
        let id = selectedID
        downloading = list.first
        isDownloadingAll = all
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            do {
                for h in list {
                    try Task.checkCancellation()
                    downloading = h
                    progress = 0
                    try await fetch(h, base: base, into: folder(id))
                    if id == selectedID { scan() }
                }
                finishJob()
                if id == selectedID { done?() }
            } catch {
                let stopped = Task.isCancelled
                finishJob()
                if !stopped { message = "توقف التنزيل. " + error.localizedDescription }
            }
        }
    }

    private func finishJob() {
        downloading = nil
        isDownloadingAll = false
        progress = 0
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Récupère tous les versets puis les réunit en un seul fichier.
    /// Un seul verset manquant annule le hizb : rien n'est jamais sauté en silence.
    private func fetch(_ hizb: Int, base: URL, into dir: URL) async throws {
        let fm = FileManager.default
        let names = Quran.shared.verseFiles(hizb)
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        var finished = 0
        try await withThrowingTaskGroup(of: Void.self) { group in
            var next = 0
            while next < min(6, names.count) {
                let n = names[next]
                group.addTask { try await Self.fetchVerse(n, base: base, into: tmp) }
                next += 1
            }
            while try await group.next() != nil {
                finished += 1
                progress = 0.9 * Double(finished) / Double(names.count)
                if next < names.count {
                    let n = names[next]
                    group.addTask { try await Self.fetchVerse(n, base: base, into: tmp) }
                    next += 1
                }
            }
        }
        let joined = tmp.appendingPathComponent("hizb.m4a")
        let starts = try await Self.join(names.map { tmp.appendingPathComponent($0 + ".mp3") }, to: joined)
        // La basmala d'ouverture appartient au premier verset de la sourate.
        var marks: [Double] = [], opening: Double?
        for (name, start) in zip(names, starts) {
            if name.hasSuffix("000") { opening = start } else { marks.append(opening ?? start); opening = nil }
        }
        try Task.checkCancellation()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(String(format: "%02d.m4a", hizb))
        try? fm.removeItem(at: dest)
        try JSONEncoder().encode(marks).write(to: dir.appendingPathComponent(String(format: "%02d.json", hizb)))
        try fm.moveItem(at: joined, to: dest)
        progress = 1
    }

    nonisolated private static func fetchVerse(_ name: String, base: URL, into dir: URL) async throws {
        var attempt = 0
        while true {
            do {
                let (file, response) = try await URLSession.shared.download(from: base.appendingPathComponent(name + ".mp3"))
                guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                    try? FileManager.default.removeItem(at: file)
                    throw AppError("الملف \(name) غير متوفر.")
                }
                try FileManager.default.moveItem(at: file, to: dir.appendingPathComponent(name + ".mp3"))
                return
            } catch {
                attempt += 1
                if attempt >= 3 || Task.isCancelled { throw error }
                try await Task.sleep(nanoseconds: 800_000_000)
            }
        }
    }

    nonisolated private static func join(_ urls: [URL], to out: URL) async throws -> [Double] {
        let mix = AVMutableComposition()
        guard let track = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw AppError("تعذر تجهيز الصوت.") }
        var at = CMTime.zero
        var starts: [Double] = []
        for u in urls {
            starts.append(at.seconds)
            let asset = AVURLAsset(url: u, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
            guard let source = try await asset.loadTracks(withMediaType: .audio).first else {
                throw AppError("تعذرت قراءة الملف \(u.lastPathComponent).")
            }
            let range = try await source.load(.timeRange)
            try withExtendedLifetime(asset) { try track.insertTimeRange(range, of: source, at: at) }
            at = CMTimeAdd(at, range.duration)
        }
        guard let export = AVAssetExportSession(asset: mix, presetName: AVAssetExportPresetAppleM4A)
        else { throw AppError("تعذر تجهيز الصوت.") }
        export.outputURL = out
        export.outputFileType = .m4a
        await export.export()
        guard export.status == .completed else {
            throw export.error ?? AppError("تعذر تجميع الحزب.")
        }
        return starts
    }
}
