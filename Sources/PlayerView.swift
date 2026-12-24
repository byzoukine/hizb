import SwiftUI

struct PlayerView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var dragging: Double?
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
                    HeartButton(size: 48, font: .title2)
                }
                .padding(.horizontal, -10)
            }
            ArchScene { w in
                VStack(spacing: w * 0.03) {
                    Text(surah.cal + quran.icon).font(.surah(w * 0.25)).foregroundStyle(theme.gold)
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .accessibilityLabel("سورة " + surah.ar)
                    Text(opening).font(.hafs(w * (opening.count > 52 ? 0.084 : 0.1)))
                        .multilineTextAlignment(.center).minimumScaleFactor(0.5)
                }
                .id(n * 1000 + surah.id)
                .transition(.asymmetric(insertion: .opacity.combined(with: .offset(y: 12)), removal: .opacity))
                .animation(.smooth(duration: 0.42), value: n * 1000 + surah.id)
                .frame(width: w * 0.76, height: w * 0.8)
                .offset(y: w * 0.07)
            }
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
        Button(action: action) { Image(systemName: name).font(.title2).frame(width: 46, height: 56).contentShape(Rectangle()) }
            .buttonStyle(Press()).accessibilityLabel(label)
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
