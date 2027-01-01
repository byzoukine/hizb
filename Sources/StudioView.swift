import SwiftUI
import UniformTypeIdentifiers

/// Le studio : enregistrer ou importer, puis écouter.
struct StudioView: View {
    @EnvironmentObject var studio: StudioStore
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var picking = false
    /// Ouverte par son bouton lecture : l'écoute part seule.
    @State private var playing = false
    @State private var tips = false
    @State private var opened: Take?
    @State private var sure: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                HStack {
                    Text("الاستوديو").font(.ruqaa(38))
                    Spacer()
                    Button { tips = true } label: {
                        Image(systemName: "lightbulb").font(.system(size: 19, weight: .medium)).foregroundStyle(theme.gold)
                            .frame(width: 46, height: 46).background(theme.surf, in: Circle())
                    }
                    .buttonStyle(Press()).accessibilityLabel("نصائح")
                }
                .rise(0)
                StudioStage(recorder: studio.recorder, importing: studio.importing) { picking = true }.rise(1)
                if !studio.recording { list.rise(2) }
            }
            .padding(20)
            .animation(.smooth(duration: 0.3), value: studio.recording)
            .animation(.snappy(duration: 0.3), value: studio.takes)
        }
        .scrollIndicators(.hidden)
        .filePicker(isPresented: $picking, types: [.audio, .movie]) { url in
            playing = false
            Task {
                let take = await studio.bring(url)
                // La fenêtre de choix finit de se fermer avant que la suivante s'ouvre.
                try? await Task.sleep(for: .seconds(0.6))
                opened = take
            }
        }
        .sheet(isPresented: $tips) { TipsView().arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(28) }
        .sheet(item: $opened) { TakeView(id: $0.id, autoplay: playing).arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(28) }
        .onAppear(perform: show)
        .onReceive(studio.recorder.$latest) { if $0 != nil { Task { show() } } }
        .alert("الاستوديو", isPresented: Binding(get: { studio.message != nil }, set: { if !$0 { studio.message = nil } })) {
            Button("حسنًا") {}
        } message: { Text(studio.message ?? "") }
    }

    /// Ouvre la prise qui vient d'être enregistrée.
    private func show() {
        guard let t = studio.recorder.latest else { return }
        studio.recorder.latest = nil
        playing = false
        opened = t
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("تسجيلاتي").font(.ruqaa(24))
                Spacer()
                if !studio.takes.isEmpty { Text("\(studio.takes.count)").font(.ui(13)).foregroundStyle(theme.mut) }
            }
            .padding(.horizontal, 4)
            if studio.takes.isEmpty {
                Text("سيظهر تسجيلك الأول هنا.").foregroundStyle(theme.mut).padding(.horizontal, 4)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(studio.takes) { t in
                        row(t)
                        if t.id != studio.takes.last?.id { theme.line.frame(height: 1).padding(.leading, 16) }
                    }
                }
                .card(theme)
                Text("كل تسجيل يُحفظ أيضًا في مقاطعي، ويدخل القرعة بعد اختيار آياته.").font(.ui(13)).foregroundStyle(theme.mut).padding(.horizontal, 8)
            }
        }
        .padding(.top, 28)
    }

    private func row(_ t: Take) -> some View {
        HStack(spacing: 10) {
            Button { sure = nil; playing = true; opened = t } label: {
                Image(systemName: "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.gold)
                    .frame(width: 40, height: 40).background(theme.on, in: Circle()).frame(width: 46, height: 46)
            }
            .buttonStyle(Press()).accessibilityLabel("استماع")
            Button { sure = nil; playing = false; opened = t } label: {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.name).font(.ui(15, bold: true)).lineLimit(2).multilineTextAlignment(.leading)
                        let p = studio.passage(of: t, in: library)
                        Text("\(clock(t.duration)) · " + (p.map { TakeView.verses($0) } ?? "لم تُحدَّد الآيات"))
                            .font(.ui(13)).foregroundStyle(p == nil ? theme.gold : theme.mut).multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(Press(scale: 0.98)).accessibilityIdentifier("take")
            Button {
                if sure == t.id { sure = nil; studio.delete(t) } else { sure = t.id }
            } label: {
                Group {
                    if sure == t.id { Text("حذف؟").font(.ui(13, bold: true)).foregroundStyle(theme.red) }
                    else { Image(systemName: "trash").foregroundStyle(theme.mut) }
                }
                .frame(minWidth: 46, minHeight: 46).contentShape(Rectangle())
            }
            .buttonStyle(Press()).accessibilityLabel(sure == t.id ? "تأكيد الحذف" : "حذف")
        }
        .padding(.horizontal, 12).padding(.vertical, 8).frame(minHeight: 72)
    }
}

/// L'arche, le grand bouton et l'état de l'enregistrement. À part, car il se redessine vingt fois par seconde.
private struct StudioStage: View {
    @ObservedObject var recorder: Recorder
    @EnvironmentObject var studio: StudioStore
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    let importing: Bool
    let pick: () -> Void
    private let width: CGFloat = 286

    var body: some View {
        let live = recorder.active
        VStack(spacing: 2) {
            ZStack {
                ArchScene(tour: nil) { w in center.frame(width: w * 0.72, height: w * 0.6).offset(y: -w * 0.03) }
                LevelBeads(level: recorder.state.level, hot: recorder.state.hot)
            }
            .frame(width: width, height: width / Arch.ratio)
            Medal(icon: live ? "stop.fill" : "mic.fill", label: live ? "إنهاء التسجيل" : "ابدأ التسجيل", active: live) {
                if live { recorder.finish() } else {
                    if player.isPlaying { player.pause() }
                    Task { await recorder.start() }
                }
            }
            .padding(.top, -70)
            .disabled(recorder.phase == .opening || importing)
            Text(live ? "إنهاء التسجيل" : importing ? "جارٍ قراءة الملف…" : "ابدأ التسجيل").font(.ui(17, bold: true))
            Text(line).foregroundStyle(theme.mut).multilineTextAlignment(.center).frame(minHeight: 24)
            if recorder.denied {
                Button("فتح الإعدادات") { if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) } }
                    .font(.ui(15, bold: true)).foregroundStyle(theme.gold).frame(minHeight: 44)
            }
            HStack(spacing: 8) {
                if live {
                    pill(recorder.phase == .paused ? "متابعة" : "إيقاف مؤقت", recorder.phase == .paused ? "mic" : "pause.fill") {
                        if recorder.phase == .paused { recorder.resume() } else { recorder.pause() }
                    }
                    .disabled(recorder.listening).opacity(recorder.listening ? 0.4 : 1)
                } else {
                    pill("استيراد ملف", "square.and.arrow.down", action: pick).disabled(importing).opacity(importing ? 0.4 : 1)
                }
                pill("الصدى في السماعة", "headphones", on: recorder.echo) { recorder.toggleEcho() }
            }
            .padding(.top, 10)
            Text("صوت خام بلا ضغط · \(room)").font(.ui(13)).foregroundStyle(theme.mut).padding(.top, 12)
        }
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var center: some View {
        if recorder.active {
            VStack(spacing: 2) {
                Text(recorder.phase == .paused ? "متوقف" : recorder.phase == .opening || recorder.listening ? "أنصت" : "اتلُ").font(.ui(18, bold: true))
                Text(recorder.listening || recorder.phase == .opening ? "\(max(1, Int((Recorder.lead - recorder.state.seconds).rounded(.up))))" : clock(recorder.voiceTime))
                    .font(.ui(50, bold: true)).monospacedDigit().foregroundStyle(theme.gold).lineLimit(1).minimumScaleFactor(0.5)
                if recorder.listening { Text("أقيس هدوء الغرفة").font(.ui(13)).foregroundStyle(theme.mut) }
            }
        } else {
            Text("وَرَتِّلِ ٱلۡقُرۡءَانَ تَرۡتِيلًا").font(.hafs(23)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }

    private var line: String {
        if let n = recorder.notice { return n }
        guard recorder.active else { return "اضغط، اصمت ثانيتين، ثم اتلُ" }
        switch recorder.state.advice {
        case .loud: return "الصوت عالٍ: أبعد الجهاز قليلًا"
        case .far: return "الصوت بعيد: اقترب إلى 15–25 سم"
        case .good: return "المستوى ممتاز، تابع"
        case nil: return ""
        }
    }

    /// Durée que la place libre permet encore d'enregistrer : 24 bits à 48 kHz.
    private var room: String {
        let hours = Double(max(0, studio.free - 500_000_000)) / (48_000 * 3 * 3600)
        return hours >= 20 ? "المساحة كافية" : hours >= 1 ? "المساحة تكفي نحو \(Int(hours)) س" : "المساحة تكفي نحو \(Int(hours * 60)) د"
    }

    private func pill(_ title: String, _ image: String, on: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: image)
                Text(title).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.ui(14, bold: on)).foregroundStyle(on ? theme.bg : theme.ink)
            .padding(.horizontal, 14).frame(minHeight: 46).background(on ? theme.gold : theme.surf, in: Capsule())
        }
        .buttonStyle(Press()).animation(.easeOut(duration: 0.2), value: on)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Les 60 perles montent des deux côtés avec la voix ; la pointe rougit si le micro sature.
private struct LevelBeads: View {
    @Environment(\.theme) private var theme
    let level: Double
    let hot: Bool
    var body: some View {
        Canvas { context, size in
            let line = Arch(inset: 0, closed: false).path(in: CGRect(origin: .zero, size: size)), u = size.width / 340
            for i in 0..<60 {
                guard let p = line.trimmedPath(from: 0, to: (CGFloat(i) + 0.5) / 60).currentPoint else { continue }
                let d = min(i, 59 - i), on = level * 30 > Double(d) + 0.3, r = (on ? 4 : 3) * u
                context.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: 2 * r, height: 2 * r)),
                             with: .color(on ? (hot && d > 24 ? theme.red : theme.gold) : theme.off))
            }
        }
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false).accessibilityHidden(true)
    }
}

/// Petite barre au-dessus du menu quand on change d'onglet pendant un enregistrement.
struct RecorderBar: View {
    @ObservedObject var recorder: Recorder
    @Environment(\.theme) private var theme
    let open: () -> Void
    var body: some View {
        HStack(spacing: 14) {
            Button(action: open) {
                HStack(spacing: 14) {
                    Image(systemName: "mic.fill").font(.title3).foregroundStyle(theme.gold)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(recorder.phase == .paused ? "التسجيل متوقف" : "يسجّل الآن").font(.ui(15, bold: true))
                        Text(clock(recorder.voiceTime)).font(.ui(13)).monospacedDigit().foregroundStyle(theme.mut)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            Button { recorder.finish() } label: { Image(systemName: "stop.fill").font(.title2).frame(width: 46, height: 48) }
                .accessibilityLabel("إنهاء التسجيل")
        }
        .buttonStyle(Press(scale: 0.97))
        .padding(.leading, 18).padding(.trailing, 6).padding(.vertical, 6)
        .background(theme.surf, in: RoundedRectangle(cornerRadius: 22))
        .padding(.horizontal, 14)
    }
}

/// Une prise ouverte : écoute et coupe, réglages du son, choix des versets.
struct TakeView: View {
    let id: String
    var autoplay = false
    @EnvironmentObject var studio: StudioStore
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var listener = StudioListener()
    @StateObject private var desk: StudioDesk
    @State private var loaded = false
    @State private var page = Page.play
    @State private var name = ""
    @State private var bars: [Float] = []
    @State private var raw = false
    @State private var sound = StudioSound()
    /// Début et fin gardés, en secondes dans le fichier.
    @State private var cut = [0.0, 1.0]
    /// Début du son actuellement dans le lecteur.
    @State private var base = 0.0
    @State private var surahs = [1, 1]
    @State private var ayahs = [1, 7]
    @State private var saving = false
    @State private var exporting: StudioAudio.Format?
    @State private var shared: Shared?
    @State private var cutting: Passage?
    @State private var failure: String?

    init(id: String, autoplay: Bool = false) {
        self.id = id
        self.autoplay = autoplay
        _desk = StateObject(wrappedValue: StudioDesk.of(id))
    }

    enum Page { case play, sound, verses }
    struct Shared: Identifiable { let url: URL; var id: String { url.path } }

    static func verses(_ p: Passage) -> String {
        let a = Quran.hizb(of: p.from), b = Quran.hizb(of: p.to)
        return "\(Quran.text(p.from, p.to)) · الحزب \(a)" + (b > a ? "–\(b)" : "")
    }

    private var take: Take? { studio.takes.first { $0.id == id } }
    private var passage: Passage? { take.flatMap { studio.passage(of: $0, in: library) } }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                ZStack(alignment: .top) {
                    switch page {
                    case .play: listening.transition(.opacity.combined(with: .offset(x: 26)))
                    case .sound: settings.transition(.opacity.combined(with: .offset(x: -26)))
                    case .verses: choosing.transition(.opacity.combined(with: .offset(x: -26)))
                    }
                }
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        .background(theme.bg.ignoresSafeArea())
        .onAppear(perform: load)
        .task { if let t = take { bars = await StudioAudio.peaks(studio.url(of: t), from: t.silence, count: 84) } }
        .onChange(of: desk.ready) { _, r in if let r { install(r) } }
        .onChange(of: desk.analysis == nil) { _, _ in if let a = desk.analysis, let t = take, t.cut == nil { cut = [max(t.silence, a.start), a.end] } }
        .onChange(of: player.isPlaying) { _, on in if on { listener.pause() } }
        .onDisappear(perform: leave)
        .sheet(item: $shared) { ShareSheet(url: $0.url).presentationDetents([.medium, .large]) }
        .sheet(item: $cutting) { CutsView(id: $0.id).arabic(theme) }
    }

    private var header: some View {
        HStack(spacing: 4) {
            if page != .play {
                Button { go(.play) } label: { Image(systemName: "chevron.backward").font(.headline).frame(width: 44, height: 44) }
                    .buttonStyle(Press(scale: 0.9)).accessibilityLabel("رجوع")
            }
            Text(page == .play ? "الاستماع" : page == .sound ? "الصوت" : "الآيات").font(.ruqaa(30))
            Spacer()
            Button { dismiss() } label: { Image(systemName: "xmark").font(.headline).frame(width: 44, height: 44) }
                .buttonStyle(Press(scale: 0.97)).accessibilityLabel("إغلاق")
        }
    }

    private func go(_ p: Page) { withAnimation(.snappy(duration: 0.32)) { page = p } }

    // MARK: Écoute

    private var listening: some View {
        VStack(spacing: 12) {
            TextField("اسم التسجيل", text: $name).font(.ruqaa(27)).multilineTextAlignment(.center)
                .submitLabel(.done).onSubmit(rename)
            wave
            HStack {
                Text(clock(listener.time))
                Spacer()
                Text(clock(cut[1] - cut[0]))
            }
            .font(.ui(13)).monospacedDigit().foregroundStyle(theme.mut).environment(\.layoutDirection, .leftToRight)
            HStack(spacing: 18) {
                HopButton(icon: "gobackward.5", label: "رجوع 5 ثوانٍ", width: 56) { listener.seek(listener.time - 5) }
                Medal(size: 136, icon: listener.playing ? "pause.fill" : "play.fill", label: listener.playing ? "إيقاف مؤقت" : "تشغيل", active: listener.playing, action: toggle)
                    .disabled(!listener.ready).opacity(listener.ready ? 1 : 0.45)
                HopButton(icon: "goforward.5", label: "تقديم 5 ثوانٍ", width: 56) { listener.seek(listener.time + 5) }
            }
            .environment(\.layoutDirection, .leftToRight)
            Segments(titles: ["الاستوديو", "الصوت الخام"], chosen: raw ? 1 : 0) { i in
                raw = i == 1
                if let r = desk.ready { listener.swap(raw ? r.raw : r.studio, at: listener.time) }
            }
            // Même place pour l'avancée et le verdict : rien ne bouge quand le son est prêt.
            Group {
                if desk.progress != nil || desk.failure != nil { work } else { Text(report).font(.ui(13)).foregroundStyle(theme.mut).multilineTextAlignment(.center) }
            }
            .frame(maxWidth: .infinity, minHeight: 40)
            links
            exports
            if let failure { Text(failure).foregroundStyle(theme.red).multilineTextAlignment(.center) }
        }
    }

    private var wave: some View {
        let t = take, start = t?.silence ?? 0, length = max(0.1, t?.duration ?? 1)
        func part(_ s: Double) -> Double { min(1, max(0, (s - start) / length)) }
        return Wave(bars: bars, cut: [part(cut[0]), part(cut[1])], at: part(base + listener.time)) { p in
            listener.seek(start + p * length - base)
        } trim: { i, p in
            let s = start + p * length
            cut[i] = i == 0 ? min(s, cut[1] - 0.5) : max(s, cut[0] + 0.5)
        } done: {
            let c = cut
            studio.edit(id) { $0.cut = c }
            refresh()
        }
        .frame(height: 124)
    }

    @ViewBuilder private var work: some View {
        if let p = desk.progress {
            VStack(spacing: 6) {
                Text("جارٍ تجهيز صوت الاستوديو…").font(.ui(13)).foregroundStyle(theme.mut)
                ProgressView(value: min(1, max(0, p))).tint(theme.gold).animation(.smooth, value: p)
            }
            .transition(.opacity)
        } else if let f = desk.failure {
            Text(f).font(.ui(13)).foregroundStyle(theme.red).multilineTextAlignment(.center)
        }
    }

    /// Verdict sur la prise, avec les mêmes seuils que le studio web.
    private var report: String {
        guard let a = desk.analysis else { return " " }
        if !a.voiced { return "لا أسمع صوتًا في هذا التسجيل" }
        if a.clip > 20 { return "تشبّع الميكروفون أحيانًا: ابتعد قليلًا في المرة القادمة" }
        if a.bandwidth < 7800 { return "هذا الميكروفون يقطع الترددات العالية، غالبًا بسبب البلوتوث" }
        if a.snr < 20 { return "الغرفة فيها ضجيج أو الصوت بعيد: اقترب من الميكروفون" }
        return a.snr < 32 ? "تسجيل جيد، ويصير أنقى إذا اقتربت من الميكروفون" : "تسجيل ممتاز: صوت واضح وغرفة هادئة"
    }

    private var links: some View {
        VStack(spacing: 0) {
            link("book", "الآيات", passage.map { Self.verses($0) + " · في القرعة" } ?? "اخترها لتدخل التلاوة في القرعة", new: passage == nil) { go(.verses) }
            theme.line.frame(height: 1).padding(.leading, 16)
            link("slider.horizontal.3", "الصوت", "\(Room.of(sound.space).title) · الصدى \(Int(sound.amount))%", new: false) { go(.sound) }
        }
        .card(theme)
    }

    private func link(_ image: String, _ title: String, _ sub: String, new: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: image).font(.system(size: 19)).foregroundStyle(theme.gold).frame(width: 28)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.ui(16, bold: true))
                    Text(sub).font(.ui(13)).foregroundStyle(new ? theme.gold : theme.mut).multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward").font(.system(size: 14, weight: .semibold)).foregroundStyle(theme.mut)
            }
            .padding(.horizontal, 16).padding(.vertical, 10).frame(minHeight: 66).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.98))
    }

    private var exports: some View {
        HStack(spacing: 10) {
            export("M4A", "للمشاركة", .aac)
            export("WAV", "أعلى جودة، 24 بت", .wav)
        }
        .disabled(desk.ready == nil || desk.progress != nil || exporting != nil)
        .opacity(desk.ready == nil || desk.progress != nil ? 0.45 : 1)
    }

    private func export(_ title: String, _ sub: String, _ format: StudioAudio.Format) -> some View {
        Button { send(format) } label: {
            VStack(spacing: 2) {
                if exporting == format { ProgressView().tint(theme.gold).frame(height: 22) } else { Text(title).font(.ui(16, bold: true)).frame(height: 22) }
                Text(sub).font(.ui(13)).foregroundStyle(theme.mut)
            }
            .frame(maxWidth: .infinity, minHeight: 66).card(theme).contentShape(Rectangle())
        }
        .buttonStyle(Press(scale: 0.97)).accessibilityLabel("تصدير \(title)")
    }

    private func send(_ format: StudioAudio.Format) {
        guard let r = desk.ready else { return }
        exporting = format
        failure = nil
        let bad = CharacterSet(charactersIn: "/\\:?*\"<>|").union(.newlines)
        let clean = name.components(separatedBy: bad).joined(separator: "-"), title = clean.isEmpty ? "تلاوة" : clean
        Task {
            try? FileManager.default.createDirectory(at: StudioDesk.folder, withIntermediateDirectories: true)
            let url = StudioDesk.folder.appendingPathComponent(title + (format == .wav ? ".wav" : ".m4a"))
            do {
                try await StudioAudio.transcode(r.studio, to: url, format)
                shared = Shared(url: url)
            } catch { failure = "تعذر التصدير. تحقق من المساحة المتاحة." }
            exporting = nil
        }
    }

    // MARK: Son

    private var settings: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("المكان").font(.ruqaa(24))
            HStack(spacing: 8) { ForEach(Room.all) { room($0) } }
            Text(Room.of(sound.space).detail).font(.ui(13)).foregroundStyle(theme.mut)
            dial("الصدى", $sound.amount, 0...100, 1, "\(Int(sound.amount))%")
            dial("الدفء", $sound.warm, -4...6, 0.5, signed(sound.warm))
            dial("الوضوح", $sound.clear, -4...6, 0.5, signed(sound.clear))
            VStack(alignment: .leading, spacing: 2) {
                Text("التنقية").font(.ruqaa(24))
                Text("من الضجيج ومن صدى الغرفة").font(.ui(13)).foregroundStyle(theme.mut)
            }
            Segments(titles: ["تلقائي", "بدون", "خفيف", "متوسط", "قوي"], chosen: (sound.clean ?? -1) + 1) { i in
                sound.clean = i == 0 ? nil : i - 1
                apply()
            }
            work
            HStack(spacing: 10) {
                // Écouter pendant qu'on règle, sans revenir en arrière.
                WideButton(title: listener.playing ? "إيقاف مؤقت" : "استماع", disabled: !listener.ready, action: toggle)
                Button { sound = StudioSound(); apply() } label: {
                    Text("الإعدادات الأصلية").font(.ui(14.5)).padding(.horizontal, 16).frame(minHeight: 54).background(theme.surf, in: Capsule())
                }
                .buttonStyle(Press())
            }
        }
    }

    private func room(_ r: Room) -> some View {
        let on = r.space == sound.space
        return Button {
            withAnimation(.snappy(duration: 0.3)) { sound.space = r.space; sound.amount = r.amount }
            apply()
        } label: {
            VStack(spacing: 6) {
                ZStack(alignment: .bottom) {
                    Color.clear
                    Arch().fill(on ? theme.gold.opacity(0.22) : .clear).overlay(Arch().stroke(on ? theme.gold : theme.off, lineWidth: 1.5))
                        .frame(width: 74 * r.size * Arch.ratio, height: 74 * r.size)
                }
                .frame(height: 78)
                Text(r.title).font(.ui(12, bold: on)).lineLimit(1).minimumScaleFactor(0.7).foregroundStyle(on ? theme.ink : theme.mut)
            }
            .padding(.vertical, 10).padding(.horizontal, 4).frame(maxWidth: .infinity)
            .background(on ? theme.on : theme.surf, in: RoundedRectangle(cornerRadius: 16))
            .contentShape(Rectangle())
        }
        .buttonStyle(Press()).accessibilityLabel(r.title).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func signed(_ v: Double) -> String { (v > 0 ? "+" : "") + String(format: v == v.rounded() ? "%.0f" : "%.1f", v) }

    private func dial(_ title: String, _ value: Binding<Double>, _ range: ClosedRange<Double>, _ step: Double, _ shown: String) -> some View {
        VStack(spacing: 2) {
            HStack {
                Text(title).font(.ui(15, bold: true))
                Spacer()
                Text(shown).monospacedDigit().foregroundStyle(theme.gold).environment(\.layoutDirection, .leftToRight)
            }
            Slider(value: value, in: range, step: step) { editing in if !editing { apply() } }
                .tint(theme.gold).accessibilityLabel(title)
        }
    }

    // MARK: Versets

    private var choosing: some View {
        let from = Quran.verse(surahs[0], ayahs[0]), to = Quran.verse(surahs[1], ayahs[1])
        let crossed = Quran.hizb(of: to) - Quran.hizb(of: from), busy = saving || desk.ready == nil || desk.progress != nil
        return VStack(alignment: .leading, spacing: 18) {
            Text("ما الآيات التي تلوتها في «\(name)»؟").foregroundStyle(theme.mut)
            VersePicker(surahs: $surahs, ayahs: $ayahs)
            Text(to < from ? "نهاية المقطع قبل بدايته." : Quran.text(from, to)).font(.ui(15, bold: true)).foregroundStyle(to < from ? theme.red : theme.gold)
            if crossed > 0 { Text("التلاوة تمر من حزب إلى آخر: تحدّد بداية كل حزب بعد الحفظ.").font(.ui(13)).foregroundStyle(theme.mut) }
            work
            if let failure { Text(failure).foregroundStyle(theme.red) }
            WideButton(title: saving ? "جارٍ الحفظ" : passage == nil ? "إضافة إلى القرعة" : "حفظ الآيات", disabled: busy || to < from) { keep(from, to) }
            if let p = passage {
                Button("إخراج من القرعة") {
                    if player.spans.contains(where: { $0.piece.passage == p.id }) { player.stop() }
                    library.deletePassage(p)
                    studio.edit(id) { $0.passage = nil; $0.mixed = nil; $0.mixedStart = nil }
                    go(.play)
                }
                .foregroundStyle(theme.red).frame(maxWidth: .infinity, minHeight: 46)
            }
        }
    }

    private func keep(_ from: Int, _ to: Int) {
        guard let r = desk.ready else { return }
        saving = true
        failure = nil
        rename()
        Task {
            do {
                let p = try await studio.publish(id, r, from: from, to: to, library: library, player: player)
                go(.play)
                if let p, p.crossed.count > (p.cuts?.count ?? 0) { cutting = p }
            } catch { failure = error.localizedDescription }
            saving = false
        }
    }

    // MARK: Vie de la page

    private func load() {
        guard let t = take, !loaded else { return }
        loaded = true
        desk.users += 1
        name = t.name
        sound = t.sound ?? StudioSound()
        cut = t.cut ?? desk.analysis.map { [max(t.silence, $0.start), $0.end] } ?? [t.silence, t.silence + t.duration]
        base = cut[0]
        if let p = passage {
            let a = Quran.place(p.from), b = Quran.place(p.to)
            surahs = [a.surah, b.surah]; ayahs = [a.ayah, b.ayah]
        } else {
            let a = Quran.place(Quran.bounds(player.tour.hizb).lowerBound)
            surahs = [a.surah, a.surah]; ayahs = [a.ayah, min(a.ayah + 9, Quran.ayahCounts[a.surah - 1])]
        }
        // Calcul commencé lors d'une visite précédente : il continue, ou il est déjà là.
        if let r = desk.ready { install(r) }
        if desk.progress == nil { desk.prepare(studio.url(of: t), t) }
    }

    private func refresh() { if let t = take { desk.prepare(studio.url(of: t), t, soon: true) } }

    private func apply() {
        let s = sound
        StudioStore.usual = s
        studio.edit(id) { $0.sound = s }
        refresh()
    }

    /// Le nouveau rendu remplace l'ancien au même endroit de la récitation, sans couper l'écoute.
    private func install(_ r: StudioDesk.Render) {
        let first = !listener.ready, place = base + listener.time
        base = r.start
        listener.swap(raw ? r.raw : r.studio, at: first ? 0 : place - r.start)
        if first && autoplay { toggle() }
    }

    private func toggle() {
        if player.isPlaying { player.pause() }
        listener.toggle()
    }

    private func rename() {
        studio.rename(id, name)
        if let t = take, let p = passage { library.renamePassage(p.id, t.name) }
    }

    /// En partant, le calcul se termine pour la prochaine écoute, et le morceau de مقاطعي reçoit les derniers réglages.
    private func leave() {
        listener.pause()
        rename()
        let desk = desk, studio = studio, library = library, player = player, id = id
        guard loaded else { return }
        loaded = false
        desk.users -= 1
        Task {
            await desk.settle()
            if desk.users == 0, let p = studio.takes.first(where: { $0.id == id }).flatMap({ studio.passage(of: $0, in: library) }), let r = desk.ready, studio.takes.first(where: { $0.id == id })?.mixed != r.key {
                do { try await studio.publish(id, r, from: p.from, to: p.to, library: library, player: player) }
                catch { studio.message = "تعذر تحديث المقطع في مقاطعي. افتح التسجيل مرة أخرى." }
            }
            StudioDesk.release(id)
            if !studio.takes.contains(where: { $0.id == id }) { Kept.forget(id) }
        }
    }
}

/// Les quatre salles, avec leur écho d'origine.
private struct Room: Identifiable {
    let space: StudioSound.Space
    let title: String
    let detail: String
    let size: CGFloat
    let amount: Double
    var id: String { space.rawValue }
    static let all = [
        Room(space: .cabine, title: "المقصورة", detail: "قريب وجاف، بلا صدى تقريبًا", size: 0.44, amount: 45),
        Room(space: .studio, title: "الاستوديو", detail: "صدى تسجيلات القرّاء", size: 0.62, amount: 66),
        Room(space: .mosquee, title: "المسجد", detail: "واسع ودافئ", size: 0.8, amount: 58),
        Room(space: .haram, title: "الجامع الكبير", detail: "صدى طويل يملأ المكان", size: 1, amount: 56),
    ]
    static func of(_ s: StudioSound.Space) -> Room { all.first { $0.space == s } ?? all[1] }
}

/// Choix entre quelques mots, avec une pastille qui glisse.
private struct Segments: View {
    @Environment(\.theme) private var theme
    let titles: [String]
    let chosen: Int
    let pick: (Int) -> Void
    @Namespace private var space
    var body: some View {
        HStack(spacing: 2) {
            ForEach(titles.indices, id: \.self) { i in
                Button { pick(i) } label: {
                    Text(titles[i]).font(.ui(13.5, bold: i == chosen)).foregroundStyle(i == chosen ? theme.ink : theme.mut)
                        .lineLimit(1).minimumScaleFactor(0.75)
                        .frame(maxWidth: .infinity, minHeight: 42)
                        .background { if i == chosen { Capsule().fill(theme.on).matchedGeometryEffect(id: "choix", in: space) } }
                        .contentShape(Capsule())
                }
                .buttonStyle(Press(scale: 0.97)).accessibilityAddTraits(i == chosen ? .isSelected : [])
            }
        }
        .padding(4).background(theme.surf, in: Capsule())
        .animation(.snappy(duration: 0.28), value: chosen)
        .sensoryFeedback(.selection, trigger: chosen)
    }
}

private struct ShareSheet: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> UIActivityViewController { UIActivityViewController(activityItems: [url], applicationActivities: nil) }
    func updateUIViewController(_ c: UIActivityViewController, context: Context) {}
}

/// L'onde de la prise. Le doigt déplace la lecture ; pris sur un bord, il coupe le début ou la fin.
private struct Wave: View {
    @Environment(\.theme) private var theme
    let bars: [Float]
    /// Début, fin et place de la lecture, de 0 à 1.
    let cut: [Double]
    let at: Double
    let seek: (Double) -> Void
    let trim: (Int, Double) -> Void
    let done: () -> Void
    /// Bord tenu par le doigt : 0 ou 1, −1 pour la lecture.
    @State private var held: Int?
    private let margin: CGFloat = 14

    var body: some View {
        GeometryReader { geo in
            let w = max(1, geo.size.width - 2 * margin)
            Canvas { context, size in draw(context, size) }
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0).onChanged { g in
                    let x = Double((g.location.x - margin) / w)
                    if held == nil {
                        let start = Double((g.startLocation.x - margin) / w), near = cut.map { abs($0 - start) * Double(w) }
                        held = min(near[0], near[1]) < 22 ? (near[0] <= near[1] ? 0 : 1) : -1
                    }
                    if let i = held, i >= 0 { trim(i, min(1, max(0, x))) } else { seek(min(cut[1], max(cut[0], x))) }
                }.onEnded { _ in
                    if let i = held, i >= 0 { done() }
                    held = nil
                })
        }
        .background(theme.surf, in: RoundedRectangle(cornerRadius: 18))
        .overlay { if bars.isEmpty { ProgressView().tint(theme.gold) } }
        .environment(\.layoutDirection, .leftToRight)
        .sensoryFeedback(.selection, trigger: held)
        .accessibilityHidden(true)
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize) {
        let w = size.width - 2 * margin
        guard !bars.isEmpty else { return }
        let step = w / CGFloat(bars.count)
        for (i, v) in bars.enumerated() {
            let h = max(3, CGFloat(v) * (size.height - 28)), p = (Double(i) + 0.5) / Double(bars.count)
            let r = CGRect(x: margin + (CGFloat(i) + 0.25) * step, y: (size.height - h) / 2, width: step / 2, height: h)
            let color = p < cut[0] || p > cut[1] ? theme.off : p < at ? theme.gold : theme.mut
            context.fill(Path(roundedRect: r, cornerRadius: step / 4), with: .color(color))
        }
        for c in cut {
            let x = margin + CGFloat(c) * w
            context.fill(Path(roundedRect: CGRect(x: x - 1.5, y: 8, width: 3, height: size.height - 16), cornerRadius: 1.5), with: .color(theme.gold))
            context.fill(Path(roundedRect: CGRect(x: x - 5, y: size.height / 2 - 14, width: 10, height: 28), cornerRadius: 5), with: .color(theme.gold))
        }
    }
}

private struct TipsView: View {
    @Environment(\.theme) private var theme
    private let tips = [
        ("على بعد 15 إلى 25 سم", "ضع الجهاز مائلًا قليلًا عن الفم حتى لا يضربه النَّفَس."),
        ("غرفة تمتص الصوت", "قرب سرير أو ستارة أو خزانة ملابس مفتوحة. الجدران الفارغة تصنع صدى مزعجًا."),
        ("ميكروفون الجهاز، لا البلوتوث", "السماعات اللاسلكية تقطع الترددات العالية. السلكية لا مشكلة فيها."),
        ("ثبّت الجهاز", "ضعه على حامل أو كتاب، فحركة اليد تغيّر الصوت."),
    ]
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SheetTitle(text: "نصائح").padding(.bottom, 8)
                ForEach(tips.indices, id: \.self) { i in
                    HStack(alignment: .top, spacing: 14) {
                        Text("\(i + 1)").font(.ui(15, bold: true)).foregroundStyle(theme.gold).frame(width: 40, height: 40).background(theme.surf, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text(tips[i].0).font(.ui(16, bold: true))
                            Text(tips[i].1).foregroundStyle(theme.mut)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 14)
                    .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
                }
            }
            .padding(20)
        }
        .background(theme.bg.ignoresSafeArea())
    }
}
