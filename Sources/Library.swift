import AVFoundation
import Network
import SwiftUI

struct Recitation: Codable, Identifiable, Equatable {
    let id: String
    var name: String
    var detail: String
    /// Adresse des sourates entières. Vide pour une récitation importée.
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
    /// Instant où commence chaque hizb traversé, quand l'utilisateur l'a donné. Les autres restent attachés au précédent.
    var cuts: [Int: Double]?
    /// Dossier où ranger le morceau dans تعديل. Rien : hors dossier.
    var group: String?
    /// Enregistrement d'une collection d'où vient le morceau (plusieurs morceaux peuvent partager un fichier).
    var source: String?
    /// Début de chaque verset dans le fichier, quand ils sont tous connus (القطامي).
    var marks: [Double]?

    /// Hizbs dont le début tombe à l'intérieur de l'enregistrement.
    var crossed: [Int] {
        let a = Quran.hizb(of: from), b = Quran.hizb(of: to)
        return a < b ? Array((a + 1)...b) : []
    }
    /// Parties utilisables séparément, coupées aux débuts de hizb connus.
    var segments: [ClosedRange<Int>] {
        let starts = [from] + crossed.filter { cuts?[$0] != nil }.map { Quran.bounds($0).lowerBound }
        return starts.indices.map { starts[$0]...($0 + 1 < starts.count ? starts[$0 + 1] - 1 : to) }
    }
    private func instant(before verse: Int) -> Double? {
        if let marks, verse >= from, verse <= to { return marks[verse - from] }
        if verse == from { return start }
        if verse == to + 1 { return end }
        let h = Quran.hizb(of: verse)
        return Quran.bounds(h).lowerBound == verse ? cuts?[h] : nil
    }
    /// Début et fin, dans le fichier, d'une partie. Rien si le découpage a changé depuis.
    func slice(_ first: Int, _ last: Int) -> (start: Double, end: Double)? {
        guard let a = instant(before: first), let b = instant(before: last + 1), a < b else { return nil }
        return (a, b)
    }
}

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

/// Récitations et fichiers audio : un fichier par hizb, gardé sur l'iPhone.
@MainActor
final class Library: ObservableObject {
    static let builtIn = Recitation(
        id: "dossari-continu", name: "ياسر الدوسري", detail: "رواية حفص عن عاصم، مصحف مرتل",
        remote: Continuous.shared.base)
    /// Première version : un fichier par verset, avec un blanc entre eux. Remplacée par la récitation continue.
    private static let retired = "dossari-hafs"
    nonisolated static let audioTypes: Set<String> = ["m4a", "mp3", "aac", "wav"]

    @Published private(set) var recitations: [Recitation]
    @Published private(set) var selectedID: String
    @Published private(set) var files: [Int: URL] = [:]
    @Published private(set) var passages: [Passage]
    @Published private(set) var downloading: Int?
    @Published private(set) var progress = 0.0
    @Published private(set) var isDownloadingAll = false
    @Published var message: String?
    /// Téléchargement d'une collection : sourates terminées sur le total, et part du fichier en cours.
    @Published private(set) var pack: (done: Int, total: Int, current: Double)?
    /// Collection en cours de téléchargement.
    @Published private(set) var packName: String?
    private var packJob: Task<Void, Never>?
    /// Clés des morceaux aimés, du plus récent au plus ancien.
    @Published var favorites: [String] = UserDefaults.standard.stringArray(forKey: "favorites") ?? [] {
        didSet { UserDefaults.standard.set(favorites, forKey: "favorites") }
    }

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
        let last = d.string(forKey: "recitation") ?? Self.builtIn.id
        selectedID = last == Self.retired ? Self.builtIn.id : last
        try? fm.removeItem(at: dir.appendingPathComponent(Self.retired, isDirectory: true))
        passages = d.data(forKey: "passages").flatMap { try? JSONDecoder().decode([Passage].self, from: $0) } ?? []
        scan()
        scanQatami()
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

    func passage(_ id: String) -> Passage? {
        if id.hasPrefix(Qatami.prefix) { return Qatami.shared.byID[id] }
        if id.hasPrefix(Pack.prefix) { return Pack.remote.first { $0.id == id } }
        return passages.first { $0.id == id } ?? (id.hasPrefix(Self.remotePrefix) ? remote.first { $0.id == id }.map(withCache) : nil)
    }
    func url(of passage: Passage) -> URL {
        if passage.id.hasPrefix(Qatami.prefix) {
            let kept = folder("qatami").appendingPathComponent(passage.file)
            return qatamiFiles.contains(passage.id) ? kept : cacheFolder.appendingPathComponent(passage.file)
        }
        if passage.id.hasPrefix(Pack.prefix) { return URL(string: Pack.haram.base + passage.file)! }
        return passage.id.hasPrefix(Self.remotePrefix) ? cacheFolder.appendingPathComponent(passage.file)
            : folder("passages").appendingPathComponent(passage.file)
    }

    // MARK: Tilawat du Dakheel écoutées sans téléchargement

    static let remotePrefix = "dk:"
    /// Essais : un autre serveur, pour simuler une panne.
    static var otherServer: String?
    /// Taille gardée pour les tilawat récupérées pendant l'écoute.
    static let cacheLimit: Int64 = 1_000_000_000
    struct Cached: Codable { var start: Double; var end: Double; var level: Double; var used: Date }
    @Published private(set) var online = false
    private let monitor = NWPathMonitor()
    private var cache: [String: Cached] = (UserDefaults.standard.data(forKey: "dakheelCache")
        .flatMap { try? JSONDecoder().decode([String: Cached].self, from: $0) }) ?? [:]
    private var cacheFolder: URL {
        let dir = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0].appendingPathComponent("dakheel", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Chaque passage reconnu des tilawat classées, comme un morceau possible.
    private lazy var remote: [Passage] = {
        guard let set = Recordings.dakheel else { return [] }
        return set.items.flatMap { item in
            item.runs.enumerated().map { k, r in
                let s = Quran.place(r.from), e = Quran.place(r.to)
                var p = Passage(id: Self.remotePrefix + item.u + ":\(k)",
                                name: "\(Quran.shared.surahs[s.surah - 1].ar) \(s.ayah)–\(e.ayah)، \(item.y)هـ",
                                file: item.u + ".mp3", from: r.from, to: r.to,
                                start: max(r.start, 0), end: r.end < 0 ? 100_000 : r.end, level: -20)
                p.source = item.u
                p.cuts = r.cuts.isEmpty ? nil : r.cuts
                return p
            }
        }
    }()

    var allRemoteDakheel: [Passage] { remote }
    func remoteDakheel(_ u: String, _ from: Int, _ to: Int) -> Passage? {
        remote.first { $0.source == u && $0.from == from && $0.to == to }.map(withCache)
    }

    private func withCache(_ p: Passage) -> Passage {
        guard let u = p.source, let c = cache[u] else { return p }
        // Les instants reconnus restent ; ceux laissés au fichier entier prennent la voix mesurée.
        return Passage(id: p.id, name: p.name, file: p.file, from: p.from, to: p.to,
                       start: p.start > 0 ? p.start : c.start, end: p.end < 100_000 ? min(p.end, c.end + 1) : c.end,
                       level: c.level, cuts: p.cuts, group: nil, source: p.source)
    }

    /// Morceaux pour le tirage : ceux de l'app, et les tilawat du Dakheel non téléchargées,
    /// toutes en ligne, seulement celles déjà gardées hors ligne.
    var candidates: [Passage] {
        // Les interrupteurs « تدخل في القرعة » : Dakheel, Haram, morceaux de l'utilisateur.
        let dakheel = draws("dakheelDraw"), haram = draws("haramDraw"), mine = draws("mineDraw")
        let dName = Recordings.dakheel?.name
        let local = passages.filter { p in
            if let dName, p.group == dName { return dakheel }
            if p.group == Pack.haram.name { return haram }
            return mine
        }
        guard dakheel else { return local }
        let have = Set(passages.compactMap(\.source))
        return local + remote.filter { p in
            guard let u = p.source, !have.contains(u) else { return false }
            return online || cache[u] != nil
        }.map(withCache)
    }

    private func draws(_ key: String, _ standard: Bool = true) -> Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? standard }
    /// La récitation de base entre dans le tirage. Coupée, elle ne sert plus qu'à combler les versets sans autre tilawa.
    var baseDraw: Bool { draws("baseDraw") }
    var qatamiDraw: Bool { draws("qatamiDraw", false) }

    func startMonitoring() {
        monitor.pathUpdateHandler = { [weak self] path in
            let up = path.status == .satisfied
            Task { @MainActor in if self?.online != up { self?.online = up } }
        }
        monitor.start(queue: DispatchQueue(label: "reseau"))
    }

    /// Récupère les tilawat du plan qui ne sont pas encore sur l'iPhone. Celles qu'on ne peut pas avoir
    /// sont remplacées par la récitation, pour que la lecture parte quand même.
    func ensure(_ plan: [Piece]) async -> [Piece] {
        let missing = Set(plan.compactMap(\.passage).filter { $0.hasPrefix(Qatami.prefix) && !hasQatami($0) })
        if !missing.isEmpty { await fetchQatami(Array(missing)) }
        var out: [Piece] = []
        for piece in plan {
            if let id = piece.passage, id.hasPrefix(Qatami.prefix) {
                if hasQatami(id) { cache[Qatami.key(id)]?.used = Date(); out.append(piece) }
                else { out.append(Piece(passage: nil, from: piece.from, to: piece.to)) }
                continue
            }
            guard let id = piece.passage, id.hasPrefix(Self.remotePrefix), let p = passage(id), let u = p.source,
                  let set = Recordings.dakheel, let item = set.byID[u] else { out.append(piece); continue }
            let dest = url(of: p)
            if FileManager.default.fileExists(atPath: dest.path), cache[u] != nil {
                cache[u]?.used = Date()
                out.append(piece)
                continue
            }
            do {
                let tmp = try await fetchWhole(set.url(item, server: Self.otherServer), part: item.bytes, timeout: 25)
                let sound = try await SoundProfile.measure(tmp)
                try? FileManager.default.removeItem(at: dest)
                try FileManager.default.moveItem(at: tmp, to: dest)
                cache[u] = Cached(start: sound.start, end: sound.end, level: sound.level, used: Date())
                out.append(piece)
            } catch {
                Journal.note("tilawa \(u) non récupérée, en ligne \(online)", error)
                out.append(Piece(passage: nil, from: piece.from, to: piece.to))
            }
        }
        trimCache(keeping: Set(out.compactMap { p in p.passage.flatMap { $0.hasPrefix(Qatami.prefix) ? Qatami.key($0) : passage($0)?.source } }))
        return out
    }

    /// Efface les tilawat les moins récemment écoutées au-delà de la limite.
    private func trimCache(keeping: Set<String>) {
        let fm = FileManager.default
        var sizes: [String: Int64] = [:]
        for u in cache.keys {
            let path = cacheFolder.appendingPathComponent(u + ".mp3").path
            if let s = (try? fm.attributesOfItem(atPath: path))?[.size] as? Int64 { sizes[u] = s } else { cache[u] = nil }
        }
        var total = sizes.values.reduce(0, +)
        for (u, _) in cache.sorted(by: { $0.value.used < $1.value.used }) where total > Self.cacheLimit && !keeping.contains(u) {
            try? fm.removeItem(at: cacheFolder.appendingPathComponent(u + ".mp3"))
            total -= sizes[u] ?? 0
            cache[u] = nil
        }
        UserDefaults.standard.set(try? JSONEncoder().encode(cache), forKey: "dakheelCache")
    }

    /// Copie le fichier dans l'app après avoir vérifié qu'il contient bien du son.
    @discardableResult
    func addPassage(_ source: URL, name: String, from: Int, to: Int, group: String? = nil, move: Bool = false, origin: String? = nil) async throws -> Passage {
        let access = source.startAccessingSecurityScopedResource()
        defer { if access { source.stopAccessingSecurityScopedResource() } }
        let sound = try await SoundProfile.measure(source)
        let id = UUID().uuidString, fm = FileManager.default
        var p = Passage(id: id, name: name, file: id + "." + source.pathExtension.lowercased(), from: from, to: to,
                        start: sound.start, end: sound.end, level: sound.level)
        p.group = group
        p.source = origin
        try fm.createDirectory(at: folder("passages"), withIntermediateDirectories: true)
        // Déplacer plutôt que copier : un gros fichier téléchargé n'occupe pas deux fois la place.
        if move { try fm.moveItem(at: source, to: url(of: p)) } else { try fm.copyItem(at: source, to: url(of: p)) }
        passages.append(p)
        persist()
        return p
    }

    /// Enregistre l'instant où commence un hizb, calé sur le creux de silence le plus proche. `nil` l'efface.
    func setCut(_ id: String, hizb: Int, at time: Double?) async throws {
        guard let p = passage(id) else { return }
        var cut = time
        if let time { cut = try await SoundProfile.quietest(url(of: p), near: time) }
        guard let i = passages.firstIndex(where: { $0.id == id }) else { return }
        var cuts = passages[i].cuts ?? [:]
        cuts[hizb] = nil
        if let cut {
            let before = cuts.filter { $0.key < hizb }.values.max() ?? p.start
            let after = cuts.filter { $0.key > hizb }.values.min() ?? p.end
            guard cut > before + 1, cut < after - 1 else {
                throw AppError("هذه اللحظة يجب أن تكون بين \(clock(before)) و\(clock(after)).")
            }
            cuts[hizb] = cut
        }
        passages[i].cuts = cuts.isEmpty ? nil : cuts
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

    // MARK: Collections de sourates complètes

    /// Sourates déjà présentes dans ce dossier.
    func surahs(in group: String) -> Set<Int> {
        Set(passages.filter { $0.group == group }.map { Quran.place($0.from).surah })
    }

    /// Télécharge, une sourate après l'autre, celles qui manquent. Reprend où il s'est arrêté.
    func downloadPack(_ pack: Pack) {
        guard packJob == nil else { return }
        let missing = pack.surahs.filter { !surahs(in: pack.name).contains($0.s) }
        guard !missing.isEmpty else { return }
        let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        let need = Int64(missing.count) * pack.average
        if free < need + 500_000_000 {
            message = "المساحة غير كافية: يلزم نحو \(need / 1_000_000_000 + 1) غيغابايت، والمتاح \(free / 1_000_000_000) فقط."
            return
        }
        self.pack = (pack.surahs.count - missing.count, pack.surahs.count, 0)
        packName = pack.name
        packJob = Task { [weak self] in
            for item in missing {
                guard let self, !Task.isCancelled else { break }
                do {
                    let file = try await self.fetchWhole(URL(string: pack.base + item.file)!)
                    let s = item.s
                    try await self.addPassage(file, name: Quran.shared.surahs[s - 1].ar, from: Quran.verse(s, 1),
                                              to: Quran.verse(s, Quran.ayahCounts[s - 1]), group: pack.name, move: true)
                    if let done = self.pack { self.pack = (done.done + 1, done.total, 0) }
                } catch {
                    if !Task.isCancelled { self.message = "توقف التنزيل عند سورة \(Quran.shared.surahs[item.s - 1].ar). اضغط «متابعة» لإكماله." }
                    break
                }
            }
            self?.pack = nil
            self?.packName = nil
            self?.packJob = nil
        }
    }

    func stopPack() { packJob?.cancel() }

    /// Un seul enregistrement, pour que l'utilisateur en donne lui-même les versets.
    func fetchRecording(_ item: Recording, of set: Recordings) async throws -> URL {
        try await fetchWhole(set.url(item), part: item.bytes)
    }

    /// Fichier entier dans un dossier temporaire, avec la progression.
    private func fetchWhole(_ url: URL, part: Range<Int>? = nil, timeout: Double = 90) async throws -> URL {
        let watch = TaskWatch()
        let ticker = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 400_000_000)
                if let self, let f = watch.task?.progress.fractionCompleted, let p = self.pack { self.pack = (p.done, p.total, f) }
            }
        }
        defer { ticker.cancel() }
        func get(_ session: URLSession, _ wait: Double) async throws -> URL {
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: wait)
            request.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
            if let part { request.setValue("bytes=\(part.lowerBound)-\(part.upperBound - 1)", forHTTPHeaderField: "Range") }
            let (file, response) = try await withTaskCancellationHandler {
                try await session.download(for: request, delegate: watch)
            } onCancel: { watch.task?.cancel() }
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == (part == nil ? 200 : 206) else {
                try? FileManager.default.removeItem(at: file)
                Journal.note("\(url.lastPathComponent) : réponse \(code)")
                throw AppError("الملف غير متوفر الآن.")
            }
            return file
        }
        let file: URL
        do { file = try await get(.shared, min(timeout, 15)) } catch {
            // Une connexion restée ouverte peut être morte, après un changement de réseau par exemple : second essai sur une neuve.
            guard !Task.isCancelled, (error as? URLError)?.code != .notConnectedToInternet else { throw error }
            let fresh = URLSession(configuration: .ephemeral)
            defer { fresh.finishTasksAndInvalidate() }
            file = try await get(fresh, timeout)
        }
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
        try FileManager.default.moveItem(at: file, to: tmp)
        return tmp
    }

    func deleteGroup(_ name: String) {
        for p in passages where p.group == name { try? FileManager.default.removeItem(at: url(of: p)) }
        passages.removeAll { $0.group == name }
        persist()
    }

    /// Le fichier n'est effacé que si plus aucun morceau ne s'en sert.
    /// Change le son d'un morceau en gardant ses versets, ses favoris et ses débuts de hizb, décalés de `shift` secondes.
    func replaceAudio(_ id: String, with source: URL, shift: Double) async throws {
        let sound = try await SoundProfile.measure(source)
        guard let i = passages.firstIndex(where: { $0.id == id }) else { return }
        let old = passages[i]
        var p = Passage(id: old.id, name: old.name, file: UUID().uuidString + "." + source.pathExtension.lowercased(), from: old.from, to: old.to,
                        start: sound.start, end: sound.end, level: sound.level)
        p.group = old.group
        p.source = old.source
        let cuts = (old.cuts ?? [:]).mapValues { $0 + shift }.filter { $0.value > p.start + 1 && $0.value < p.end - 1 }
        p.cuts = cuts.isEmpty ? nil : cuts
        try FileManager.default.moveItem(at: source, to: url(of: p))
        passages[i] = p
        persist()
        if !passages.contains(where: { $0.file == old.file }) { try? FileManager.default.removeItem(at: url(of: old)) }
    }

    func renamePassage(_ id: String, _ name: String) {
        guard let i = passages.firstIndex(where: { $0.id == id }), passages[i].name != name else { return }
        passages[i].name = name
        persist()
    }

    func deletePassage(_ p: Passage) {
        passages.removeAll { $0.id == p.id }
        if !passages.contains(where: { $0.file == p.file }) { try? FileManager.default.removeItem(at: url(of: p)) }
        persist()
    }

    // MARK: ناصر القطامي

    /// Parties gardées sur l'iPhone. Les autres sont récupérées pour l'écoute, puis effacées quand la place manque.
    @Published private(set) var qatamiFiles: Set<String> = []

    private func scanQatami() {
        let names = Set((try? FileManager.default.contentsOfDirectory(atPath: folder("qatami").path)) ?? [])
        qatamiFiles = Set(Qatami.shared.byID.values.filter { names.contains($0.file) }.map(\.id))
    }
    /// Son déjà sur l'iPhone, téléchargé ou gardé d'une écoute.
    func hasQatami(_ id: String) -> Bool {
        qatamiFiles.contains(id) || (cache[Qatami.key(id)] != nil && FileManager.default.fileExists(atPath: cacheFolder.appendingPathComponent(Qatami.key(id) + ".mp3").path))
    }
    func keptQatami(_ hizb: Int) -> Bool { Qatami.shared.parts[hizb - 1].allSatisfy { qatamiFiles.contains($0.id) } }
    func canPlayQatami(_ id: String) -> Bool { online || hasQatami(id) }

    /// Récupère des parties pour l'écoute, quatre à la fois.
    private func fetchQatami(_ ids: [String]) async {
        await withTaskGroup(of: (String, URL?).self) { group in
            var rest = ids[...]
            func add() {
                guard let id = rest.popFirst(), let slice = Qatami.shared.slices[id] else { return }
                group.addTask { (id, try? await Self.fetchSlices([slice]) { _ in }) }
            }
            for _ in 0..<4 { add() }
            while let (id, tmp) = await group.next() {
                if let tmp {
                    let key = Qatami.key(id), dest = cacheFolder.appendingPathComponent(key + ".mp3")
                    try? FileManager.default.removeItem(at: dest)
                    if (try? FileManager.default.moveItem(at: tmp, to: dest)) != nil { cache[key] = Cached(start: 0, end: 0, level: 0, used: Date()) }
                }
                add()
            }
        }
    }

    /// Télécharge pour de bon les hizbs demandés. Reprend où il s'est arrêté.
    func downloadQatami(_ hizbs: [Int]) {
        guard packJob == nil else { return }
        let todo = hizbs.filter { !keptQatami($0) }
        guard !todo.isEmpty else { return }
        let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        let need = todo.reduce(Int64(0)) { $0 + Qatami.shared.size($1) }
        if free < need + 500_000_000 {
            message = "المساحة غير كافية: يلزم نحو \(need / 1_000_000 + 1) ميغابايت، والمتاح \(free / 1_000_000) فقط."
            return
        }
        pack = (0, todo.count, 0)
        packName = Qatami.name
        packJob = Task { [weak self] in
            for h in todo {
                guard let self, !Task.isCancelled else { break }
                do {
                    let parts = Qatami.shared.parts[h - 1].filter { !self.qatamiFiles.contains($0.id) }
                    for (i, p) in parts.enumerated() {
                        try await self.keepQatami(p) { f in
                            if let now = self.pack { self.pack = (now.done, now.total, (Double(i) + f) / Double(parts.count)) }
                        }
                    }
                    if let now = self.pack { self.pack = (now.done + 1, now.total, 0) }
                } catch {
                    if !Task.isCancelled { self.message = "توقف التنزيل عند الحزب \(h). أعد المحاولة ليكمل من حيث توقف." }
                    break
                }
            }
            self?.pack = nil
            self?.packName = nil
            self?.packJob = nil
        }
    }
    private func keepQatami(_ p: Passage, report: @escaping @MainActor (Double) -> Void) async throws {
        let fm = FileManager.default, cached = cacheFolder.appendingPathComponent(p.file), dest = folder("qatami").appendingPathComponent(p.file)
        try fm.createDirectory(at: folder("qatami"), withIntermediateDirectories: true)
        try? fm.removeItem(at: dest)
        if hasQatami(p.id) {
            // Copie : l'original peut être en train d'être lu.
            try fm.copyItem(at: cached, to: dest)
        } else {
            let tmp = try await Self.fetchSlices([Qatami.shared.slices[p.id]!], report: report)
            try fm.moveItem(at: tmp, to: dest)
        }
        qatamiFiles.insert(p.id)
    }
    func deleteQatami(_ hizbs: [Int]) {
        for p in hizbs.flatMap({ Qatami.shared.parts[$0 - 1] }) {
            try? FileManager.default.removeItem(at: folder("qatami").appendingPathComponent(p.file))
        }
        scanQatami()
    }

    // MARK: Tilawat en prière (جامع الدخيل)

    /// Enregistrements de la collection déjà dans l'app.
    func recordings(in group: String) -> Set<String> {
        Set(passages.filter { $0.group == group }.compactMap(\.source))
    }

    /// Télécharge les enregistrements choisis, l'un après l'autre. Chaque passage reconnu devient un morceau.
    func downloadRecordings(_ items: [Recording], of set: Recordings) {
        guard packJob == nil else { return }
        let have = recordings(in: set.name)
        let missing = items.filter { !have.contains($0.u) }
        guard !missing.isEmpty else { return }
        let free = (try? root.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage ?? .max
        let need = missing.reduce(Int64(0)) { $0 + Int64($1.sz) }
        if free < need + 500_000_000 {
            message = "المساحة غير كافية: يلزم نحو \(need / 1_000_000 + 1) ميغابايت، والمتاح \(free / 1_000_000) فقط."
            return
        }
        pack = (0, missing.count, 0)
        packName = set.name
        packJob = Task { [weak self] in
            for item in missing {
                guard let self, !Task.isCancelled else { break }
                do {
                    let tmp = try await self.fetchWhole(set.url(item), part: item.bytes)
                    try await self.addRecording(tmp, item: item, group: set.name)
                    if let p = self.pack { self.pack = (p.done + 1, p.total, 0) }
                } catch {
                    if !Task.isCancelled { self.message = "توقف التنزيل. اضغط «متابعة» لإكماله." }
                    break
                }
            }
            self?.pack = nil
            self?.packName = nil
            self?.packJob = nil
        }
    }

    private func addRecording(_ tmp: URL, item: Recording, group: String) async throws {
        let fm = FileManager.default
        let sound = try await SoundProfile.measure(tmp)
        let file = item.u + "." + tmp.pathExtension.lowercased()
        try fm.createDirectory(at: folder("passages"), withIntermediateDirectories: true)
        let dest = folder("passages").appendingPathComponent(file)
        try? fm.removeItem(at: dest)
        try fm.moveItem(at: tmp, to: dest)
        for r in item.runs {
            let s = Quran.place(r.from), e = Quran.place(r.to)
            let name = Quran.shared.surahs[s.surah - 1].ar + " \(s.ayah)–" + (e.surah == s.surah ? "" : Quran.shared.surahs[e.surah - 1].ar + " ") + "\(e.ayah)، \(item.y)هـ"
            // −1 : début ou fin de la voix dans le fichier.
            var p = Passage(id: UUID().uuidString, name: name, file: file, from: r.from, to: r.to,
                            start: r.start < 0 ? sound.start : r.start, end: r.end < 0 ? sound.end : min(r.end, sound.end + 1),
                            level: sound.level)
            p.group = group
            p.source = item.u
            p.cuts = r.cuts.isEmpty ? nil : r.cuts
            passages.append(p)
        }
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

    func download(_ hizb: Int, then done: (() -> Void)? = nil, failed: (() -> Void)? = nil) { run([hizb], all: false, done, failed) }

    /// Le fichier d'un hizb de la récitation, téléchargé s'il manque. Rien si c'est impossible.
    func obtain(_ hizb: Int) async -> URL? {
        if files[hizb] == nil, downloading == nil, selected.remote != nil {
            let shown = message
            await withCheckedContinuation { c in download(hizb, then: { c.resume() }, failed: { c.resume() }) }
            // L'appelant dit lui-même ce qui ne va pas.
            if files[hizb] == nil { message = shown }
        }
        return files[hizb]
    }

    func downloadAll() { run((1...60).filter { files[$0] == nil }, all: true, nil, nil) }

    private func run(_ list: [Int], all: Bool, _ done: (() -> Void)?, _ failed: (() -> Void)?) {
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
                if id == selectedID { done?() } else { failed?() }
            } catch {
                let stopped = Task.isCancelled
                finishJob()
                if !stopped { Journal.note("téléchargement arrêté", error) }
                if !stopped { message = "توقف التنزيل. " + error.localizedDescription }
                failed?()
            }
        }
    }

    private func finishJob() {
        downloading = nil
        isDownloadingAll = false
        progress = 0
        UIApplication.shared.isIdleTimerDisabled = false
    }

    /// Télécharge seulement la portion du hizb et l'écrit telle quelle : l'audio d'origine reste continu.
    private func fetch(_ hizb: Int, base: URL, into dir: URL) async throws {
        let fm = FileManager.default, cut = Continuous.shared.hizbs[hizb - 1]
        let parts = cut.parts.map { (base.appendingPathComponent(String(format: "%03d.mp3", $0.s)), $0.from, $0.to, $0.size) }
        let tmp = try await Self.fetchSlices(parts) { [weak self] f in self?.progress = f }
        defer { try? fm.removeItem(at: tmp) }
        try Task.checkCancellation()
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let dest = dir.appendingPathComponent(String(format: "%02d.mp3", hizb))
        try? fm.removeItem(at: dest)
        try JSONEncoder().encode(cut.marks).write(to: dir.appendingPathComponent(String(format: "%02d.json", hizb)))
        try fm.moveItem(at: tmp, to: dest)
        progress = 1
    }

    /// Portions de fichiers en ligne, par tranches de 2 Mo, mises bout à bout dans un fichier provisoire.
    /// Une seule tranche manquante annule tout : rien n'est jamais sauté en silence.
    private static func fetchSlices(_ parts: [(url: URL, from: Int, to: Int, size: Int)], report: @escaping @MainActor (Double) -> Void) async throws -> URL {
        let fm = FileManager.default, chunk = 2_000_000
        var pieces: [(url: URL, from: Int, to: Int, size: Int, at: Int)] = [], at = 0
        for p in parts {
            for from in stride(from: p.from, to: p.to, by: chunk) {
                let to = min(from + chunk, p.to)
                pieces.append((p.url, from, to, p.size, at))
                at += to - from
            }
        }
        let tmp = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".mp3")
        guard fm.createFile(atPath: tmp.path, contents: nil) else { throw AppError("تعذر حفظ الملف.") }
        do {
            let out = try FileHandle(forWritingTo: tmp)
            defer { try? out.close() }
            let total = at
            var written = 0
            try await withThrowingTaskGroup(of: (Int, Data).self) { group in
                var next = 0
                while next < min(4, pieces.count) {
                    let p = pieces[next]
                    group.addTask { (p.at, try await fetchBytes(p.url, p.from, p.to, size: p.size)) }
                    next += 1
                }
                while let (offset, data) = try await group.next() {
                    try out.seek(toOffset: UInt64(offset))
                    try out.write(contentsOf: data)
                    written += data.count
                    report(Double(written) / Double(total))
                    if next < pieces.count {
                        let p = pieces[next]
                        group.addTask { (p.at, try await fetchBytes(p.url, p.from, p.to, size: p.size)) }
                        next += 1
                    }
                }
            }
            guard written == total else { throw AppError("الملف غير كامل.") }
            return tmp
        } catch {
            try? fm.removeItem(at: tmp)
            throw error
        }
    }

    /// `size` est la taille connue de la sourate : si elle a changé en ligne, les repères ne vaudraient plus rien.
    nonisolated private static func fetchBytes(_ url: URL, _ from: Int, _ to: Int, size: Int) async throws -> Data {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 60)
        request.setValue("bytes=\(from)-\(to - 1)", forHTTPHeaderField: "Range")
        var attempt = 0
        while true {
            do {
                // Après deux échecs, une connexion neuve.
                let session = attempt < 2 ? URLSession.shared : URLSession(configuration: .ephemeral)
                defer { if attempt >= 2 { session.finishTasksAndInvalidate() } }
                let (data, response) = try await session.data(for: request)
                guard let http = response as? HTTPURLResponse, http.statusCode == 206, data.count == to - from else {
                    throw AppError("الملف غير متوفر الآن.")
                }
                guard http.value(forHTTPHeaderField: "Content-Range")?.hasSuffix("/\(size)") == true else {
                    throw AppError("تغيّر الملف على الموقع.")
                }
                return data
            } catch {
                attempt += 1
                if attempt >= 4 || Task.isCancelled { throw error }
                try await Task.sleep(nanoseconds: 800_000_000 * UInt64(attempt))
            }
        }
    }
}

/// Collection de sourates complètes à télécharger dans تعديل.
struct Pack: Decodable {
    struct Item: Decodable { let s: Int; let file: String }
    let name: String
    let detail: String
    let base: String
    let surahs: [Item]
    /// Taille moyenne d'une sourate, pour vérifier la place.
    var average: Int64 { 13_000_000 }

    static let prefix = "hm:"
    /// Les sourates du Haram, écoutables en ligne sans les télécharger.
    static let remote: [Passage] = {
        let url = Bundle.main.url(forResource: "haram_media", withExtension: "json")!
        let known = try! JSONDecoder().decode([String: [Double]].self, from: Data(contentsOf: url))
        return haram.surahs.compactMap { x in
            guard let m = known["\(x.s)"] else { return nil }
            var p = Passage(id: prefix + "\(x.s)", name: Quran.shared.surahs[x.s - 1].ar, file: x.file, from: Quran.verse(x.s, 1),
                            to: Quran.verse(x.s, Quran.ayahCounts[x.s - 1]), start: 0, end: m[0], level: m[1])
            p.group = haram.name
            return p
        }
    }()

    static let haram: Pack = {
        let url = Bundle.main.url(forResource: "haram", withExtension: "json")!
        return try! JSONDecoder().decode(Pack.self, from: Data(contentsOf: url))
    }()
}

/// Un enregistrement en prière : un fichier, un ou plusieurs passages reconnus.
struct Recording: Decodable, Identifiable {
    struct Run { let from: Int; let to: Int; let start: Double; let end: Double; let cuts: [Int: Double] }
    let u: String
    let t: String
    let y: Int
    let sz: Int
    /// Lieu de la prière, quand ce n'est pas le Dakheel.
    let place: String?
    /// Autre fichier que `u` : nom sur le même serveur, ou adresse entière.
    let f: String?
    /// Part du fichier à prendre, en octets : une nuit entière ne se télécharge pas pour un seul passage.
    let bytes: Range<Int>?
    /// Sourate citée dans le titre, quand les versets ne sont pas connus.
    let s: Int?
    let runs: [Run]
    /// Hizbs couverts par au moins un passage.
    let hizbs: Set<Int>
    var id: String { u }

    private enum Keys: String, CodingKey { case u, t, y, sz, s, r, f, b, p }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        u = try c.decode(String.self, forKey: .u)
        t = try c.decode(String.self, forKey: .t)
        y = try c.decode(Int.self, forKey: .y)
        sz = try c.decodeIfPresent(Int.self, forKey: .sz) ?? 0
        s = try c.decodeIfPresent(Int.self, forKey: .s)
        place = try c.decodeIfPresent(String.self, forKey: .p)
        f = try c.decodeIfPresent(String.self, forKey: .f)
        bytes = try c.decodeIfPresent([Int].self, forKey: .b).flatMap { $0.count == 2 && $0[1] > 0 ? $0[0]..<($0[0] + $0[1]) : nil }
        var out: [Run] = []
        if c.contains(.r) {
          var list = try c.nestedUnkeyedContainer(forKey: .r)
          while !list.isAtEnd {
            var r = try list.nestedUnkeyedContainer()
            let a = try r.decode(Int.self), b = try r.decode(Int.self), s = try r.decode(Double.self), e = try r.decode(Double.self)
            let cuts = r.isAtEnd ? [:] : try r.decode([String: Double].self)
            out.append(Run(from: a, to: b, start: s, end: e,
                           cuts: Dictionary(uniqueKeysWithValues: cuts.compactMap { k, v in Int(k).map { ($0, v) } })))
          }
        }
        runs = out
        hizbs = Set(out.flatMap { Array(Quran.hizb(of: $0.from)...Quran.hizb(of: $0.to)) })
    }
}

/// Collection d'enregistrements en prière, triés par passage dans تعديل.
struct Recordings: Decodable {
    let name: String
    let detail: String
    let base: String
    let items: [Recording]
    /// Enregistrements de chaque hizb.
    let byHizb: [Int: [Recording]]
    let byID: [String: Recording]

    private enum Keys: String, CodingKey { case name, detail, base, items }
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = try c.decode(String.self, forKey: .name)
        detail = try c.decode(String.self, forKey: .detail)
        base = try c.decode(String.self, forKey: .base)
        items = try c.decode([Recording].self, forKey: .items)
        var by: [Int: [Recording]] = [:]
        for r in items { for h in r.hizbs { by[h, default: []].append(r) } }
        byHizb = by
        byID = Dictionary(items.map { ($0.u, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Lieu d'une tilawa d'après son enregistrement.
    static func place(_ source: String?) -> String { source.flatMap { dakheel?.byID[$0]?.place } ?? "جامع الدخيل" }

    func url(_ r: Recording, server: String? = nil) -> URL {
        if let f = r.f, f.hasPrefix("https://"), server == nil { return URL(string: f)! }
        return URL(string: (server ?? base) + (r.f ?? r.u) + ".mp3")!
    }

    static let dakheel: Recordings? = {
        guard let url = Bundle.main.url(forResource: "dakheel", withExtension: "json"),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Recordings.self, from: data)
    }()

    /// Enregistrements dont les versets ne sont pas connus : à classer par l'utilisateur.
    var unsorted: [Recording] { items.filter { $0.runs.isEmpty } }

    func touching(_ hizbs: Set<Int>) -> [Recording] {
        if hizbs.count == 1, let h = hizbs.first { return byHizb[h] ?? [] }
        var seen = Set<String>()
        return hizbs.sorted().flatMap { byHizb[$0] ?? [] }.filter { seen.insert($0.u).inserted }
    }
}

/// Garde la tâche de téléchargement pour lire sa progression.
private final class TaskWatch: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    var task: URLSessionTask?
    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { self.task = task }
}
