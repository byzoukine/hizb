import Foundation

/// Récitation de ناصر القطامي : chaque hizb en parties (une par sourate), prises dans les sourates entières en ligne.
struct Qatami {
    static let prefix = "qt:", name = "ناصر القطامي"
    /// Nom du fichier d'une partie : « qt:58:2 » → « qt-58-2 ».
    static func key(_ id: String) -> String { id.replacingOccurrences(of: ":", with: "-") }

    /// Parties de chaque hizb.
    let parts: [[Passage]]
    let byID: [String: Passage]
    let slices: [String: (url: URL, from: Int, to: Int, size: Int)]

    func size(_ hizb: Int) -> Int64 { parts[hizb - 1].reduce(0) { $0 + Int64(slices[$1.id]!.to - slices[$1.id]!.from) } }

    static let shared: Qatami = {
        struct Data1: Decodable { let base: String; let level: Double; let hizbs: [Cut]; let other: [String: String] }
        struct Cut: Decodable { let parts: [Part]; let marks: [Double]; let length: Double }
        struct Part: Decodable { let s: Int; let from: Int; let to: Int; let size: Int }
        let url = Bundle.main.url(forResource: "qatami", withExtension: "json")!
        let data = try! JSONDecoder().decode(Data1.self, from: Data(contentsOf: url))
        var all: [[Passage]] = [], byID: [String: Passage] = [:], slices: [String: (url: URL, from: Int, to: Int, size: Int)] = [:]
        for (i, cut) in data.hizbs.enumerated() {
            var k = 0, list: [Passage] = []
            let spans = Quran.shared.hizb(i + 1).parts
            for (j, part) in cut.parts.enumerated() {
                let count = spans[j].b - spans[j].a + 1, start = cut.marks[k]
                let end = k + count < cut.marks.count ? cut.marks[k + count] : cut.length
                let id = "\(prefix)\(i + 1):\(j)"
                var p = Passage(id: id, name: name, file: key(id) + ".mp3", from: Quran.verse(part.s, spans[j].a), to: Quran.verse(part.s, spans[j].b),
                                start: 0, end: end - start, level: data.level)
                p.marks = cut.marks[k..<(k + count)].map { $0 - start }
                list.append(p)
                byID[id] = p
                slices[id] = (URL(string: data.other["\(part.s)"] ?? data.base + String(format: "%03d.mp3", part.s))!, part.from, part.to, part.size)
                k += count
            }
            all.append(list)
        }
        return Qatami(parts: all, byID: byID, slices: slices)
    }()
}

/// Un élément de playlist. Sa clé suffit à le retrouver, même si le fichier a été téléchargé ou effacé entre-temps.
struct Track: Identifiable, Equatable {
    /// « base:from-to », « qt:from-to », « dk:tilawa:from-to », « hm:from-to » ou « me:morceau:from-to ».
    let id: String
    let title: String
    let detail: String
    let from: Int
    let to: Int
    let pieces: [Piece]
    var hizb: Int { Quran.hizb(of: from) }
    /// Sourate du Haram lue directement en ligne.
    var stream: String? { pieces.count == 1 ? pieces[0].passage.flatMap { $0.hasPrefix(Pack.prefix) ? $0 : nil } : nil }
}

enum Playlist: String, CaseIterable, Identifiable {
    case favorites, base, dakheel, haram, qatami, mine
    var id: String { rawValue }
    var title: String {
        switch self {
        case .favorites: return "المفضلة"
        case .base: return "الترتيل الأساسي"
        case .dakheel: return "جامع الدخيل"
        case .haram: return "الحرم المكي"
        case .qatami: return Qatami.name
        case .mine: return "مقاطعي"
        }
    }
}

extension Library {
    // MARK: Clés

    /// Clé du morceau en cours de lecture, pour l'ajouter aux favoris.
    func key(for piece: Piece) -> String {
        let range = "\(piece.from)-\(piece.to)"
        guard let id = piece.passage else { return "base:" + range }
        if id.hasPrefix(Qatami.prefix) { return "qt:" + range }
        guard let p = passage(id) else { return "base:" + range }
        if let u = p.source, id.hasPrefix(Self.remotePrefix) || p.group == Recordings.dakheel?.name { return "dk:\(u):\(range)" }
        if p.group == Pack.haram.name { return "hm:" + range }
        return "me:\(id):\(range)"
    }

    /// Retrouve l'élément. Rien s'il n'existe plus.
    func track(_ key: String) -> Track? {
        let c = key.components(separatedBy: ":")
        guard c.count >= 2, let r = c.last?.components(separatedBy: "-").compactMap({ Int($0) }), r.count == 2,
              r[0] <= r[1], r[0] >= 1, r[1] <= 6236 else { return nil }
        let from = r[0], to = r[1], h = Quran.hizb(of: from), whole = Quran.bounds(h) == from...to
        let title = whole ? "الحزب \(h)" : Quran.text(from, to), place = whole ? Quran.shared.range(h) : "الحزب \(h)"
        func one(_ p: Passage, _ title: String, _ detail: String) -> Track { Track(id: key, title: title, detail: detail, from: from, to: to, pieces: [Piece(passage: p.id, from: from, to: to)]) }
        switch c[0] {
        case "base":
            guard Quran.hizb(of: to) == h else { return nil }
            return Track(id: key, title: title, detail: "\(selected.name) · \(place)", from: from, to: to, pieces: [Piece(passage: nil, from: from, to: to)])
        case "qt":
            let pieces = (h...Quran.hizb(of: to)).flatMap { Qatami.shared.parts[$0 - 1] }.filter { $0.from <= to && $0.to >= from }
                .map { Piece(passage: $0.id, from: max(from, $0.from), to: min(to, $0.to)) }
            return Track(id: key, title: title, detail: "\(Qatami.name) · \(place)", from: from, to: to, pieces: pieces)
        case "dk" where c.count == 3:
            guard let p = passages.first(where: { $0.source == c[1] && $0.slice(from, to) != nil }) ?? remoteDakheel(c[1], from, to) else { return nil }
            let year = Recordings.dakheel?.items.first { $0.u == c[1] }?.y
            return one(p, title, "جامع الدخيل" + (year.map { " \($0)هـ" } ?? "") + " · \(place)")
        case "hm":
            guard let p = passages.first(where: { $0.group == Pack.haram.name && $0.slice(from, to) != nil })
                    ?? Pack.remote.first(where: { $0.from == from && $0.to == to }) else { return nil }
            let full = p.from == from && p.to == to
            return one(p, full ? "سورة " + p.name : title, "الحرم المكي · الحزب \(h)" + (Quran.hizb(of: to) > h ? "–\(Quran.hizb(of: to))" : ""))
        case "me" where c.count == 3:
            guard let p = passages.first(where: { $0.id == c[1] }), p.slice(from, to) != nil else { return nil }
            return one(p, p.name, Quran.text(from, to))
        default: return nil
        }
    }

    /// Peut être lu tout de suite : sur l'iPhone, ou en ligne.
    func playable(_ t: Track) -> Bool {
        if online { return true }
        return t.pieces.allSatisfy { p in
            guard let id = p.passage else { return files[t.hizb] != nil }
            if id.hasPrefix(Qatami.prefix) { return hasQatami(id) }
            if id.hasPrefix(Pack.prefix) { return false }
            return passage(id).map { FileManager.default.fileExists(atPath: url(of: $0).path) } ?? false
        }
    }

    // MARK: Contenu

    func keys(in list: Playlist) -> [String] {
        func range(_ p: Passage) -> String { "\(p.from)-\(p.to)" }
        func whole(_ h: Int) -> String { "\(Quran.bounds(h).lowerBound)-\(Quran.bounds(h).upperBound)" }
        switch list {
        case .favorites: return favorites
        case .base: return (1...60).map { "base:" + whole($0) }
        case .qatami: return (1...60).map { "qt:" + whole($0) }
        case .haram: return Pack.remote.map { "hm:" + range($0) }
        case .mine: return passages.filter { Mine.contains($0) }.sorted { $0.from < $1.from }.map { "me:\($0.id):\(range($0))" }
        case .dakheel:
            let local = passages.filter { $0.group == Recordings.dakheel?.name && $0.source != nil }
            var seen = Set<String>()
            return (local + allRemoteDakheel).sorted { ($0.from, $0.to) < ($1.from, $1.to) }
                .map { "dk:\($0.source!):\(range($0))" }.filter { seen.insert($0).inserted }
        }
    }

    // MARK: Favoris

    func isFavorite(_ key: String) -> Bool { favorites.contains(key) }
    /// Le dernier ajouté passe en tête.
    func toggleFavorite(_ key: String) {
        if let i = favorites.firstIndex(of: key) { favorites.remove(at: i) } else { favorites.insert(key, at: 0) }
    }
}
