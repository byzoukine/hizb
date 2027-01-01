import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Ce qui entre dans le tirage, et les trois collections de tilawat.
struct PassagesView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var adding = false
    @State private var showing: Shelf?
    @AppStorage("dakheelDraw") private var dakheelDraw = true
    @AppStorage("haramDraw") private var haramDraw = true
    @AppStorage("mineDraw") private var mineDraw = true
    @AppStorage("baseDraw") private var baseDraw = true
    @AppStorage("qatamiDraw") private var qatamiDraw = false

    enum Shelf: String, Identifiable { case haram, dakheel, qatami, mine; var id: String { rawValue } }

    var body: some View {
        let haveHaram = library.surahs(in: Pack.haram.name).count, totalHaram = Pack.haram.surahs.count
        let mine = library.passages.filter { Mine.contains($0) }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("التلاوات").font(.ruqaa(38))
                    Spacer()
                    Button { adding = true } label: {
                        Image(systemName: "plus").font(.system(size: 20, weight: .bold)).foregroundStyle(theme.onb)
                            .frame(width: 46, height: 46).background(theme.gold, in: Circle())
                    }
                    .buttonStyle(Press())
                    .accessibilityLabel("إضافة مقطع")
                }
                Text("عندما تجد للآيات نفسها أكثر من تلاوة، يختار التطبيق واحدة منها عشوائيًا.")
                    .font(.ui(14)).foregroundStyle(theme.mut).padding(.bottom, 22)

                header("تدخل في القرعة").rise(1)
                VStack(spacing: 0) {
                    toggle("الترتيل الأساسي", library.selected.name, $baseDraw)
                    if let set = Recordings.dakheel {
                        divider
                        toggle("جامع الدخيل", "\(set.items.count - set.unsorted.count) تلاوة في الصلاة", $dakheelDraw)
                    }
                    divider
                    toggle("مقاطعي", "\(mine.count) مقطع", $mineDraw)
                    divider
                    toggle(Pack.haram.name, "\(haveHaram) من \(totalHaram) سورة على الجهاز", $haramDraw)
                    divider
                    toggle(Qatami.name, "المصحف كاملًا، \(keptQatami) من 60 حزبًا على الجهاز", $qatamiDraw)
                }
                .card(theme).rise(2)
                if !baseDraw {
                    Label("الآيات التي لا توجد لها تلاوة أخرى مفعّلة تُقرأ بالترتيل الأساسي، حتى لا ينقص الحزب.", systemImage: "info.circle")
                        .font(.ui(13)).foregroundStyle(theme.mut).padding(.horizontal, 8).padding(.top, 10).transition(.opacity)
                }
                if dakheelDraw || qatamiDraw {
                    Label(library.online ? "متصل: ما لم يُنزّل من الدخيل والقطامي يُجلب قبل تشغيله ببضع ثوانٍ." : "غير متصل: يدخل القرعة ما هو موجود على الجهاز فقط.",
                          systemImage: library.online ? "wifi" : "wifi.slash")
                        .font(.ui(13)).foregroundStyle(theme.mut)
                        .padding(.horizontal, 8).padding(.top, 10)
                        .animation(.smooth, value: library.online)
                        .transition(.opacity)
                }

                header("المجموعات").padding(.top, 28).rise(3)
                VStack(spacing: 0) {
                    link(.haram, title: Pack.haram.name,
                         sub: library.packName == Pack.haram.name ? "جارٍ التنزيل" : "\(haveHaram) من \(totalHaram) سورة على الجهاز",
                         progress: library.packName == Pack.haram.name ? library.pack.map { (Double($0.done) + $0.current) / Double(max($0.total, 1)) } : nil)
                    if let set = Recordings.dakheel {
                        divider
                        link(.dakheel, title: set.name,
                             sub: "\(set.items.count - set.unsorted.count) مصنفة · \(set.unsorted.count) للتصنيف · \(library.recordings(in: set.name).count) منزّلة",
                             progress: library.packName == set.name ? library.pack.map { (Double($0.done) + $0.current) / Double(max($0.total, 1)) } : nil)
                    }
                    divider
                    link(.qatami, title: Qatami.name,
                         sub: library.packName == Qatami.name ? "جارٍ التنزيل" : "\(keptQatami) من 60 حزبًا على الجهاز",
                         progress: library.packName == Qatami.name ? library.pack.map { (Double($0.done) + $0.current) / Double(max($0.total, 1)) } : nil)
                    divider
                    let open = mine.filter { !$0.crossed.isEmpty && ($0.cuts?.count ?? 0) < $0.crossed.count }.count
                    link(.mine, title: "مقاطعي",
                         sub: "\(mine.count) مقطع" + (open > 0 ? " · \(open) يحتاج بدايات الأحزاب" : ""), progress: nil)
                }
                .card(theme).rise(4)
            }
            .padding(20)
            .animation(.snappy(duration: 0.35), value: [dakheelDraw, baseDraw, qatamiDraw])
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $adding) { AddPassageView().arabic(theme) }
        .sheet(item: $showing) { c in
            Group {
                switch c {
                case .haram: HaramView()
                case .dakheel: if let set = Recordings.dakheel { RecordingsView(set: set) }
                case .qatami: QatamiView()
                case .mine: MineView()
                }
            }
            .arabic(theme).presentationCornerRadius(28).presentationDragIndicator(.visible).presentationBackground(theme.bg)
        }
        .onChange(of: library.pack == nil) { _, idle in UIApplication.shared.isIdleTimerDisabled = !idle }
    }

    private var keptQatami: Int { (1...60).filter(library.keptQatami).count }
    private var divider: some View { theme.line.frame(height: 1).padding(.leading, 16) }

    private func header(_ t: String) -> some View {
        Text(t).font(.ruqaa(24)).padding(.bottom, 10).padding(.horizontal, 4)
    }

    private func texts(_ title: String, _ sub: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.ui(16, bold: true))
            Text(sub).font(.ui(13)).foregroundStyle(theme.mut).contentTransition(.numericText())
        }
    }

    private func toggle(_ title: String, _ sub: String, _ on: Binding<Bool>) -> some View {
        Toggle(isOn: on.animation(.snappy(duration: 0.3))) { texts(title, sub) }
            .tint(theme.gold)
            .padding(.horizontal, 16).frame(minHeight: 62)
            .sensoryFeedback(.selection, trigger: on.wrappedValue)
    }

    private func link(_ c: Shelf, title: String, sub: String, progress: Double?) -> some View {
        Button { showing = c } label: {
            HStack(spacing: 14) {
                VStack(alignment: .leading, spacing: 4) {
                    texts(title, sub)
                    if let progress {
                        ProgressView(value: progress).tint(theme.gold).animation(.smooth, value: progress)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.mut)
            }
            .padding(.horizontal, 16).frame(minHeight: 70).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.98))
    }
}

/// Morceaux de l'utilisateur : ni le Haram, ni le Dakheel.
enum Mine {
    static func contains(_ p: Passage) -> Bool {
        p.group != Pack.haram.name && (Recordings.dakheel.map { p.group != $0.name } ?? true)
    }
}

extension View {
    /// Carte des listes : fond de surface, bord fin.
    func card(_ theme: Theme) -> some View {
        background(theme.surf, in: RoundedRectangle(cornerRadius: 18))
            .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.line, lineWidth: 1))
            .clipShape(RoundedRectangle(cornerRadius: 18))
    }
}

/// Le mushaf du Haram : téléchargement, puis ses sourates.
struct HaramView: View {
    @EnvironmentObject var library: Library
    @Environment(\.theme) private var theme

    var body: some View {
        let pack = Pack.haram
        let have = library.surahs(in: pack.name).count, total = pack.surahs.count
        let items = library.passages.filter { $0.group == pack.name }.sorted { $0.from < $1.from }
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                SheetTitle(text: pack.name)
                Text(pack.detail + "، \(total) سورة، نحو 1.5 غيغابايت.").font(.ui(14)).foregroundStyle(theme.mut)
                if let p = library.pack, library.packName == pack.name {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("السورة \(min(p.done + 1, p.total)) من \(p.total)").font(.ui(15, bold: true))
                            .contentTransition(.numericText()).animation(.smooth, value: p.done)
                        ProgressView(value: (Double(p.done) + p.current) / Double(max(p.total, 1))).tint(theme.gold)
                        Text("اترك التطبيق مفتوحًا حتى ينتهي التنزيل.").font(.ui(13)).foregroundStyle(theme.mut)
                        Button("إيقاف") { library.stopPack() }.font(.ui(15, bold: true)).foregroundStyle(theme.red).frame(minHeight: 44)
                    }
                    .padding(16).card(theme)
                } else if have < total {
                    WideButton(title: have == 0 ? "تنزيل السور كلها" : "متابعة التنزيل (\(have) من \(total))") { library.downloadPack(pack) }
                        .disabled(library.pack != nil).opacity(library.pack != nil ? 0.5 : 1)
                    Text("يُفضّل اتصال Wi-Fi.").font(.ui(13)).foregroundStyle(theme.mut)
                } else {
                    Label("كل السور على الجهاز", systemImage: "checkmark.circle.fill").font(.ui(15, bold: true)).foregroundStyle(theme.gold)
                }
                if !items.isEmpty {
                    let marked = items.filter { !$0.crossed.isEmpty }
                    let done = marked.filter { ($0.cuts?.count ?? 0) == $0.crossed.count }.count
                    if !marked.isEmpty {
                        Text("بدايات الأحزاب مكتملة في \(done) من \(marked.count)").font(.ui(13)).foregroundStyle(theme.mut).padding(.top, 6)
                    }
                    PassageList(items: items)
                }
            }
            .padding(20)
            .animation(.smooth(duration: 0.3), value: library.pack == nil)
        }
        .scrollIndicators(.hidden)
        .background(theme.bg.ignoresSafeArea())
    }
}

/// Les morceaux ajoutés par l'utilisateur, seuls ou en dossiers.
struct MineView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var adding = false
    @EnvironmentObject var studio: StudioStore
    @State private var groupToDelete: String?
    @State private var take: Take?

    var body: some View {
        let mine = library.passages.filter { Mine.contains($0) }
        let loose = mine.filter { $0.group == nil }
        var groups: [String] = []
        for p in mine { if let g = p.group, !groups.contains(g) { groups.append(g) } }
        return ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("مقاطعي").font(.ruqaa(30))
                    Spacer()
                    Button { adding = true } label: {
                        Image(systemName: "plus").font(.system(size: 18, weight: .bold)).foregroundStyle(theme.onb)
                            .frame(width: 44, height: 44).background(theme.gold, in: Circle())
                    }
                    .buttonStyle(Press()).accessibilityLabel("إضافة مقطع")
                }
                Text("ملفات MP3 أضفتها بنفسك. اضغط زر التشغيل للاستماع.").font(.ui(14)).foregroundStyle(theme.mut)
                if mine.isEmpty {
                    WideButton(title: "إضافة مقطع") { adding = true }.padding(.top, 8)
                }
                let waiting = studio.takes.filter { studio.passage(of: $0, in: library) == nil }
                if !waiting.isEmpty { fromStudio(waiting) }
                if !loose.isEmpty { PassageList(items: loose) }
                ForEach(groups, id: \.self) { g in
                    HStack {
                        Label(g, systemImage: "folder.fill").font(.ui(16, bold: true)).foregroundStyle(theme.ink)
                        Spacer()
                        Menu {
                            Button(role: .destructive) { groupToDelete = g } label: { Label("حذف المجلد", systemImage: "trash") }
                        } label: { Image(systemName: "ellipsis").foregroundStyle(theme.mut).frame(width: 44, height: 44).contentShape(Rectangle()) }
                        .accessibilityLabel("خيارات المجلد")
                    }
                    .padding(.top, 8)
                    PassageList(items: mine.filter { $0.group == g }.sorted { $0.from < $1.from })
                }
                if mine.contains(where: { !$0.crossed.isEmpty }) {
                    Text("المقطع الذي يمر من حزب إلى آخر يحتاج بداية كل حزب، ليُقطع في المكان الصحيح.")
                        .font(.ui(13)).foregroundStyle(theme.mut)
                }
            }
            .padding(20)
            .animation(.snappy(duration: 0.35), value: library.passages)
        }
        .scrollIndicators(.hidden)
        .background(theme.bg.ignoresSafeArea())
        .sheet(isPresented: $adding) { AddPassageView().arabic(theme) }
        .sheet(item: $take) { TakeView(id: $0.id).arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(28) }
        .alert("حذف المجلد كله؟", isPresented: Binding(get: { groupToDelete != nil }, set: { if !$0 { groupToDelete = nil } }), presenting: groupToDelete) { g in
            Button("حذف", role: .destructive) {
                let ids = Set(library.passages.filter { $0.group == g }.map(\.id))
                if player.spans.contains(where: { $0.piece.passage.map(ids.contains) == true }) { player.stop() }
                library.deleteGroup(g)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { g in Text("ستُحذف كل مقاطع «\(g)» وبدايات الأحزاب التي حددتها فيها.") }
    }

    /// Prises du studio dont les versets restent à choisir : gardées, mais hors tirage.
    private func fromStudio(_ takes: [Take]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("من الاستوديو، بلا آيات بعد", systemImage: "mic.fill").font(.ui(16, bold: true)).padding(.top, 8)
            VStack(spacing: 0) {
                ForEach(takes) { t in
                    Button { take = t } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(t.name).font(.ui(15, bold: true)).lineLimit(2).multilineTextAlignment(.leading)
                                Text("\(clock(t.duration)) · اختر آياتها لتدخل القرعة").font(.ui(13)).foregroundStyle(theme.gold)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.mut)
                        }
                        .padding(.horizontal, 16).frame(minHeight: 66).contentShape(Rectangle())
                    }
                    .buttonStyle(Press(scale: 0.98))
                    if t.id != takes.last?.id { theme.line.frame(height: 1).padding(.leading, 16) }
                }
            }
            .card(theme)
        }
    }
}

/// Liste de morceaux dans une carte : écoute, bornes des hizbs, suppression.
struct PassageList: View {
    let items: [Passage]
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var toDelete: Passage?
    @State private var cutting: Passage?
    @State private var preview: AVAudioPlayer?
    @State private var previewID: String?

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(items) { p in
                row(p)
                if p.id != items.last?.id { theme.line.frame(height: 1).padding(.leading, 16) }
            }
        }
        .card(theme)
        .sheet(item: $cutting) { CutsView(id: $0.id).arabic(theme) }
        .onDisappear { stopPreview() }
        .alert("حذف المقطع؟", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { p in
            Button("حذف", role: .destructive) {
                stopPreview()
                if player.spans.contains(where: { $0.piece.passage == p.id }) { player.stop() }
                library.deletePassage(p)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text($0.name) }
    }

    private func row(_ p: Passage) -> some View {
        let first = Quran.hizb(of: p.from), last = Quran.hizb(of: p.to)
        let playing = previewID == p.id
        return HStack(spacing: 12) {
            Button { listen(p) } label: {
                Image(systemName: playing ? "stop.fill" : "play.fill").font(.system(size: 14, weight: .bold))
                    .foregroundStyle(playing ? theme.onb : theme.gold)
                    .contentTransition(.symbolEffect(.replace))
                    .frame(width: 40, height: 40).background(playing ? theme.gold : theme.on, in: Circle())
                    .frame(width: 46, height: 46)
            }
            .buttonStyle(Press())
            .accessibilityLabel(playing ? "إيقاف" : "استماع")
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.ui(15, bold: true)).lineLimit(2)
                Text("\(Quran.text(p.from, p.to)) · الحزب \(first)" + (last > first ? "–\(last)" : "")).font(.ui(13)).foregroundStyle(theme.mut)
                if !p.crossed.isEmpty {
                    let n = p.cuts?.count ?? 0
                    Button { stopPreview(); cutting = p } label: {
                        Text(n == p.crossed.count ? "بدايات الأحزاب محددة" : "حدّد بدايات الأحزاب (\(n) من \(p.crossed.count))")
                            .font(.ui(13, bold: true)).foregroundStyle(n == p.crossed.count ? theme.gold : theme.red)
                            .frame(minHeight: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(Press(scale: 0.97))
                    .accessibilityIdentifier("bidayat")
                }
            }
            Spacer(minLength: 4)
            Menu {
                if !p.crossed.isEmpty {
                    Button { stopPreview(); cutting = p } label: { Label("بدايات الأحزاب", systemImage: "scissors") }
                }
                Button(role: .destructive) { toDelete = p } label: { Label("حذف", systemImage: "trash") }
            } label: {
                Image(systemName: "ellipsis").foregroundStyle(theme.mut).frame(width: 40, height: 46).contentShape(Rectangle())
            }
            .accessibilityLabel("خيارات المقطع")
        }
        .padding(.leading, 10).padding(.trailing, 6).padding(.vertical, 8)
        .frame(minHeight: 66)
        .edgeFade()
    }

    private func listen(_ p: Passage) {
        let same = previewID == p.id
        stopPreview()
        guard !same else { return }
        if player.isPlaying { player.pause() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        preview = try? AVAudioPlayer(contentsOf: library.url(of: p))
        preview?.currentTime = p.start
        if preview?.play() == true { withAnimation(.snappy(duration: 0.25)) { previewID = p.id } }
    }

    private func stopPreview() {
        preview?.stop()
        preview = nil
        withAnimation(.snappy(duration: 0.25)) { previewID = nil }
    }
}

/// Fichier déjà téléchargé d'une collection, dont l'utilisateur donne les versets.
struct Preset: Identifiable {
    let file: URL
    let name: String
    let surah: Int?
    let group: String
    let source: String
    var id: String { source }
}

struct AddPassageView: View {
    var preset: Preset?
    @State private var listening: AVAudioPlayer?
    @State private var listenTime = 0.0
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var file: URL?
    @State private var name = ""
    @State private var surahs = [1, 1]
    @State private var ayahs = [1, 7]
    @State private var saving = false
    @State private var failure: String?
    /// Enregistré, mais il traverse des hizbs : on demande leurs débuts.
    @State private var added: Passage?

    private var from: Int { Quran.verse(surahs[0], ayahs[0]) }
    private var to: Int { Quran.verse(surahs[1], ayahs[1]) }

    var body: some View {
        if let added { CutsView(id: added.id) } else { form }
    }

    private var form: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                SheetTitle(text: preset == nil ? "إضافة مقطع" : "تحديد الآيات")
                if let preset { presetHeader(preset) } else {
                Button { picking = true } label: {
                    Text(file?.lastPathComponent ?? "اختر ملف MP3").multilineTextAlignment(.center)
                        .padding(12).frame(maxWidth: .infinity, minHeight: 84)
                        .overlay(RoundedRectangle(cornerRadius: 18)
                            .stroke(file == nil ? theme.off : theme.gold, style: StrokeStyle(lineWidth: 2, dash: file == nil ? [7] : [])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(Press(scale: 0.97))
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("اسم المقطع").foregroundStyle(theme.mut)
                    TextField("مثال: تراويح 1445", text: $name)
                        .padding(.horizontal, 14).frame(minHeight: 50)
                        .background(theme.surf, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.off, lineWidth: 1))
                }
                VersePicker(surahs: $surahs, ayahs: $ayahs)
                Text(failure ?? summary).foregroundStyle(failure != nil || to < from ? theme.red : theme.mut)
                WideButton(title: saving ? "جارٍ الحفظ" : "حفظ المقطع", disabled: file == nil || to < from || saving, action: save)
            }
            .padding(20)
        }
        .background(theme.bg.ignoresSafeArea())
        .onAppear(perform: prefill)
        .onDisappear { listening?.stop() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio]) { result in
            switch result {
            case .success(let url):
                file = url
                if name.isEmpty { name = url.deletingPathExtension().lastPathComponent }
            case .failure(let error): failure = error.localizedDescription
            }
        }
    }

    private var summary: String {
        guard to >= from else { return "نهاية المقطع قبل بدايته." }
        let crossed = Quran.hizb(of: to) - Quran.hizb(of: from)
        return "\(Quran.text(from, to)). عدد الآيات: \(to - from + 1)."
            + (crossed > 0 ? " يمر هذا المقطع بأكثر من حزب، وسنسألك بعد الحفظ متى يبدأ كل حزب." : "")
    }

    /// Écoute du fichier, pour reconnaître les versets récités.
    private func presetHeader(_ p: Preset) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(p.name).font(.ui(15, bold: true))
            Text("استمع إلى التلاوة ثم اختر أول آية وآخر آية، دون الفاتحة.").font(.ui(13)).foregroundStyle(theme.mut)
            HStack(spacing: 12) {
                Button {
                    if let l = listening, l.isPlaying { l.pause() } else {
                        if listening == nil {
                            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                            listening = try? AVAudioPlayer(contentsOf: p.file)
                        }
                        if player.isPlaying { player.pause() }
                        listening?.play()
                    }
                    listenTime = listening?.currentTime ?? 0
                } label: {
                    Image(systemName: listening?.isPlaying == true ? "pause.fill" : "play.fill")
                        .contentTransition(.symbolEffect(.replace))
                        .frame(width: 50, height: 50).background(theme.surf, in: Circle())
                }
                .buttonStyle(Press())
                .accessibilityLabel(listening?.isPlaying == true ? "إيقاف مؤقت" : "استماع")
                Slider(value: Binding(get: { listenTime }, set: { listenTime = $0; listening?.currentTime = $0 }),
                       in: 0...max(listening?.duration ?? 1, 1))
                    .tint(theme.gold)
                Text(clock(listenTime)).font(.ui(13)).foregroundStyle(theme.mut).monospacedDigit()
            }
            .environment(\.layoutDirection, .leftToRight)
        }
        .padding(14)
        .background(theme.surf.opacity(0.6), in: RoundedRectangle(cornerRadius: 18))
        .onReceive(Timer.publish(every: 0.5, on: .main, in: .common).autoconnect()) { _ in
            if let l = listening, l.isPlaying { listenTime = l.currentTime }
        }
    }

    private func prefill() {
        if let preset {
            file = preset.file
            if name.isEmpty { name = preset.name }
            if let s = preset.surah {
                surahs = [s, s]
                ayahs = [1, Quran.ayahCounts[s - 1]]
                return
            }
        }
        let start = Quran.place(Quran.bounds(player.tour.hizb).lowerBound)
        surahs = [start.surah, start.surah]
        ayahs = [start.ayah, min(start.ayah + 9, Quran.ayahCounts[start.surah - 1])]
    }

    private func save() {
        guard let file else { return }
        saving = true
        failure = nil
        let title = name.trimmingCharacters(in: .whitespaces)
        Task {
            do {
                listening?.stop()
                let p = try await library.addPassage(file, name: title.isEmpty ? "مقطع" : title, from: from, to: to,
                                                     group: preset?.group, move: preset != nil, origin: preset?.source)
                if p.crossed.isEmpty { dismiss() } else { withAnimation(.snappy(duration: 0.3)) { added = p } }
            } catch { failure = error.localizedDescription }
            saving = false
        }
    }
}

/// Premier et dernier verset : sourate et aya de chaque côté.
struct VersePicker: View {
    @Environment(\.theme) private var theme
    @Binding var surahs: [Int]
    @Binding var ayahs: [Int]
    @State private var choosing: Choice?

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            end("من", 0)
            end("إلى", 1)
        }
        .sheet(item: $choosing) { c in
            ChoiceView(choice: c, surah: surahs[c.end], ayah: ayahs[c.end]) { value in
                if c.ayah { ayahs[c.end] = value } else { choose(value, c.end) }
            }
            .arabic(theme)
        }
    }

    private func end(_ title: String, _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(theme.mut)
            HStack(spacing: 8) {
                field("\(surahs[i])  \(Quran.shared.surahs[surahs[i] - 1].ar)", "السورة", Choice(end: i, ayah: false))
                field("\(ayahs[i])", "الآية", Choice(end: i, ayah: true)).frame(width: 110)
            }
        }
    }

    private func field(_ text: String, _ label: String, _ choice: Choice) -> some View {
        Button { choosing = choice } label: {
            HStack(spacing: 6) {
                Text(text).lineLimit(1).minimumScaleFactor(0.7)
                Spacer(minLength: 0)
                Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(theme.mut)
            }
            .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 50)
            .background(theme.surf, in: RoundedRectangle(cornerRadius: 14))
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.off, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.97))
        .accessibilityLabel(Text(verbatim: label + (choice.end == 0 ? " من" : " إلى")))
        .accessibilityIdentifier("choix-\(choice.id)")
        .accessibilityValue(Text(verbatim: text))
    }

    /// Choisir la première sourate propose d'abord la sourate entière.
    private func choose(_ surah: Int, _ i: Int) {
        surahs[i] = surah
        ayahs[i] = i == 0 ? 1 : Quran.ayahCounts[surah - 1]
        if i == 0 { surahs[1] = surah; ayahs[1] = Quran.ayahCounts[surah - 1] }
    }
}

/// Ce qu'on est en train de choisir : le début ou la fin, la sourate ou l'aya.
private struct Choice: Identifiable {
    let end: Int
    let ayah: Bool
    var id: Int { end * 2 + (ayah ? 1 : 0) }
}

/// Liste des sourates, ou grille des ayas : une page qui défile normalement, ouverte sur le choix actuel.
private struct ChoiceView: View {
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let choice: Choice
    let surah: Int
    let ayah: Int
    let pick: (Int) -> Void

    private var current: Int { choice.ayah ? ayah : surah }

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(text: choice.ayah ? "آية \(Quran.shared.surahs[surah - 1].ar)" : "السورة")
                .padding(.horizontal, 20).padding(.vertical, 12)
            ScrollViewReader { reader in
                ScrollView {
                    if choice.ayah { grid } else { list }
                }
                .onAppear { reader.scrollTo(current, anchor: .center) }
            }
        }
        .background(theme.bg.ignoresSafeArea())
    }

    private var list: some View {
        LazyVStack(spacing: 0) {
            ForEach(Quran.shared.surahs) { s in
                Button { choose(s.id) } label: {
                    HStack(spacing: 14) {
                        Text("\(s.id)").font(.ui(15)).foregroundStyle(theme.mut).frame(width: 36)
                        Text(s.ar).font(.ui(18, bold: s.id == current))
                        Spacer()
                        if s.id == current { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(theme.gold) }
                    }
                    .frame(minHeight: 54).contentShape(Rectangle())
                    .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
                }
                .buttonStyle(Press(scale: 0.97))
                .id(s.id)
                .accessibilityIdentifier("surah-\(s.id)")
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 30)
    }

    private var grid: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5), spacing: 8) {
            ForEach(1...Quran.ayahCounts[surah - 1], id: \.self) { n in
                Button { choose(n) } label: {
                    Text("\(n)").font(.ui(17, bold: n == current))
                        .foregroundStyle(n == current ? theme.onb : theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(n == current ? AnyShapeStyle(theme.button) : AnyShapeStyle(theme.surf), in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(Press(scale: 0.97))
                .id(n)
                .accessibilityIdentifier("ayah-\(n)")
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 30)
    }

    private func choose(_ n: Int) { pick(n); dismiss() }
}

/// Les tilawat en prière : par hizb pour celles dont les versets sont connus, et celles à classer soi-même.
struct RecordingsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    let set: Recordings
    @State private var mode = 0
    @State private var surahOpen: Set<Int> = []
    @State private var fetching: String?
    @State private var preset: Preset?

    var body: some View {
        let have = library.recordings(in: set.name)
        let sorted = set.items.filter { !$0.runs.isEmpty }
        let mine = set.touching(player.tour.scope), missing = mine.filter { !have.contains($0.u) }
        let local = library.passages.filter { $0.group == set.name }.sorted { $0.from < $1.from }
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SheetTitle(text: set.name)
                Text(set.detail).font(.ui(13)).foregroundStyle(theme.mut).padding(.bottom, 14)
                HStack(spacing: 10) {
                    tile("\(sorted.count)", "مصنفة", theme.ink)
                    tile("\(have.count)", "على الجهاز", theme.gold)
                    tile(megas(sorted.reduce(0) { $0 + $1.sz }), "الحجم كله", theme.ink)
                }
                .padding(.bottom, 14)
                if let p = library.pack, library.packName == set.name {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("التلاوة \(min(p.done + 1, p.total)) من \(p.total)").font(.ui(15, bold: true))
                            .contentTransition(.numericText()).animation(.smooth, value: p.done)
                        ProgressView(value: (Double(p.done) + p.current) / Double(max(p.total, 1))).tint(theme.gold)
                        Button("إيقاف") { library.stopPack() }.font(.ui(15, bold: true)).foregroundStyle(theme.red).frame(minHeight: 44)
                    }
                    .padding(.bottom, 12)
                    .transition(.opacity)
                } else if !missing.isEmpty {
                    WideButton(title: "تنزيل تلاوات محفوظي (\(missing.count)) · \(megas(missing.reduce(0) { $0 + $1.sz }))") {
                        library.downloadRecordings(missing, of: set)
                    }
                    .disabled(library.pack != nil).opacity(library.pack != nil ? 0.5 : 1)
                    .padding(.bottom, 14)
                } else if !mine.isEmpty {
                    Label("كل تلاوات أحزاب محفوظي منزّلة", systemImage: "checkmark.circle.fill")
                        .font(.ui(14, bold: true)).foregroundStyle(theme.gold).padding(.bottom, 14)
                }
                Picker("", selection: $mode.animation(.smooth(duration: 0.3))) {
                    Text("حسب الحزب").tag(0)
                    Text("المنزّلة (\(local.count))").tag(2)
                    Text("للتصنيف (\(set.unsorted.count))").tag(1)
                }
                .pickerStyle(.segmented).padding(.bottom, 12)
                switch mode {
                case 0: byHizb(have)
                case 2:
                    if local.isEmpty {
                        Text("لم تنزّل أي تلاوة بعد.").font(.ui(14)).foregroundStyle(theme.mut).padding(.vertical, 20)
                    } else { PassageList(items: local) }
                default: unsorted(have)
                }
            }
            .padding(20)
            .animation(.smooth(duration: 0.3), value: library.pack == nil)
        }
        .scrollIndicators(.hidden)
        .background(theme.bg.ignoresSafeArea())
        .sheet(item: $preset) { AddPassageView(preset: $0).arabic(theme) }
    }

    private func tile(_ value: String, _ label: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(value).font(.ui(20, bold: true)).foregroundStyle(color).contentTransition(.numericText())
            Text(label).font(.ui(12)).foregroundStyle(theme.mut)
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .card(theme)
    }

    @ViewBuilder private func byHizb(_ have: Set<String>) -> some View {
        ForEach(1...60, id: \.self) { h in
            let all = set.touching([h]), missing = all.filter { !have.contains($0.u) }
            HStack(spacing: 14) {
                ZStack {
                    Star().fill(player.tour.scope.contains(h) ? theme.surf : .clear)
                    Star().stroke(theme.gold.opacity(player.tour.scope.contains(h) ? 1 : 0.4), lineWidth: 1.2)
                    Text("\(h)").font(.ui(20, bold: true))
                }
                .frame(width: 50, height: 50)
                VStack(alignment: .leading, spacing: 2) {
                    Text(Quran.shared.range(h)).font(.ui(14)).lineLimit(1)
                    Text(all.isEmpty ? "لا توجد تلاوات مصنفة" : "\(all.count) تلاوة، منزّل منها \(all.count - missing.count)")
                        .font(.ui(13)).foregroundStyle(theme.mut)
                        .contentTransition(.numericText())
                }
                Spacer(minLength: 4)
                if !missing.isEmpty {
                    Button {
                        library.downloadRecordings(missing, of: set)
                    } label: {
                        Text(megas(missing.reduce(0) { $0 + $1.sz })).font(.ui(13, bold: true))
                            .padding(.horizontal, 12).frame(minHeight: 40)
                            .background(theme.surf, in: Capsule())
                    }
                    .buttonStyle(Press())
                    .disabled(library.pack != nil).opacity(library.pack != nil ? 0.5 : 1)
                    .accessibilityLabel("تنزيل تلاوات الحزب \(h)")
                } else if !all.isEmpty {
                    Image(systemName: "checkmark").foregroundStyle(theme.gold)
                }
            }
            .frame(minHeight: 66)
            .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
            .edgeFade()
        }
    }

    /// Rangées par la sourate citée dans le titre.
    @ViewBuilder private func unsorted(_ have: Set<String>) -> some View {
        let groups = Dictionary(grouping: set.unsorted) { $0.s ?? 0 }
        Text("لم نعرف آياتها بدقة من عنوانها. نزّل التلاوة، واستمع إليها، ثم حدد أول آية وآخرها.")
            .font(.ui(13)).foregroundStyle(theme.mut).padding(.bottom, 8)
        ForEach(groups.keys.sorted { ($0 == 0 ? 999 : $0) < ($1 == 0 ? 999 : $1) }, id: \.self) { s in
            let items = groups[s] ?? [], open = surahOpen.contains(s)
            Button {
                withAnimation(.snappy(duration: 0.3)) { if open { surahOpen.remove(s) } else { surahOpen.insert(s) } }
            } label: {
                HStack {
                    Text(s == 0 ? "سورة غير مذكورة" : "\(s). " + Quran.shared.surahs[s - 1].ar).font(.ui(16, bold: true))
                    Spacer()
                    Text("\(items.count)").font(.ui(14)).foregroundStyle(theme.mut)
                    Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(theme.mut)
                }
                .frame(minHeight: 54).contentShape(Rectangle())
            }
            .buttonStyle(Press(scale: 0.97))
            .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
            if open {
                ForEach(items) { r in
                    HStack(spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(r.t).font(.ui(14)).fixedSize(horizontal: false, vertical: true)
                            Text(verbatim: (r.place.map { $0 + "، " } ?? "") + "\(r.y)هـ").font(.ui(12)).foregroundStyle(theme.mut)
                        }
                        Spacer(minLength: 4)
                        if have.contains(r.u) {
                            Image(systemName: "checkmark").foregroundStyle(theme.gold)
                        } else if fetching == r.u {
                            ProgressView().frame(width: 44, height: 44)
                        } else {
                            Button { classify(r) } label: {
                                Image(systemName: "arrow.down.circle").font(.title3).frame(width: 44, height: 44)
                            }
                            .buttonStyle(Press())
                            .disabled(fetching != nil)
                            .accessibilityLabel("تنزيل وتحديد الآيات")
                        }
                    }
                    .padding(.leading, 12).frame(minHeight: 60)
                    .overlay(alignment: .bottom) { theme.line.opacity(0.5).frame(height: 1) }
                    .transition(.opacity)
                }
            }
        }
    }

    private func classify(_ r: Recording) {
        fetching = r.u
        Task {
            do {
                let url = try await library.fetchRecording(r, of: set)
                preset = Preset(file: url, name: (r.s.map { Quran.shared.surahs[$0 - 1].ar + "، " } ?? "") + "\(r.y)هـ",
                                surah: r.s, group: set.name, source: r.u)
            } catch { library.message = "تعذر تنزيل التلاوة. تحقق من الاتصال." }
            fetching = nil
        }
    }
}

/// Taille lisible : « 850 م.ب » ou « 1.7 غ.ب ».
func megas(_ bytes: Int) -> String {
    let mb = Double(bytes) / 1_000_000
    return mb >= 1000 ? String(format: "%.1f غ.ب", mb / 1000) : "\(Int(mb.rounded())) م.ب"
}

/// Case à cocher, plutôt qu'un interrupteur.
struct CheckBox: ToggleStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: {
            HStack(spacing: 10) {
                Image(systemName: configuration.isOn ? "checkmark.square.fill" : "square")
                    .font(.title2).foregroundStyle(configuration.isOn ? theme.gold : theme.mut)
                    .contentTransition(.symbolEffect(.replace))
                configuration.label
                Spacer(minLength: 0)
            }
            .frame(minHeight: 44).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.97))
        .sensoryFeedback(.selection, trigger: configuration.isOn)
        .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}
