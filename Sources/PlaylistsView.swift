import SwiftUI

/// Cœur : ajoute le morceau entendu à المفضلة, ou l'en retire.
struct HeartButton: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    /// Sans clé : le morceau en cours de lecture.
    var key: String?
    let size: CGFloat
    let font: Font
    @State private var taps = 0

    var body: some View {
        let k = key ?? player.currentKey, on = k.map(library.isFavorite) ?? false
        Button {
            guard let k else { return }
            taps += 1
            withAnimation(.spring(duration: 0.35, bounce: 0.5)) { library.toggleFavorite(k) }
        } label: {
            Image(systemName: on ? "heart.fill" : "heart").font(font).foregroundStyle(on ? theme.red : theme.mut)
                .contentTransition(.symbolEffect(.replace)).symbolEffect(.bounce, value: on)
                .frame(width: size, height: size).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.88)).disabled(k == nil)
        .sensoryFeedback(.success, trigger: taps)
        .accessibilityLabel(on ? "إزالة من المفضلة" : "إضافة إلى المفضلة")
    }
}

/// القوائم : les playlists, puis la page de celle qu'on ouvre.
struct PlaylistsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var open: Playlist?

    var body: some View {
        ZStack {
            if let open {
                PlaylistPage(list: open) { withAnimation(.snappy(duration: 0.32)) { self.open = nil } }
                    .transition(.opacity.combined(with: .offset(x: -26)))
            } else {
                shelves.transition(.opacity.combined(with: .offset(x: 26)))
            }
        }
    }

    private var shelves: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("القوائم").font(.ruqaa(38))
                card(.favorites, wide: true).rise(1)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 14), GridItem(.flexible())], spacing: 14) {
                    ForEach([Playlist.base, .dakheel, .haram, .qatami]) { card($0, wide: false) }
                }
                .rise(2)
                card(.mine, wide: true).rise(3)
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
    }

    private func card(_ list: Playlist, wide: Bool) -> some View {
        let count = library.keys(in: list).count, playing = player.queue?.list == list
        return Button { withAnimation(.snappy(duration: 0.32)) { open = list } } label: {
            ZStack(alignment: .bottomLeading) {
                PlaylistCover(list: list, playing: playing, small: !wide)
                VStack(alignment: .leading, spacing: 2) {
                    Text(list.title).font(.ruqaa(wide ? 30 : 23)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(playing ? "تُقرأ الآن" : list.counted(count)).font(.ui(13)).foregroundStyle(playing ? theme.gold : theme.mut)
                }
                .padding(16)
            }
            .frame(height: wide ? 126 : 156)
            .clipShape(RoundedRectangle(cornerRadius: 22))
            .overlay(RoundedRectangle(cornerRadius: 22).stroke(playing ? theme.gold : theme.line, lineWidth: playing ? 1.6 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.97))
        .accessibilityElement(children: .ignore).accessibilityLabel(list.title).accessibilityValue(list.counted(count))
        .accessibilityAddTraits(.isButton)
    }
}

extension Playlist {
    func counted(_ n: Int) -> String {
        switch self {
        case .base, .qatami: return "\(n) حزبًا"
        case .haram: return "\(n) سورة"
        case .dakheel: return "\(n) تلاوة"
        case .favorites, .mine: return n == 0 ? "فارغة" : "\(n) مقطع"
        }
    }
}

/// Fond d'une playlist : une arche et une étoile en filigrane, aux couleurs du thème.
struct PlaylistCover: View {
    @Environment(\.theme) private var theme
    let list: Playlist
    var playing = false
    /// Carte étroite : le motif reste au-dessus du titre et s'efface vers le bas.
    var small = false
    var body: some View {
        let tint = list == .favorites ? theme.red : theme.gold
        ZStack {
            LinearGradient(colors: [theme.on, theme.surf], startPoint: .topTrailing, endPoint: .bottomLeading)
            GeometryReader { g in
                let s = g.size.height
                ZStack {
                    Arch(inset: 0, closed: false).stroke(tint.opacity(0.55), lineWidth: 1.5).frame(width: s * 0.86, height: s)
                    Arch(inset: 0, closed: false).stroke(tint.opacity(0.22), lineWidth: 1).frame(width: s * 1.02, height: s * 1.16)
                    Star().fill(tint.opacity(playing ? 0.3 : 0.14)).frame(width: s * 0.42, height: s * 0.42)
                    Star().stroke(tint.opacity(0.75), lineWidth: 1.4).frame(width: s * 0.42, height: s * 0.42)
                }
                .frame(width: s * 0.86, height: s)
                .scaleEffect(small ? 0.72 : 1)
                .position(x: s * (small ? 0.4 : 0.5), y: s * (small ? 0.4 : 0.62))
            }
            .mask(LinearGradient(stops: small ? [.init(color: .black, location: 0.5), .init(color: .clear, location: 0.66)] : [.init(color: .black, location: 0)], startPoint: .top, endPoint: .bottom))
            .environment(\.layoutDirection, .leftToRight)
        }
        .accessibilityHidden(true)
    }
}

/// Une playlist : lecture, ordre, et tous ses morceaux.
struct PlaylistPage: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    let list: Playlist
    let back: () -> Void
    @State private var tracks: [Track] = []
    @State private var search = ""

    private var shown: [Track] {
        let q = search.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? tracks : tracks.filter { ($0.title + " " + $0.detail).localizedStandardContains(q) }
    }
    private var mine: Bool { player.queue?.list == list }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                Button(action: back) {
                    HStack(spacing: 6) { Image(systemName: "chevron.backward").font(.system(size: 14, weight: .bold)); Text("القوائم").font(.ui(15, bold: true)) }
                        .foregroundStyle(theme.gold).frame(minHeight: 44).contentShape(Rectangle())
                }
                .buttonStyle(Press()).accessibilityLabel("رجوع إلى القوائم")
                header
                if tracks.isEmpty { empty } else {
                    if tracks.count > 20 {
                        TextField("بحث عن سورة أو سنة", text: $search).font(.ui(15)).autocorrectionDisabled()
                            .padding(.horizontal, 14).frame(minHeight: 46)
                            .background(theme.surf, in: RoundedRectangle(cornerRadius: 14)).padding(.bottom, 8)
                    }
                    ForEach(shown) { row($0) }
                    if shown.isEmpty { Text("لا توجد نتائج.").foregroundStyle(theme.mut).padding(.vertical, 24) }
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden).scrollDismissesKeyboard(.immediately)
        .onAppear(perform: refresh)
        .onChange(of: library.favorites) { _, _ in if list == .favorites { withAnimation(.snappy(duration: 0.3)) { refresh() } } }
        .onChange(of: library.passages) { _, _ in refresh() }
        .onChange(of: library.selectedID) { _, _ in refresh() }
    }

    private func refresh() { tracks = library.keys(in: list).compactMap(library.track) }

    private var header: some View {
        VStack(alignment: .leading, spacing: 14) {
            ZStack(alignment: .bottomLeading) {
                PlaylistCover(list: list, playing: mine)
                VStack(alignment: .leading, spacing: 2) {
                    Text(list.title).font(.ruqaa(36)).lineLimit(1).minimumScaleFactor(0.7)
                    Text(list.counted(tracks.count)).font(.ui(14)).foregroundStyle(theme.mut)
                }
                .padding(18)
            }
            .frame(height: 168).clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay(RoundedRectangle(cornerRadius: 24).stroke(theme.line, lineWidth: 1))
            HStack(spacing: 10) {
                option("shuffle", "عشوائي", on: player.shuffles) { player.toggleShuffle() }
                option(player.loop == .one ? "repeat.1" : "repeat", player.loop == .one ? "تكرار المقطع" : "تكرار القائمة", on: player.loop != .off) { player.nextLoop() }
                option("forward.end", "متابعة تلقائية", on: player.continues) { player.continues.toggle() }
                Spacer()
                Button {
                    if mine { player.toggle() } else { player.play(list, keys: tracks.map(\.id)) }
                } label: {
                    ZStack {
                        if mine && player.isLoading { ProgressView().tint(theme.onb) }
                        else { Image(systemName: mine && player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 24)).contentTransition(.symbolEffect(.replace)) }
                    }
                    .foregroundStyle(theme.onb).frame(width: 62, height: 62).background(theme.button, in: Circle())
                }
                .buttonStyle(Press()).disabled(tracks.isEmpty).opacity(tracks.isEmpty ? 0.4 : 1)
                .accessibilityLabel(mine && player.isPlaying ? "إيقاف مؤقت" : "تشغيل القائمة")
            }
            Text(player.continues ? "بعد كل مقطع يبدأ الذي يليه." : "تتوقف التلاوة عند نهاية المقطع.").font(.ui(13)).foregroundStyle(theme.mut)
                .contentTransition(.opacity).animation(.smooth, value: player.continues)
            if !library.online && list != .mine {
                Label("غير متصل: يعمل ما هو على الجهاز فقط.", systemImage: "wifi.slash").font(.ui(13)).foregroundStyle(theme.mut)
            }
        }
        .padding(.bottom, 16)
    }

    private func option(_ icon: String, _ label: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).contentTransition(.symbolEffect(.replace))
                .foregroundStyle(on ? theme.onb : theme.mut).frame(width: 48, height: 48).background(on ? theme.gold : theme.surf, in: Circle())
        }
        .buttonStyle(Press(scale: 0.9)).animation(.easeOut(duration: 0.2), value: on)
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }

    private var empty: some View {
        VStack(spacing: 8) {
            Text(list == .favorites ? "لا توجد مقاطع مفضلة بعد" : "لا توجد مقاطع بعد").font(.ui(17, bold: true))
            Text(list == .favorites ? "اضغط على القلب أثناء الاستماع ليُحفظ المقطع هنا." : "أضف ملفات MP3 من «تعديل».").foregroundStyle(theme.mut)
        }
        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 40)
    }

    private func row(_ t: Track) -> some View {
        let current = mine && player.track?.id == t.id, loading = player.loadingKey == t.id, ok = library.playable(t)
        return HStack(spacing: 12) {
            Button {
                if current { player.toggle() } else { player.play(list, keys: tracks.map(\.id), start: t.id) }
            } label: {
                HStack(spacing: 14) {
                    ZStack {
                        Star().fill(current ? theme.gold : theme.surf)
                        Star().stroke(current ? theme.gold : theme.off, lineWidth: 1.2)
                        if loading || (current && player.buffering) { ProgressView().tint(current ? theme.onb : theme.gold) }
                        else if current { Image(systemName: player.isPlaying ? "pause.fill" : "play.fill").font(.system(size: 17)).foregroundStyle(theme.onb).contentTransition(.symbolEffect(.replace)) }
                        else { Text("\(t.hizb)").font(.ui(17, bold: true)) }
                    }
                    .frame(width: 50, height: 50)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(t.title).font(.ui(15.5, bold: true)).foregroundStyle(current ? theme.gold : theme.ink).lineLimit(1)
                        Text(library.downloading == t.hizb && loading ? "جارٍ التنزيل \(Int(library.progress * 100))%" : t.detail).font(.ui(13)).foregroundStyle(theme.mut).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress()).disabled(!ok)
            .accessibilityElement(children: .combine).accessibilityIdentifier("track")
            HeartButton(key: t.id, size: 44, font: .system(size: 19))
        }
        .frame(minHeight: 70).opacity(ok ? 1 : 0.4)
        .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
    }
}

/// القطامي dans تعديل : écoute, et téléchargement par hizb ou en entier.
struct QatamiView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var erasing = false

    var body: some View {
        let mine = player.tour.scope.sorted(), left = mine.filter { !library.keptQatami($0) }, kept = (1...60).filter(library.keptQatami)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SheetTitle(text: Qatami.name)
                Text("المصحف المرتل، رواية حفص عن عاصم. يُسمع عبر الإنترنت، أو بعد تنزيله دون اتصال.").font(.ui(14)).foregroundStyle(theme.mut).padding(.bottom, 14)
                if let p = library.pack, library.packName == Qatami.name {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("الحزب \(min(p.done + 1, p.total)) من \(p.total)").font(.ui(15, bold: true)).contentTransition(.numericText()).animation(.smooth, value: p.done)
                        ProgressView(value: (Double(p.done) + p.current) / Double(max(p.total, 1))).tint(theme.gold)
                        Text("اترك التطبيق مفتوحًا حتى ينتهي التنزيل.").font(.ui(13)).foregroundStyle(theme.mut)
                        Button("إيقاف") { library.stopPack() }.font(.ui(15, bold: true)).foregroundStyle(theme.red).frame(minHeight: 44)
                    }
                    .padding(16).card(theme).padding(.bottom, 14)
                } else if !left.isEmpty {
                    WideButton(title: "تنزيل محفوظي (\(left.count)) · \(megas(left))", disabled: library.pack != nil) { library.downloadQatami(left) }.padding(.bottom, 14)
                } else {
                    Label("كل أحزاب محفوظي على الجهاز", systemImage: "checkmark.circle.fill").font(.ui(15, bold: true)).foregroundStyle(theme.gold).padding(.bottom, 14)
                }
                ForEach(1...60, id: \.self) { row($0) }
                if !kept.isEmpty {
                    Button("حذف التنزيلات (\(megas(kept)))") { erasing = true }.font(.ui(15, bold: true)).foregroundStyle(theme.red).frame(maxWidth: .infinity, minHeight: 54)
                }
            }
            .padding(20)
        }
        .scrollIndicators(.hidden).background(theme.bg.ignoresSafeArea())
        .alert("حذف الملفات المنزّلة؟", isPresented: $erasing) {
            Button("حذف", role: .destructive) { stopIfUsed(); library.deleteQatami(Array(1...60)) }
            Button("إلغاء", role: .cancel) {}
        } message: { Text("تبقى التلاوة متاحة عبر الإنترنت.") }
    }

    private func stopIfUsed() { if player.spans.contains(where: { $0.piece.passage?.hasPrefix(Qatami.prefix) == true }) { player.stop() } }
    private func megas(_ h: [Int]) -> String {
        let mb = Double(h.reduce(Int64(0)) { $0 + Qatami.shared.size($1) }) / 1_000_000
        return mb >= 1000 ? String(format: "%.1f غ.ب", locale: Locale(identifier: "en_US"), mb / 1000) : "\(Int(mb.rounded())) م.ب"
    }

    private func row(_ h: Int) -> some View {
        let kept = library.keptQatami(h)
        return HStack(spacing: 12) {
            Button {
                let keys = library.keys(in: .qatami)
                dismiss()
                player.play(.qatami, keys: keys, start: keys[h - 1])
            } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.gold).frame(width: 42, height: 42).background(theme.on, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text("الحزب \(h)").font(.ui(16, bold: true))
                        Text(Quran.shared.range(h)).font(.ui(13)).foregroundStyle(theme.mut).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(RowPress()).disabled(!library.online && !kept)
            .accessibilityLabel("استماع الحزب \(h)")
            if kept {
                Menu {
                    Button(role: .destructive) { stopIfUsed(); library.deleteQatami([h]) } label: { Label("حذف التنزيل", systemImage: "trash") }
                } label: { Image(systemName: "checkmark.circle.fill").foregroundStyle(theme.gold).frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("الحزب \(h) منزّل")
            } else {
                Button { library.downloadQatami([h]) } label: {
                    Text(megas([h])).font(.ui(13, bold: true)).padding(.horizontal, 12).frame(minHeight: 40).background(theme.surf, in: Capsule())
                }
                .buttonStyle(Press()).disabled(library.pack != nil).opacity(library.pack != nil ? 0.4 : 1)
                .accessibilityLabel("تنزيل الحزب \(h)")
            }
        }
        .frame(minHeight: 66).overlay(alignment: .bottom) { theme.line.frame(height: 1) }
    }
}
