import SwiftUI
import UniformTypeIdentifiers

/// Copie de toutes les données de l'app dans un dossier visible depuis « Fichiers », et retour depuis ce dossier.
/// Sert à passer d'une installation à une autre sans rien perdre. iOS ne recopie pas le son : la copie ne prend presque pas de place.
struct Backup {
    /// Résumé écrit dans la copie, montré avant de restaurer.
    struct Info: Codable, Equatable {
        var format = 1
        var date = Date()
        var hizb = 1
        var done = 0
        var scope = 60
        var passages = 0
        var takes = 0
        var favorites = 0
        /// Pour savoir si la copie est entière.
        var files = 0
        var bytes: Int64 = 0
    }

    static let name = "نسخة احتياطية", hint = "ضع مجلد النسخة الاحتياطية هنا.txt", parts = ["Recitations", "Studio"]
    private static let infoFile = "info.json", settingsFile = "settings.plist"
    /// Propres à cette installation : cache effaçable, état du widget.
    private static let skipped: Set<String> = ["dakheelCache", "dernierEtat"]

    var support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    var documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    var domain = Bundle.main.bundleIdentifier ?? "Hizb"
    var defaults = UserDefaults.standard

    /// La copie rangée dans « Fichiers ».
    var kept: URL { documents.appendingPathComponent(Self.name, isDirectory: true) }
    /// Copie vérifiée, mise en place au prochain lancement.
    private var waiting: URL { support.appendingPathComponent("Restore", isDirectory: true) }
    /// Ce qu'il y avait avant la dernière restauration.
    private var before: URL { support.appendingPathComponent("BeforeRestore", isDirectory: true) }

    /// La copie la plus récente posée dans le dossier de l'app, quel que soit son nom : « Fichiers » en change parfois.
    /// Une app signée autrement ne reçoit pas toujours le dossier choisi ; celui-ci se lit sans rien demander à iOS.
    func found() -> (url: URL, info: Info)? {
        let all = (try? FileManager.default.contentsOfDirectory(at: documents, includingPropertiesForKeys: nil)) ?? []
        return all.filter { !$0.lastPathComponent.hasPrefix(".") }.compactMap { u in (try? Self.find(u)).map { (url: $0.0, info: $0.1) } }
            .max { $0.info.date < $1.info.date }
    }

    /// Un dossier vide n'apparaît pas dans « Fichiers » : ce petit texte le montre et dit quoi y mettre.
    func invite() {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: documents.path)) ?? []
        guard !all.contains(where: { !$0.hasPrefix(".") }) else { return }
        try? Data("ضع هنا مجلد «\(Self.name)» المنسوخ من التطبيق الآخر، ثم ارجع إلى التطبيق.".utf8).write(to: documents.appendingPathComponent(Self.hint))
    }

    private func settings() -> [String: Any] {
        (defaults.persistentDomain(forName: domain) ?? [:]).filter { k, _ in
            !Self.skipped.contains(k) && !["NS", "Apple", "AK", "com.apple", "WebKit", "INNext", "PK"].contains { k.hasPrefix($0) }
        }
    }

    private static func measure(_ dir: URL) -> (files: Int, bytes: Int64) {
        var n = 0, total: Int64 = 0
        for part in parts {
            let all = FileManager.default.enumerator(at: dir.appendingPathComponent(part), includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey])
            while let u = all?.nextObject() as? URL {
                guard let v = try? u.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), v.isRegularFile == true, u.lastPathComponent != ".DS_Store" else { continue }
                n += 1
                total += Int64(v.fileSize ?? 0)
            }
        }
        return (n, total)
    }

    // MARK: Sauvegarder

    /// La copie précédente n'est remplacée qu'une fois la nouvelle entière.
    @discardableResult
    func make() throws -> Info {
        let fm = FileManager.default, tmp = documents.appendingPathComponent(".new-backup", isDirectory: true)
        try? fm.removeItem(at: tmp)
        defer { try? fm.removeItem(at: tmp) }
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        let saved = settings()
        for part in Self.parts {
            let from = support.appendingPathComponent(part), to = tmp.appendingPathComponent(part)
            if fm.fileExists(atPath: from.path) { try fm.copyItem(at: from, to: to) }
            else { try fm.createDirectory(at: to, withIntermediateDirectories: true) }
        }
        // Conversions du studio en cours : inutiles. Si la liste des prises a changé pendant la copie, mieux vaut recommencer.
        let studio = tmp.appendingPathComponent("Studio")
        for f in try fm.contentsOfDirectory(atPath: studio.path) where f.hasPrefix("tmp-") { try fm.removeItem(at: studio.appendingPathComponent(f)) }
        let list = try? Data(contentsOf: studio.appendingPathComponent("takes.json"))
        guard list == (try? Data(contentsOf: support.appendingPathComponent("Studio/takes.json"))) else {
            throw AppError("الاستوديو يعالج تسجيلًا الآن. أعد المحاولة بعد قليل.")
        }
        try PropertyListSerialization.data(fromPropertyList: saved, format: .binary, options: 0).write(to: tmp.appendingPathComponent(Self.settingsFile))
        var info = Info()
        if let t = (saved["tour"] as? Data).flatMap({ try? JSONDecoder().decode(Tour.self, from: $0) }) {
            info.hizb = t.hizb; info.done = t.doneCount; info.scope = t.scope.count
        }
        info.passages = (saved["passages"] as? Data).flatMap { try? JSONDecoder().decode([Passage].self, from: $0) }?.count ?? 0
        info.takes = list.flatMap { try? JSONDecoder().decode([Take].self, from: $0) }?.count ?? 0
        info.favorites = (saved["favorites"] as? [String])?.count ?? 0
        (info.files, info.bytes) = Self.measure(tmp)
        try JSONEncoder().encode(info).write(to: tmp.appendingPathComponent(Self.infoFile))
        try? fm.removeItem(at: kept)
        try fm.moveItem(at: tmp, to: kept)
        return info
    }

    // MARK: Restaurer

    /// Accepte la copie elle-même ou le dossier qui la contient.
    static func find(_ url: URL) throws -> (URL, Info) {
        for dir in [url, url.appendingPathComponent(name, isDirectory: true)] {
            if let data = try? Data(contentsOf: dir.appendingPathComponent(infoFile)), let info = try? JSONDecoder().decode(Info.self, from: data) {
                guard info.format == 1 else { throw AppError("هذه النسخة من إصدار أحدث. حدّث التطبيق أولًا.") }
                return (dir, info)
            }
        }
        throw AppError("لا توجد نسخة احتياطية في هذا المجلد. اختر مجلد «\(name)».")
    }

    static func peek(_ url: URL) throws -> Info {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        return try find(url).1
    }

    /// Copie la sauvegarde à côté des données actuelles et vérifie qu'elle est entière. Rien n'est remplacé ici.
    func prepare(_ url: URL) throws {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let fm = FileManager.default, (dir, info) = try Self.find(url), tmp = support.appendingPathComponent("Restore-tmp", isDirectory: true)
        try? fm.removeItem(at: tmp)
        defer { try? fm.removeItem(at: tmp) }
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        var failure: Error?, refused: NSError?
        NSFileCoordinator().coordinate(readingItemAt: dir, error: &refused) { u in
            do { try fm.copyItem(at: u, to: tmp) } catch { failure = error }
        }
        if let e = failure ?? refused { throw e }
        let got = Self.measure(tmp)
        guard got.files == info.files, got.bytes == info.bytes, Self.read(tmp) != nil,
              Self.parts.allSatisfy({ fm.fileExists(atPath: tmp.appendingPathComponent($0).path) }) else {
            throw AppError("النسخة غير كاملة، فلم يتغير شيء.")
        }
        try? fm.removeItem(at: waiting)
        try fm.moveItem(at: tmp, to: waiting)
    }

    private static func read(_ dir: URL) -> [String: Any]? {
        (try? Data(contentsOf: dir.appendingPathComponent(settingsFile)))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
    }

    /// Au lancement, avant de lire quoi que ce soit. Interrompue, elle reprend au lancement suivant.
    func apply() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: waiting.path), let new = Self.read(waiting) else { return }
        try? fm.createDirectory(at: before, withIntermediateDirectories: true)
        for part in Self.parts {
            let from = waiting.appendingPathComponent(part), here = support.appendingPathComponent(part), old = before.appendingPathComponent(part)
            guard fm.fileExists(atPath: from.path) else { continue }
            do {
                if fm.fileExists(atPath: here.path) {
                    try? fm.removeItem(at: old)
                    try fm.moveItem(at: here, to: old)
                }
                try fm.moveItem(at: from, to: here)
            } catch {
                // Les données d'avant reviennent à leur place ; nouvel essai au prochain lancement.
                if !fm.fileExists(atPath: here.path) { try? fm.moveItem(at: old, to: here) }
                return
            }
        }
        let now = settings(), old = before.appendingPathComponent(Self.settingsFile)
        try? PropertyListSerialization.data(fromPropertyList: now, format: .binary, options: 0).write(to: old)
        for k in now.keys where new[k] == nil { defaults.removeObject(forKey: k) }
        for (k, v) in new { defaults.set(v, forKey: k) }
        defaults.synchronize()
        try? fm.removeItem(at: waiting)
    }
}

/// بياناتي : sauvegarder et restaurer. Ouverte depuis les options des statistiques.
struct BackupView: View {
    @EnvironmentObject var player: Player
    @EnvironmentObject var library: Library
    @EnvironmentObject var studio: StudioStore
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var here = Backup().found()
    @State private var working = false
    @State private var picking = false
    @State private var chosen: (url: URL, info: Backup.Info)?
    @State private var restored = false
    @State private var problem: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text("بياناتي").font(.ruqaa(34))
                    Spacer()
                    if !restored {
                        Button { dismiss() } label: {
                            Image(systemName: "xmark").font(.system(size: 15, weight: .bold)).foregroundStyle(theme.mut).frame(width: 44, height: 44).contentShape(Rectangle())
                        }
                        .accessibilityLabel("إغلاق")
                    }
                }
                if restored { finished } else { choices }
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        .background(theme.bg.ignoresSafeArea())
        .interactiveDismissDisabled(working || restored)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.folder]) { result in
            do {
                let url = try result.get()
                chosen = (url, try Backup.peek(url))
            } catch { problem = error.localizedDescription }
        }
        .fileDialogDefaultDirectory(here == nil ? nil : Backup().documents)
        .onAppear { Backup().invite() }
        .onChange(of: phase) { _, now in if now == .active, !working { withAnimation(.smooth) { here = Backup().found() } } }
        .alert("استبدال بيانات هذا التطبيق؟", isPresented: Binding(get: { chosen != nil }, set: { if !$0 { chosen = nil } })) {
            Button("استعادة", role: .destructive) { if let chosen { restore(chosen.url) } }
            Button("إلغاء", role: .cancel) {}
        } message: {
            if let chosen { Text("ستحل النسخة محل الختمة والإحصائيات والمقاطع الموجودة هنا.\n" + summary(chosen.info)) }
        }
        .alert("بياناتي", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
            Button("حسنًا", role: .cancel) {}
        } message: { Text(problem ?? "") }
    }

    @ViewBuilder private var choices: some View {
        Text("نسخة من كل شيء: الختمة والمحفوظ والإحصائيات والمفضلة والمقاطع وتسجيلات الاستوديو.").foregroundStyle(theme.mut)
        if let here {
            VStack(alignment: .leading, spacing: 6) {
                Label("النسخة محفوظة", systemImage: "checkmark.circle.fill").font(.ui(16, bold: true)).foregroundStyle(theme.gold)
                Text(summary(here.info))
                Text("مكانها: الملفات، ثم «على الـ iPhone»، ثم «الحزب»، ثم «\(here.url.lastPathComponent)».").font(.ui(13)).foregroundStyle(theme.mut)
                Text("تُحذف هذه النسخة إذا حُذف التطبيق.").font(.ui(13)).foregroundStyle(theme.mut)
            }
            .padding(16).frame(maxWidth: .infinity, alignment: .leading).card(theme).transition(.opacity)
        }
        WideButton(title: working ? "لحظة…" : here == nil ? "إنشاء نسخة احتياطية" : "تحديث النسخة", disabled: working, action: save)
        if let here { outline("استعادة هذه النسخة") { chosen = here } }
        outline(here == nil ? "استعادة نسخة" : "استعادة نسخة من مجلد آخر") { picking = true }
    }

    private func outline(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.ui(17, bold: true)).foregroundStyle(theme.gold)
                .frame(maxWidth: .infinity, minHeight: 54).overlay(Capsule().stroke(theme.line, lineWidth: 1)).contentShape(Capsule())
        }
        .buttonStyle(Press(scale: 0.97)).disabled(working)
    }

    @ViewBuilder private var finished: some View {
        Label("النسخة جاهزة", systemImage: "checkmark.circle.fill").font(.ui(18, bold: true)).foregroundStyle(theme.gold)
        Text("أغلق التطبيق ثم افتحه من جديد لتظهر بياناتك.")
        WideButton(title: "إغلاق التطبيق") { exit(0) }
    }

    private func summary(_ i: Backup.Info) -> String {
        let day = Calendar(identifier: .gregorian).dateComponents([.day, .month, .year], from: i.date)
        return "\(day.day ?? 1)-\(day.month ?? 1)-\(day.year ?? 0) · الحزب \(i.hizb) · تم \(i.done) من \(i.scope)\nالمقاطع: \(i.passages) · التسجيلات: \(i.takes) · المفضلة: \(i.favorites)"
    }

    /// Rien ne doit s'écrire pendant la copie.
    private func quiet() -> Bool {
        guard !studio.recording, !studio.importing, library.pack == nil, library.downloading == nil else {
            problem = "انتظر انتهاء التسجيل أو التنزيل أولًا."
            return false
        }
        player.pause()
        return true
    }

    private func save() {
        guard quiet() else { return }
        working = true
        Task {
            do {
                let done = try await Task.detached { try Backup().make() }.value
                withAnimation(.smooth) { here = (Backup().kept, done) }
            } catch { problem = error.localizedDescription }
            working = false
        }
    }

    private func restore(_ url: URL) {
        guard quiet() else { return }
        working = true
        Task {
            do {
                try await Task.detached { try Backup().prepare(url) }.value
                withAnimation(.smooth) { restored = true }
            } catch { problem = error.localizedDescription }
            working = false
        }
    }
}
