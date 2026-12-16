import Foundation

enum Period: CaseIterable {
    case week, month, year, all
    var title: String {
        switch self {
        case .week: return "7 أيام"
        case .month: return "30 يومًا"
        case .year: return "سنة"
        case .all: return "الكل"
        }
    }
    /// Nombre de jours, aujourd'hui compris.
    var length: Int? {
        switch self {
        case .week: return 7
        case .month: return 30
        case .year: return 365
        case .all: return nil
        }
    }
}

struct Bar: Identifiable {
    let id: Int
    let label: String
    /// Texte affiché quand on touche la barre.
    let detail: String
    let seconds: Double
    let now: Bool
}

/// Statistiques d'écoute : secondes par jour, hizbs écoutés en entier, khatmas terminées.
struct Stats: Codable {
    var days: [String: Double] = [:]
    /// Depuis le début, par hizb.
    var counts: [Int: Int] = [:]
    /// Par jour puis par hizb. Commence avec la version 0.8.
    var log: [String: [Int: Int]] = [:]
    /// Jour de chaque khatma terminée, et nombre de celles d'avant la version 0.8.
    var rounds: [String] = []
    var oldRounds = 0

    init() {}
    /// Les anciennes statistiques n'ont que `days` et `counts` : elles doivent rester lisibles.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        days = try c.decodeIfPresent([String: Double].self, forKey: .days) ?? [:]
        counts = try c.decodeIfPresent([Int: Int].self, forKey: .counts) ?? [:]
        log = try c.decodeIfPresent([String: [Int: Int]].self, forKey: .log) ?? [:]
        rounds = try c.decodeIfPresent([String].self, forKey: .rounds) ?? []
        oldRounds = try c.decodeIfPresent(Int.self, forKey: .oldRounds) ?? -1
    }

    mutating func heard(_ hizb: Int, on day: String = Stats.key(Date())) {
        counts[hizb, default: 0] += 1
        log[day, default: [:]][hizb, default: 0] += 1
    }

    // MARK: Jours. Les clés « 2026-12-16 » se comparent dans l'ordre des dates.

    static func key(_ date: Date) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return key(c.year ?? 0, c.month ?? 0, c.day ?? 0)
    }
    static func key(_ y: Int, _ m: Int, _ d: Int) -> String { String(format: "%04d-%02d-%02d", y, m, d) }
    static func day(_ back: Int) -> Date {
        Calendar(identifier: .gregorian).date(byAdding: .day, value: -back, to: Date()) ?? Date()
    }
    static func parts(_ key: String) -> (y: Int, m: Int, d: Int) {
        let p = key.split(separator: "-").compactMap { Int($0) }
        return p.count == 3 ? (p[0], p[1], p[2]) : (0, 1, 1)
    }
    /// « 16/12 » pour l'affichage.
    static func short(_ key: String) -> String { let p = parts(key); return "\(p.d)/\(p.m)" }
    /// Numéro du jour, pour savoir si deux jours se suivent.
    private static func ordinal(_ key: String) -> Int {
        let (y0, m, d) = parts(key), y = m <= 2 ? y0 - 1 : y0, era = y / 400, yoe = y - era * 400
        let shifted: Int = m > 2 ? m - 3 : m + 9
        let doy: Int = (153 * shifted + 2) / 5 + d - 1
        let doe: Int = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe
    }

    var today: Double { days[Self.key(Date())] ?? 0 }

    // MARK: Par période

    struct Summary {
        var seconds = 0.0
        /// Même durée, juste avant. Vide pour « tout ».
        var before: Double?
        var activeDays = 0
        var average = 0.0
        var counts: [Int: Int] = [:]
        var rounds = 0
        var best: (day: String, seconds: Double)?
        var longest = 0
        var completed: Int { counts.values.reduce(0, +) }
    }

    func summary(_ period: Period) -> Summary {
        var out = Summary()
        let first = period.length.map { Self.key(Self.day($0 - 1)) } ?? ""
        let inside = days.filter { $0.key >= first && $0.value >= 1 }
        out.seconds = inside.values.reduce(0, +)
        out.activeDays = inside.values.filter { $0 >= 60 }.count
        out.average = out.activeDays == 0 ? 0 : out.seconds / Double(out.activeDays)
        out.best = inside.max { $0.value < $1.value }.map { ($0.key, $0.value) }
        out.longest = Self.longest(inside)
        if let n = period.length {
            let old = Self.key(Self.day(2 * n - 1))
            let sum = days.filter { $0.key >= old && $0.key < first }.values.reduce(0, +)
            if sum >= 60 { out.before = sum }
            for (day, hizbs) in log where day >= first { out.counts.merge(hizbs, uniquingKeysWith: +) }
        } else { out.counts = counts }
        out.rounds = rounds.filter { $0 >= first }.count + (period == .all ? max(0, oldRounds) : 0)
        return out
    }

    private static func longest(_ days: [String: Double]) -> Int {
        var best = 0, run = 0, last = Int.min
        for n in days.filter({ $0.value >= 60 }).keys.map(ordinal).sorted() {
            run = n - 1 == last ? run + 1 : 1
            best = max(best, run)
            last = n
        }
        return best
    }

    /// Jours de suite avec au moins une minute. Aujourd'hui ne casse pas la série s'il est encore vide.
    var streak: Int {
        let on = Set(days.filter { $0.value >= 60 }.keys.map(Self.ordinal)), now = Self.ordinal(Self.key(Date()))
        var n = 0, day = on.contains(now) ? now : now - 1
        while on.contains(day) { n += 1; day -= 1 }
        return n
    }

    func bars(_ period: Period) -> [Bar] {
        if period == .week || period == .month {
            let n = period.length ?? 7, names = ["أحد", "اثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت"]
            return (0..<n).map { i in
                let back = n - 1 - i, date = Self.day(back), key = Self.key(date)
                let name = back == 0 ? "اليوم" : names[Calendar(identifier: .gregorian).component(.weekday, from: date) - 1]
                return Bar(id: i, label: period == .week ? name : (back % 7 == 0 ? Self.short(key) : ""),
                           detail: "\(name) \(Self.short(key))", seconds: days[key] ?? 0, now: back == 0)
            }
        }
        let now = Self.parts(Self.key(Date())), first = days.keys.min().map(Self.parts) ?? now
        let months = (now.y - first.y) * 12 + now.m - first.m + 1
        if period == .all && months > 12 {
            return (first.y...now.y).map { y in
                Bar(id: y, label: "\(y)", detail: "\(y)", seconds: sum("\(y)-"), now: y == now.y)
            }
        }
        return (0..<12).map { i in
            let m = now.y * 12 + now.m - 1 - (11 - i), year = m / 12, month = m % 12 + 1
            return Bar(id: i, label: "\(month)", detail: "\(month)/\(year)",
                       seconds: sum(String(format: "%04d-%02d-", year, month)), now: i == 11)
        }
    }
    private func sum(_ prefix: String) -> Double { days.filter { $0.key.hasPrefix(prefix) }.values.reduce(0, +) }

    /// Dernier jour où ce hizb a été écouté en entier, s'il est connu.
    func last(_ hizb: Int) -> String? { log.filter { $0.value[hizb] != nil }.keys.max() }

    /// Les hizbs les moins écoutés d'abord, puis les plus anciens.
    func weakest(_ scope: Set<Int>) -> [Int] {
        var days: [Int: String] = [:]
        for h in scope { days[h] = last(h) ?? "" }
        return scope.sorted { a, b in
            let x = counts[a] ?? 0, y = counts[b] ?? 0
            if x != y { return x < y }
            let p = days[a] ?? "", q = days[b] ?? ""
            return p == q ? a < b : p < q
        }
    }
}

/// « 3 س 25 د » ou « 25 د ».
func spoken(_ seconds: Double) -> String {
    let m = Int(seconds / 60)
    return m >= 60 ? "\(m / 60) س" + (m % 60 > 0 ? " \(m % 60) د" : "") : "\(m) د"
}
