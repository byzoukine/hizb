import Foundation
import notify

/// Ce que le widget affiche, envoyé par l'app.
struct WidgetState: Codable, Equatable {
    var hizb = 1
    /// Numéro de la sourate, 0 si inconnue.
    var surah = 0
    var done = 0
    var total = 60
    var playing = false
    var theme = 0

    static let kind = "HizbSmall"
    static let names = "الفاتحة|البقرة|آل عمران|النساء|المائدة|الأنعام|الأعراف|الأنفال|التوبة|يونس|هود|يوسف|الرعد|إبراهيم|الحجر|النحل|الإسراء|الكهف|مريم|طه|الأنبياء|الحج|المؤمنون|النور|الفرقان|الشعراء|النمل|القصص|العنكبوت|الروم|لقمان|السجدة|الأحزاب|سبإ|فاطر|يسٓ|الصافات|صٓ|الزمر|غافر|فصلت|الشورى|الزخرف|الدخان|الجاثية|الأحقاف|محمد|الفتح|الحجرات|قٓ|الذاريات|الطور|النجم|القمر|الرحمن|الواقعة|الحديد|المجادلة|الحشر|الممتحنة|الصف|الجمعة|المنافقون|التغابن|الطلاق|التحريم|الملك|القلم|الحاقة|المعارج|نوح|الجن|المزمل|المدثر|القيامة|الإنسان|المرسلات|النبإ|النازعات|عبس|التكوير|الانفطار|المطففين|الانشقاق|البروج|الطارق|الأعلى|الغاشية|الفجر|البلد|الشمس|الليل|الضحى|الشرح|التين|العلق|القدر|البينة|الزلزلة|العاديات|القارعة|التكاثر|العصر|الهمزة|الفيل|قريش|الماعون|الكوثر|الكافرون|النصر|المسد|الإخلاص|الفلق|الناس".components(separatedBy: "|")
    var surahName: String { (1...114).contains(surah) ? Self.names[surah - 1] : "" }

    // MARK: Dossier partagé

    /// Groupes réellement accordés à l'installation : Sideloadly peut les renommer, ou n'en donner aucun.
    private static let groups: [String] = {
        var ids: [String] = []
        if let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"), let data = try? Data(contentsOf: url),
           let a = data.range(of: Data("<?xml".utf8)), let b = data.range(of: Data("</plist>".utf8), in: a.lowerBound..<data.endIndex),
           let plist = try? PropertyListSerialization.propertyList(from: data[a.lowerBound..<b.upperBound], format: nil) as? [String: Any],
           let rights = plist["Entitlements"] as? [String: Any] {
            ids = rights["com.apple.security.application-groups"] as? [String] ?? []
        }
        return ids.filter { $0.contains("hizb") }.sorted() + ["group.ch.byzoukine.hizb"]
    }()
    private static let file: URL? = groups.lazy
        .compactMap { FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0) }.first?
        .appendingPathComponent("widget.json")

    // MARK: Canal direct, sans aucun droit Apple : 64 bits lisibles tant que l'app est en vie

    private static let channel = "ch.byzoukine.hizb.widget.state"
    private static let mark: UInt64 = 0x5A
    /// Gardé ouvert par l'app : le système oublie la valeur quand plus personne n'écoute.
    private static var token: Int32 = {
        var t: Int32 = 0
        return notify_register_check(channel, &t) == NOTIFY_STATUS_OK ? t : -1
    }()

    var packed: UInt64 {
        let fields: [(Int, UInt64)] = [(hizb, 7), (surah, 7), (done, 7), (total, 7), (theme, 4), (playing ? 1 : 0, 1)]
        return fields.reduce(Self.mark) { $0 << $1.1 | UInt64(min(max($1.0, 0), (1 << Int($1.1)) - 1)) }
    }
    init?(packed v: UInt64) {
        guard v >> 33 == Self.mark else { return nil }
        playing = v & 1 == 1
        theme = Int(v >> 1 & 15)
        total = Int(v >> 5 & 127)
        done = Int(v >> 12 & 127)
        surah = Int(v >> 19 & 127)
        hizb = Int(v >> 26 & 127)
    }
    init(hizb: Int = 1, surah: Int = 0, done: Int = 0, total: Int = 60, playing: Bool = false, theme: Int = 0) {
        self.hizb = hizb; self.surah = surah; self.done = done; self.total = total; self.playing = playing; self.theme = theme
    }

    /// Valeur du canal direct, ou rien si l'app est fermée.
    static func live() -> WidgetState? {
        var t: Int32 = 0, v: UInt64 = 0
        guard notify_register_check(channel, &t) == NOTIFY_STATUS_OK else { return nil }
        defer { notify_cancel(t) }
        guard notify_get_state(t, &v) == NOTIFY_STATUS_OK else { return nil }
        return WidgetState(packed: v)
    }

    // MARK: Lecture par le widget, écriture par l'app

    static func load() -> WidgetState? {
        let memory = UserDefaults.standard, key = "dernierEtat"
        if let now = live() {
            memory.set(try? JSONEncoder().encode(now), forKey: key)
            return now
        }
        // App fermée : le dernier état connu, forcément à l'arrêt.
        let data = file.flatMap { try? Data(contentsOf: $0) } ?? memory.data(forKey: key)
        var old = data.flatMap { try? JSONDecoder().decode(WidgetState.self, from: $0) }
        old?.playing = false
        return old
    }

    func save() {
        if Self.token >= 0 { notify_set_state(Self.token, packed) }
        if let url = Self.file { try? JSONEncoder().encode(self).write(to: url, options: .atomic) }
    }
}
