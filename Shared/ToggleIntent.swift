import AppIntents

/// Lancer ou arrêter la tournée depuis le widget. S'exécute dans l'app, sans l'ouvrir.
struct ToggleTourIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "تشغيل الجولة أو إيقافها"
    static var description = IntentDescription("يشغّل الحزب الحالي من الجولة أو يوقفه.")

    func perform() async throws -> some IntentResult {
        // Le widget se redessine dès le retour : on attend que la lecture ait vraiment changé d'état.
        let before = await MainActor.run { () -> Bool in
            let old = IntentBridge.playing?() ?? false
            IntentBridge.toggle?()
            return old
        }
        for _ in 0..<30 {
            if await MainActor.run(body: { IntentBridge.playing?() ?? !before }) != before { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        return .result()
    }
}

/// Le lecteur de l'app s'inscrit ici ; le widget, lui, n'a pas de lecteur.
enum IntentBridge {
    @MainActor static var toggle: (() -> Void)?
    @MainActor static var playing: (() -> Bool)?
}
