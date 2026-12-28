import SwiftUI

struct HomeView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var showRecitations = false
    @State private var showThemes = false
    private let quran = Quran.shared

    var body: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                topBar
                hero
                HStack {
                    Text("الأحزاب").font(.ruqaa(28))
                    Spacer()
                    downloadAllButton
                }
                .padding(.top, 22)
                ForEach(1...60, id: \.self) { HizbRow(hizb: $0).edgeFade() }
            }
            .padding(.horizontal, 20)
            .padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $showRecitations) { RecitationsView().arabic(theme) }
        .sheet(isPresented: $showThemes) { ThemesView().presentationDetents([.height(600)]).presentationCornerRadius(28) }
    }

    private var topBar: some View {
        HStack {
            Color.clear.frame(width: 48, height: 48)
            Spacer()
            Button { showRecitations = true } label: {
                HStack(spacing: 6) {
                    Text(library.selected.name).lineLimit(1)
                    Image(systemName: "chevron.down").font(.caption2.bold())
                }
                .foregroundStyle(theme.mut).frame(minHeight: 48).contentShape(Rectangle())
            }
            .accessibilityHint("تغيير التلاوة")
            Spacer()
            Button { showThemes = true } label: {
                Image(systemName: "paintpalette").font(.title3).frame(width: 48, height: 48).contentShape(Rectangle())
            }
            .accessibilityLabel("المظهر")
        }
        .buttonStyle(Press(scale: 0.97))
    }

    private var hero: some View {
        let n = player.tour.hizb, surah = player.tourSurah
        return VStack(spacing: 2) {
            ArchScene(tour: player.tour) { w in
                VStack(spacing: w * 0.02) {
                    Text("الحزب \(n)").font(.ui(24, bold: true)).foregroundStyle(theme.ink)
                        .contentTransition(.numericText(value: Double(n)))
                    Text(surah.cal).font(.surah(w * 0.215)).foregroundStyle(theme.gold).accessibilityLabel(surah.ar)
                        .id(surah.id).transition(.scale(scale: 0.8).combined(with: .opacity))
                    Text(surah.id == quran.firstSurah(n).id ? quran.hizb(n).open : surah.open).font(.hafs(w * 0.079)).multilineTextAlignment(.center)
                        .minimumScaleFactor(0.6)
                }
                .frame(width: w * 0.7, height: w * 0.66)
                .offset(y: w * 0.01)
                .animation(.smooth(duration: 0.45), value: n * 1000 + surah.id)
            }
            .frame(height: 396)
            Medal(icon: heroIcon, label: playingTour ? "إيقاف مؤقت" : heroTitle, active: playingTour) {
                if playingTour { player.pause() } else { player.resumeTour() }
            }
                .padding(.top, -72)
                .disabled(library.downloading == n)
            Text(heroTitle).font(.ui(17, bold: true)).contentTransition(.numericText())
                .animation(.smooth(duration: 0.3), value: heroTitle)
            Text("أتممت \(player.tour.doneCount) من \(player.tour.scope.count)، الختمة \(player.tour.rounds + 1)").foregroundStyle(theme.mut)
                .contentTransition(.numericText()).animation(.smooth(duration: 0.4), value: player.tour.doneCount)
        }
    }

    private var needsDownload: Bool { library.files[player.tour.hizb] == nil && library.selected.remote != nil }
    /// La tournée est en train de jouer : le bouton devient pause.
    private var playingTour: Bool { player.isPlaying && player.inTour }
    private var heroIcon: String { playingTour ? "pause.fill" : needsDownload ? "arrow.down" : "play.fill" }
    private var heroTitle: String {
        if library.downloading == player.tour.hizb { return "جارٍ التنزيل \(Int(library.progress * 100))%" }
        if player.loadingKey == "hizb-\(player.tour.hizb)" { return "جارٍ تحضير التلاوة…" }
        if needsDownload { return "تنزيل واستماع" }
        return player.resumeTitle
    }

    @ViewBuilder private var downloadAllButton: some View {
        if library.isDownloadingAll {
            Button("إيقاف (\(library.files.count)/60)") { library.cancel() }
                .font(.ui(15, bold: true)).foregroundStyle(theme.gold).frame(minHeight: 44)
        } else if library.selected.remote != nil && library.files.count < 60 && library.downloading == nil {
            Button("تنزيل الكل") { library.downloadAll() }
                .font(.ui(15, bold: true)).foregroundStyle(theme.gold).frame(minHeight: 44)
        }
    }
}

/// Choix du thème, avec une miniature de chaque, et l'icône de l'app assortie.
struct ThemesView: View {
    @AppStorage("theme") private var index = 0
    /// L'icône suit le thème choisi.
    @AppStorage("iconFollows") private var follows = true
    @State private var icon = UIApplication.shared.alternateIconName

    var body: some View {
        let theme = Theme.at(index)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("المظهر").font(.ruqaa(28))
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10, alignment: .top), count: 4), spacing: 14) {
                    ForEach(Theme.all.indices, id: \.self) { i in
                        Button {
                            index = i
                            if follows { setIcon(i) }
                        } label: {
                            VStack(spacing: 6) {
                                thumbnail(Theme.all[i])
                                    .overlay(RoundedRectangle(cornerRadius: 14).stroke(i == index ? theme.red : theme.line, lineWidth: i == index ? 3 : 1))
                                Text(Theme.all[i].name).font(.ui(12, bold: i == index)).lineLimit(2)
                            }
                        }
                        .buttonStyle(Press(scale: 0.97))
                        .accessibilityAddTraits(i == index ? .isSelected : [])
                    }
                }
                .sensoryFeedback(.selection, trigger: index)
                Text("أيقونة التطبيق").font(.ruqaa(24)).padding(.top, 14)
                Toggle("تتبع لون المظهر", isOn: $follows)
                    .font(.ui(15)).tint(theme.gold)
                    .onChange(of: follows) { _, on in if on { setIcon(index) } }
                ScrollView(.horizontal) {
                    HStack(spacing: 12) {
                        ForEach(Theme.all.indices, id: \.self) { i in
                            let chosen = (icon ?? "AppIcon") == Self.iconName(i)
                            Button {
                                follows = false
                                setIcon(i)
                            } label: {
                                Image("IconPreview\(i)").resizable().frame(width: 62, height: 62)
                                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                                        .stroke(chosen ? theme.red : .clear, lineWidth: 3).padding(-4))
                                    .scaleEffect(chosen ? 1 : 0.92)
                                    .animation(.spring(duration: 0.3), value: chosen)
                            }
                            .buttonStyle(Press())
                            .accessibilityLabel("أيقونة " + Theme.all[i].name)
                            .accessibilityAddTraits(chosen ? .isSelected : [])
                        }
                    }
                    .padding(.vertical, 6).padding(.horizontal, 4)
                }
                .scrollIndicators(.hidden)
            }
            .padding(20)
        }
        .background(theme.bg.ignoresSafeArea())
        .arabic(theme)
    }

    static func iconName(_ i: Int) -> String { i == 0 ? "AppIcon" : "AppIcon-\(i)" }

    private func setIcon(_ i: Int) {
        let name: String? = i == 0 ? nil : Self.iconName(i)
        guard UIApplication.shared.supportsAlternateIcons, UIApplication.shared.alternateIconName != name else { return }
        UIApplication.shared.setAlternateIconName(name) { error in
            if error == nil { Task { @MainActor in icon = name } }
        }
    }

    private func thumbnail(_ t: Theme) -> some View {
        ZStack {
            LinearGradient(colors: [t.hi, t.bg], startPoint: .top, endPoint: .bottom)
            Arch().fill(t.bg).frame(width: 52, height: 61).offset(y: -10)
            Arch(inset: 0, closed: false).stroke(t.gold, lineWidth: 1.5).frame(width: 52, height: 61).offset(y: -10)
            VStack(spacing: 5) {
                Capsule().fill(t.gold).frame(width: 26, height: 5)
                Capsule().fill(t.ink).frame(width: 22, height: 3)
            }
            .offset(y: -12)
            Star().inset(0, fill: t.bg, stroke: t.gold).frame(width: 32, height: 32).offset(y: 20)
            Circle().fill(t.b2).frame(width: 18, height: 18).offset(y: 20)
        }
        .frame(height: 108).frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14))
        .accessibilityHidden(true)
    }
}
