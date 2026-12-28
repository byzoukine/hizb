import SwiftUI

enum Tab: CaseIterable {
    case khatma, stats, scope, lists, edit, studio
    var title: String {
        switch self {
        case .khatma: return "الختمة"
        case .stats: return "الإحصائيات"
        case .scope: return "محفوظي"
        case .lists: return "القوائم"
        case .edit: return "تعديل"
        case .studio: return "الاستوديو"
        }
    }
    var icon: String {
        switch self {
        case .khatma: return "house"
        case .stats: return "chart.bar"
        case .scope: return "bookmark"
        case .lists: return "music.note.list"
        case .edit: return "pencil"
        case .studio: return "mic"
        }
    }
}

struct RootView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @EnvironmentObject var studio: StudioStore
    @AppStorage("theme") private var themeIndex = 0
    @State private var tab = Tab.khatma
    @State private var forward = true
    @Environment(\.accessibilityReduceMotion) private var still
    @Namespace private var menu
    @State private var showPlayer = false
    /// Appuis sur chaque onglet, pour faire rebondir son icône.
    @State private var hops: [Tab: Int] = [:]

    private var theme: Theme { Theme.at(themeIndex) }
    private var hasMessage: Binding<Bool> {
        Binding(get: { library.message != nil && !showPlayer }, set: { if !$0 { library.message = nil } })
    }

    var body: some View {
        ZStack {
            Backdrop()
            ZStack {
                // L'accueil reste en place pour garder sa position dans la liste.
                HomeView().opacity(tab == .khatma ? 1 : 0).accessibilityHidden(tab != .khatma).allowsHitTesting(tab == .khatma)
                switch tab {
                case .khatma: EmptyView()
                case .stats: StatsView().transition(slide)
                case .scope: ScopeView().transition(slide)
                case .lists: PlaylistsView().transition(slide)
                case .edit: PassagesView().transition(slide)
                case .studio: StudioView().transition(slide)
                }
            }
            // Le contenu s'efface avant de passer sous l'heure.
            .mask(VStack(spacing: 0) {
                LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 14)
                Color.black
            }.ignoresSafeArea(edges: .bottom))
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if studio.recording {
                    if tab != .studio { RecorderBar(recorder: studio.recorder) { tab = .studio }.transition(.opacity) }
                } else if player.hizb != nil { miniPlayer.transition(.move(edge: .bottom).combined(with: .opacity)) }
                HStack(spacing: 2) {
                    ForEach(Tab.allCases, id: \.self) { tabButton($0) }
                }
                .padding(5)
                .background(theme.surf, in: Capsule())
                .shadow(color: .black.opacity(theme.light ? 0.13 : 0.5), radius: 13, y: 8)
            }
            .animation(.snappy(duration: 0.35), value: player.hizb == nil)
            .animation(.snappy(duration: 0.35), value: studio.recording)
            .padding(.bottom, 6).padding(.top, 24)
            .frame(maxWidth: .infinity)
            .background(LinearGradient(colors: [theme.bg.opacity(0), theme.bg], startPoint: .top, endPoint: .center).ignoresSafeArea())
        }
        .sheet(isPresented: $showPlayer) { PlayerView().arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(32) }
        .onChange(of: player.hizb) { old, new in
            if old == nil && new != nil && player.queue == nil { showPlayer = true }
            if new == nil { showPlayer = false }
        }
        // Une lecture lancée pendant une prise (liste, widget) l'arrête et la range.
        .onChange(of: player.isPlaying) { _, on in if on { studio.recorder.finish() } }
        .sensoryFeedback(.selection, trigger: tab)
        .alert("الحزب", isPresented: hasMessage) { Button("حسنًا") {} } message: { Text(library.message ?? "") }
        .arabic(theme)
        .animation(.easeInOut(duration: 0.4), value: themeIndex)
        .onChange(of: themeIndex) { _, _ in player.publishWidget() }
    }

    private func order(_ t: Tab) -> Int { Tab.allCases.firstIndex(of: t) ?? 0 }
    /// La page entre du côté de son icône. Le menu va de droite à gauche.
    private var slide: AnyTransition {
        still ? .opacity : .asymmetric(insertion: .opacity.combined(with: .offset(x: forward ? -34 : 34)), removal: .opacity)
    }

    private func tabButton(_ t: Tab) -> some View {
        let selected = t == tab
        return Button {
            forward = order(t) > order(tab)
            hops[t, default: 0] += 1
            withAnimation(.snappy(duration: 0.32)) { tab = t }
        } label: {
            Image(systemName: t.icon).symbolVariant(selected ? .fill : .none)
                .font(.system(size: 21, weight: .medium))
                .symbolEffect(.bounce, value: hops[t, default: 0])
                .foregroundStyle(selected ? theme.ink : theme.mut)
                .frame(width: 54, height: 50)
                .background { if selected { Capsule().fill(theme.on).matchedGeometryEffect(id: "pill", in: menu) } }
                .contentShape(Capsule())
        }
        .buttonStyle(Press(scale: 0.9))
        .accessibilityLabel(t.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var miniPlayer: some View {
        let n = player.hizb ?? 1
        return HStack(spacing: 14) {
            Button { showPlayer = true } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Text(player.surah.cal).font(.surah(34)).foregroundStyle(theme.gold)
                            .id(player.surah.id).transition(.scale(scale: 0.7).combined(with: .opacity))
                    }
                    .animation(.spring(duration: 0.45, bounce: 0.25), value: player.surah.id).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(player.track?.title ?? "الحزب \(n)، \(player.surah.ar)").font(.ui(15, bold: true)).lineLimit(1)
                            .contentTransition(.numericText()).animation(.smooth(duration: 0.4), value: player.track?.id ?? "\(n)")
                        Text("\(player.queue?.list.title ?? (player.inTour ? "الختمة" : "استماع حر"))، \(clock(player.time))").font(.ui(13)).foregroundStyle(theme.mut)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .accessibilityIdentifier("mini")
            HeartButton(size: 44, font: .title3)
            Button { player.toggle() } label: {
                ZStack {
                    if player.isLoading { ProgressView().tint(theme.gold) }
                    else { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").contentTransition(.symbolEffect(.replace)).font(.title2) }
                }
                .frame(width: 46, height: 48)
            }
            .accessibilityLabel(player.isPlaying ? "إيقاف مؤقت" : "تشغيل")
        }
        .buttonStyle(Press(scale: 0.97))
        .padding(.leading, 18).padding(.trailing, 6).padding(.vertical, 6)
        .background(theme.surf, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 14)
    }
}

/// Une ligne de hizb, utilisée dans la liste et dans les statistiques.
struct HizbRow: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    let hizb: Int
    var note: String?

    var body: some View {
        let current = hizb == player.tour.hizb, done = player.tour.done.contains(hizb)
        Button {
            if current { player.resumeTour() } else { player.open(hizb, inTour: false) }
        } label: {
            HStack(spacing: 14) {
                ZStack {
                    Star().fill(current ? theme.gold : theme.surf)
                    Star().stroke(current || done ? theme.gold : theme.off, lineWidth: done ? 2 : 1.2)
                    Text("\(hizb)").font(.ui(31, bold: true)).foregroundStyle(current ? theme.onb : done ? theme.gold : theme.ink)
                }
                .frame(width: 74, height: 74)
                .accessibilityLabel("الحزب \(hizb)")
                VStack(alignment: .leading, spacing: 2) {
                    Text(Quran.shared.hizb(hizb).open).font(.hafs(21)).fixedSize(horizontal: false, vertical: true)
                    Text(note ?? Quran.shared.range(hizb)).font(.ui(13)).foregroundStyle(current ? theme.gold : theme.mut)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                status(current: current, done: done)
            }
            .padding(.vertical, 8)
            .frame(minHeight: 96)
            .background {
                if current {
                    RoundedRectangle(cornerRadius: 20)
                        .fill(LinearGradient(colors: [theme.on, theme.surf], startPoint: .leading, endPoint: .trailing))
                        .padding(.horizontal, -12)
                }
            }
            .overlay(alignment: .bottom) { if !current { theme.line.frame(height: 1) } }
            .contentShape(Rectangle())
            .animation(.smooth(duration: 0.4), value: current)
            .animation(.smooth(duration: 0.4), value: done)
        }
        .buttonStyle(RowPress())
        .scrollTransition(.animated(.smooth(duration: 0.3))) { view, phase in
            view.opacity(phase.isIdentity ? 1 : 0.55).scaleEffect(phase.isIdentity ? 1 : 0.97)
        }
        .opacity(note == nil && !current && !player.tour.scope.contains(hizb) ? 0.5 : 1)
    }

    @ViewBuilder private func status(current: Bool, done: Bool) -> some View {
        if library.downloading == hizb {
            Text("\(Int(library.progress * 100))%").font(.ui(13, bold: true)).foregroundStyle(theme.gold)
                .contentTransition(.numericText()).animation(.smooth(duration: 0.25), value: Int(library.progress * 100))
        } else if library.files[hizb] == nil {
            Image(systemName: library.selected.remote == nil ? "minus" : "arrow.down.circle")
                .foregroundStyle(theme.mut).accessibilityLabel("غير منزّل")
        } else if current {
            Image(systemName: "play.fill").foregroundStyle(theme.gold)
        } else if done {
            Image(systemName: "checkmark").foregroundStyle(theme.gold).accessibilityLabel("تم")
        }
    }
}
