import Foundation

struct Surah: Codable, Identifiable {
    let id: Int
    let ar: String
    /// Caractère de la police SurahNames : le nom calligraphié.
    let cal: String
    /// Premiers mots de la sourate.
    let open: String
}

struct HizbPart: Codable { let s: Int; let a: Int; let b: Int }

struct Hizb: Codable, Identifiable {
    let id: Int
    let parts: [HizbPart]
    /// Premiers mots du hizb, en écriture othmani.
    let open: String
}

/// Découpage des 60 hizbs, numérotation Hafs (6236 versets).
struct Quran: Codable {
    let surahs: [Surah]
    /// Le mot « sourate » calligraphié.
    let icon: String
    let hizbs: [Hizb]

    static let shared: Quran = {
        let url = Bundle.main.url(forResource: "quran", withExtension: "json")!
        return try! JSONDecoder().decode(Quran.self, from: Data(contentsOf: url))
    }()

    func hizb(_ n: Int) -> Hizb { hizbs[n - 1] }
    func firstSurah(_ n: Int) -> Surah { surahs[hizb(n).parts[0].s - 1] }

    func range(_ n: Int) -> String {
        let p = hizb(n).parts, f = p[0], l = p[p.count - 1]
        let a = surahs[f.s - 1].ar, b = surahs[l.s - 1].ar
        return p.count == 1 ? "\(a)، من \(f.a) إلى \(l.b)" : "من \(a) \(f.a) إلى \(b) \(l.b)"
    }

    // MARK: Numérotation continue des versets, de 1 à 6236

    static let ayahCounts: [Int] = {
        var out = Array(repeating: 0, count: 114)
        for h in shared.hizbs { for p in h.parts { out[p.s - 1] = max(out[p.s - 1], p.b) } }
        return out
    }()
    private static let offsets: [Int] = {
        var out: [Int] = [], total = 0
        for n in ayahCounts { out.append(total); total += n }
        return out
    }()
    private static let bounds: [ClosedRange<Int>] = shared.hizbs.map { h in
        let f = h.parts[0], l = h.parts[h.parts.count - 1]
        return verse(f.s, f.a)...verse(l.s, l.b)
    }

    static func verse(_ surah: Int, _ ayah: Int) -> Int { offsets[surah - 1] + ayah }
    static func place(_ verse: Int) -> (surah: Int, ayah: Int) {
        let i = offsets.lastIndex { $0 < verse } ?? 0
        return (i + 1, verse - offsets[i])
    }
    static func bounds(_ hizb: Int) -> ClosedRange<Int> { bounds[hizb - 1] }
    static func hizb(of verse: Int) -> Int { (bounds.firstIndex { $0.contains(verse) } ?? 59) + 1 }

    static func text(_ from: Int, _ to: Int) -> String {
        let a = place(from), b = place(to), q = shared.surahs
        if a.surah != b.surah { return "من \(q[a.surah - 1].ar) \(a.ayah) إلى \(q[b.surah - 1].ar) \(b.ayah)" }
        return "\(q[a.surah - 1].ar)، " + (a.ayah == b.ayah ? "الآية \(a.ayah)" : "من \(a.ayah) إلى \(b.ayah)")
    }
}

/// Récitation continue : pour chaque hizb, les octets exacts à prendre dans les sourates entières,
/// et l'instant où commence chaque verset.
struct Continuous: Codable {
    struct Part: Codable { let s: Int; let from: Int; let to: Int; let size: Int }
    struct Cut: Codable { let parts: [Part]; let marks: [Double]; let length: Double }
    let base: String
    let hizbs: [Cut]

    static let shared: Continuous = {
        let url = Bundle.main.url(forResource: "dossari", withExtension: "json")!
        return try! JSONDecoder().decode(Continuous.self, from: Data(contentsOf: url))
    }()

    /// Début de chaque verset si tout le Coran se suivait. Sert à estimer une place dans un autre enregistrement.
    private static let line: [Double] = {
        var out: [Double] = [], at = 0.0
        for h in shared.hizbs { out += h.marks.map { at + $0 }; at += h.length }
        return out + [at]
    }()
    /// Place probable du début de `verse` dans un enregistrement qui va de `from` à `to`, entre 0 et 1.
    static func share(of verse: Int, from: Int, to: Int) -> Double {
        let whole: Double = line[to] - line[from - 1]
        return (line[verse - 1] - line[from - 1]) / whole
    }
    /// Verset probable à cet endroit de l'enregistrement.
    static func verse(at share: Double, from: Int, to: Int) -> Int {
        let t = line[from - 1] + share * (line[to] - line[from - 1])
        return (from...to).last { line[$0 - 1] <= t } ?? from
    }
}
