import Foundation

/// Ce que le widget affiche, écrit par l'app dans le dossier partagé avec lui.
struct WidgetState: Codable, Equatable {
    var hizb = 1
    var surah = ""
    var done = 0
    var total = 60
    var playing = false
    var theme = 0

    static let kind = "HizbSmall"

    /// Dossier partagé. Sideloadly peut renommer l'identifiant de l'app : on essaie les deux formes.
    static var folder: URL? {
        var base = Bundle.main.bundleIdentifier ?? "ch.byzoukine.hizb"
        if base.hasSuffix(".widget") { base.removeLast(".widget".count) }
        for id in ["group." + base, "group.ch.byzoukine.hizb"] {
            if let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id) { return url }
        }
        return nil
    }

    static func load() -> WidgetState? {
        guard let url = folder?.appendingPathComponent("widget.json"), let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetState.self, from: data)
    }

    func save() {
        guard let url = Self.folder?.appendingPathComponent("widget.json") else { return }
        try? JSONEncoder().encode(self).write(to: url, options: .atomic)
    }
}
