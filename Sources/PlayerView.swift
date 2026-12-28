import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var dragging: Double?
    /// Déplacement du contenu de l'arche sous le doigt.
    @State private var pull: CGFloat = 0
    @State private var spins = 0.0
    private let quran = Quran.shared

    var body: some View {
        let n = player.hizb ?? player.tour.hizb
        let surah = player.surah(at: dragging ?? player.time)
        let opening = surah.id == quran.firstSurah(n).id ? quran.hizb(n).open : surah.open
        VStack(spacing: 8) {
            ZStack {
                Text(player.queue.map { "قائمة: " + $0.list.title } ?? (player.inTour ? "الختمة" : "استماع حر")).foregroundStyle(theme.mut)
                HStack {
                    Button { dismiss() } label: { Image(systemName: "chevron.down").font(.title3.bold()).frame(width: 48, height: 48) }
                        .accessibilityLabel("إغلاق")
                    Spacer()
                    if player.queue == nil { refresh }
                    HeartButton(size: 48, font: .title2)
                }
                .padding(.horizontal, -10)
            }
            ArchScene { w in
                ZStack { VStack(spacing: w * 0.03) {
                    Text(surah.cal + quran.icon).font(.surah(w * 0.25)).foregroundStyle(theme.gold)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityLabel("سورة " + surah.ar)
                    Text(opening).font(.hafs(w * (opening.count > 52 ? 0.084 : 0.1)))
                        .multilineTextAlignment(.center).minimumScaleFactor(0.5)
                }
                .id(surah.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
                }
                .animation(.smooth(duration: 0.42), value: surah.id)
                .frame(width: w * 0.76, height: w * 0.8)
                .modifier(Turn(place: player.track?.id ?? "\(n)", heading: still ? 0 : player.heading, width: w))
                .offset(x: pull, y: w * 0.07)
                .opacity(waiting ? 0.4 : 1 - min(0.6, abs(pull) / 260))
                .scaleEffect(waiting ? 0.96 : 1)
                .animation(.smooth(duration: 0.3), value: waiting)
            }
            .overlay { SidePan(moved: { pull = $0 * 0.55 }, ended: drop).accessibilityHidden(true) }
            Text(player.track?.title ?? "الحزب \(n)").font(.ruqaa(27)).lineLimit(1).minimumScaleFactor(0.6)
                .contentTransition(.numericText(value: Double(n))).animation(.smooth(duration: 0.4), value: n)
            Group {
                if let d = library.downloading, d != n {
                    Text("جارٍ تنزيل الحزب \(d): \(Int(library.progress * 100))%")
                } else if player.loadingKey != nil {
                    Text("جارٍ تحضير التلاوة…")
                } else if let t = player.track {
                    Text(t.detail).lineLimit(1)
                } else if let p = player.currentPassage {
                    Text(origin(p)).foregroundStyle(theme.red).lineLimit(1)
                } else {
                    Text(quran.range(n))
                }
            }
            .foregroundStyle(theme.mut)
            .contentTransition(.opacity).animation(.smooth(duration: 0.35), value: player.currentKey)
            transport.environment(\.layoutDirection, .leftToRight)
            if player.queue != nil {
                HStack(spacing: 10) {
                    pill("عشوائي", image: "shuffle", on: player.shuffles) { player.toggleShuffle() }
                    pill(player.loop == .one ? "تكرار واحد" : "تكرار", image: player.loop == .one ? "repeat.1" : "repeat", on: player.loop != .off) { player.nextLoop() }
                    pill("متابعة", image: "forward.end", on: player.continues) { player.continues.toggle() }
                }
            } else { HStack(spacing: 10) {
                pill("تكرار الحزب", image: "repeat", on: player.repeats) { player.repeats.toggle() }
                if !player.inTour { pill("الختمة من هنا", image: nil, on: false) { player.continueTourHere() } }
            } }
        }
        .buttonStyle(Press(scale: 0.97))
        .padding(.horizontal, 24).padding(.top, 10).padding(.bottom, 12)
        .background(LinearGradient(colors: [theme.hi, theme.bg], startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.62)).ignoresSafeArea())
        .alert("الحزب", isPresented: Binding(get: { library.message != nil },
                                            set: { if !$0 { library.message = nil } })) {
            Button("حسنًا") {}
        } message: { Text(library.message ?? "") }
    }

    /// Un autre hizb se prépare : le contenu s'efface à moitié en attendant.
    private var waiting: Bool { player.queue == nil && player.loadingKey.map { $0 != "hizb-\(player.hizb ?? 0)" } ?? false }

    /// Glisser l'arche : vers la gauche, le suivant ; vers la droite, le précédent. Du même côté que les flèches.
    private func drop(_ far: CGFloat) {
        withAnimation(.spring(duration: 0.4, bounce: 0.2)) { pull = 0 }
        if abs(far) > 120 { player.step(far < 0 ? 1 : -1) }
    }

    /// Nouveau tirage, au même verset.
    private var refresh: some View {
        Button {
            withAnimation(still ? nil : .spring(duration: 0.8, bounce: 0.25)) { spins += 1 }
            player.redraw()
        } label: {
            Image(systemName: "arrow.clockwise").font(.title2).foregroundStyle(theme.mut)
                .rotationEffect(.degrees(spins * 360))
                .frame(width: 48, height: 48).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.88)).disabled(player.hizb == nil || player.isLoading)
        .sensoryFeedback(.impact(weight: .light), trigger: spins)
        .accessibilityLabel("تلاوة أخرى")
    }

    private func origin(_ p: Passage) -> String {
        if p.id.hasPrefix(Qatami.prefix) { return "بصوت " + Qatami.name }
        if p.group == Pack.haram.name { return "من الحرم المكي: " + p.name }
        if p.id.hasPrefix(Library.remotePrefix) || p.group == Recordings.dakheel?.name { return "من جامع الدخيل: " + p.name.replacingOccurrences(of: " (الدخيل)", with: "") }
        return "مقطعك: " + p.name
    }

    private var transport: some View {
        VStack(spacing: 4) {
            // Repères des passages ajoutés, au-dessus de la barre.
            GeometryReader { geo in
                ForEach(player.spans.indices.filter { player.queue == nil && player.spans[$0].piece.passage != nil }, id: \.self) { i in
                    let span = player.spans[i], total = max(player.duration, 1)
                    Capsule().fill(theme.red)
                        .frame(width: max(5, geo.size.width * span.length / total), height: 5)
                        .offset(x: geo.size.width * span.start / total)
                }
            }
            .frame(height: 5)
            .accessibilityHidden(true)
            Slider(value: Binding(get: { dragging ?? player.time }, set: { dragging = $0 }),
                   in: 0...max(player.duration, 1)) { editing in
                if !editing, let t = dragging { player.seek(to: t); dragging = nil }
            }
            .accessibilityLabel("الموضع في الحزب")
            HStack {
                Text(clock(dragging ?? player.time))
                Spacer()
                Text(clock(player.duration))
            }
            .font(.ui(13)).foregroundStyle(theme.mut)
            HStack(spacing: 0) {
                icon("backward.end.fill", player.queue == nil ? "الحزب السابق" : "المقطع السابق") { player.step(-1) }
                Spacer(minLength: 0)
                icon("gobackward.15", "رجوع 15 ثانية") { player.skip(-15) }
                Spacer(minLength: 0)
                Medal(size: 136, icon: player.isPlaying ? "pause.fill" : "play.fill",
                      label: player.isPlaying ? "إيقاف مؤقت" : "تشغيل", active: player.isPlaying) { player.toggle() }
                Spacer(minLength: 0)
                icon("goforward.15", "تقديم 15 ثانية") { player.skip(15) }
                Spacer(minLength: 0)
                icon("forward.end.fill", player.queue == nil ? "الحزب التالي" : "المقطع التالي") { player.step(1) }
            }
        }
    }

    private func icon(_ name: String, _ label: String, action: @escaping () -> Void) -> some View {
        HopButton(icon: name, label: label, action: action)
    }

    private func pill(_ title: String, image: String?, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                if let image { Image(systemName: image) }
                Text(title)
            }
            .font(.ui(14.5, bold: on)).lineLimit(1).minimumScaleFactor(0.8)
            .foregroundStyle(on ? theme.bg : theme.ink)
            .padding(.horizontal, 16).frame(minHeight: 46)
            .background(on ? theme.gold : theme.surf, in: Capsule())
        }
        .buttonStyle(Press()).animation(.easeOut(duration: 0.2), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Glissement horizontal seulement : vers le bas, le geste reste à la feuille, qui se ferme.
private struct SidePan: UIViewRepresentable {
    let moved: (CGFloat) -> Void
    /// Déplacement prévu à la fin du geste, élan compris. Zéro s'il est annulé.
    let ended: (CGFloat) -> Void

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var view: SidePan
        init(_ v: SidePan) { view = v }
        @objc func pan(_ g: UIPanGestureRecognizer) {
            let x = g.translation(in: g.view).x
            switch g.state {
            case .changed: view.moved(x)
            case .ended: view.ended(x + g.velocity(in: g.view).x * 0.2)
            case .cancelled, .failed: view.ended(0)
            default: break
            }
        }
        func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
            guard let v = (g as? UIPanGestureRecognizer)?.velocity(in: g.view) else { return false }
            return abs(v.x) > abs(v.y) * 1.5
        }
    }
    func makeCoordinator() -> Coordinator { Coordinator(self) }
    func makeUIView(context: Context) -> UIView {
        let v = UIView(), g = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.pan))
        g.delegate = context.coordinator
        g.maximumNumberOfTouches = 1
        v.addGestureRecognizer(g)
        return v
    }
    func updateUIView(_ v: UIView, context: Context) { context.coordinator.view = self }
}

/// Passage d'un hizb à l'autre : l'ancien sort d'un côté pendant que le nouveau arrive de l'autre.
private struct Turn: ViewModifier {
    let place: String
    let heading: Int
    let width: CGFloat
    func body(content: Content) -> some View {
        ZStack { content.id(place).transition(turn) }
            .animation(.spring(duration: 0.55, bounce: 0.16), value: place)
    }
    private var turn: AnyTransition {
        guard heading != 0 else { return .opacity }
        let x = width * 0.62 * CGFloat(heading), small = AnyTransition.scale(scale: 0.8).combined(with: .opacity)
        return .asymmetric(insertion: small.combined(with: .offset(x: x)), removal: small.combined(with: .offset(x: -x)))
    }
}

/// Bouton de transport : l'icône rebondit à chaque appui.
struct HopButton: View {
    let icon: String
    let label: String
    var width: CGFloat = 46
    let action: () -> Void
    @State private var taps = 0
    var body: some View {
        Button { taps += 1; action() } label: {
            Image(systemName: icon).font(.title2).symbolEffect(.bounce, value: taps)
                .frame(width: width, height: 56).contentShape(Rectangle())
        }
        .buttonStyle(Press()).accessibilityLabel(label)
    }
}
