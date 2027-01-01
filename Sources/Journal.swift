import AVFoundation

/// Petit journal des pannes, dans « Fichiers » à côté de la sauvegarde : il reste sur l'iPhone et dit la vraie cause d'un message.
enum Journal {
    static let file = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("سجل الأعطال.txt")
    private static let line = DispatchQueue(label: "journal")

    static func note(_ what: String, _ error: Error? = nil) {
        let now = ISO8601DateFormatter().string(from: Date())
        var text = "\(now) \(what)", e = error as NSError?, depth = 0
        while let now = e, depth < 4 {
            text += " | \(now.domain) \(now.code) \(now.localizedDescription)"
            e = now.userInfo[NSUnderlyingErrorKey] as? NSError
            depth += 1
        }
        line.async {
            let old = (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n").suffix(199).map(String.init) ?? []
            try? ((old + [text]).joined(separator: "\n") + "\n").write(to: file, atomically: true, encoding: .utf8)
        }
    }

    /// Vrai si la panne vient du réseau, et non du système audio de l'iPhone.
    static func network(_ error: Error?) -> Bool {
        var e = error as NSError?
        while let now = e {
            if now.domain == NSURLErrorDomain { return true }
            e = now.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return false
    }
}
