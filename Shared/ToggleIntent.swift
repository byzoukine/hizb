import AppIntents

/// Lancer ou arrêter la tournée depuis le widget. S'exécute dans l'app, sans l'ouvrir.
struct ToggleTourIntent: AudioPlaybackIntent {
    static var title: LocalizedStringResource = "تشغيل الجولة أو إيقافها"
    static var description = IntentDescription("يشغّل الحزب الحالي من الجولة أو يوقفه.")

    func perform() async throws -> some IntentResult {
        await MainActor.run { IntentBridge.toggle?() }
        return .result()
    }
}

/// Le lecteur de l'app s'inscrit ici ; le widget, lui, n'a pas de lecteur.
enum IntentBridge {
    @MainActor static var toggle: (() -> Void)?
}
