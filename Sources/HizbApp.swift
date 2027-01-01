import SwiftUI

@main
struct HizbApp: App {
    @StateObject private var library: Library
    @StateObject private var player: Player
    @StateObject private var studio: StudioStore
    @Environment(\.scenePhase) private var phase

    init() {
        Backup().apply()
        let l = Library()
        l.startMonitoring()
        _library = StateObject(wrappedValue: l)
        _player = StateObject(wrappedValue: Player(library: l))
        _studio = StateObject(wrappedValue: StudioStore())
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environmentObject(library)
                .environmentObject(player)
                .environmentObject(studio)
        }
        .onChange(of: phase) { _, new in
            if new != .active { player.savePosition(force: true) }
        }
    }
}

extension View {
    /// Interface en arabe, de droite à gauche, avec des chiffres 0 à 9, aux couleurs du thème.
    func arabic(_ theme: Theme) -> some View {
        environment(\.layoutDirection, .rightToLeft)
            .environment(\.locale, Locale(identifier: "ar@numbers=latn"))
            .environment(\.theme, theme)
            .preferredColorScheme(theme.light ? .light : .dark)
            .tint(theme.gold)
            .font(.ui(15))
            .foregroundStyle(theme.ink)
    }
}
