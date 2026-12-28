import SwiftUI
import UniformTypeIdentifiers

/// Le studio : enregistrer ou importer, puis écouter.
struct StudioView: View {
    @EnvironmentObject var studio: StudioStore
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var picking = false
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
                StudioStage(recorder: studio.recorder, importing: studio.importing) { picking = true }
                if !studio.recording { list }
            }
            .padding(20)
            .animation(.smooth(duration: 0.3), value: studio.recording)
            .animation(.snappy(duration: 0.3), value: studio.takes)
        }
        .scrollIndicators(.hidden)
        .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .movie]) { result in
            guard case .success(let url) = result else { return }
            Task { opened = await studio.bring(url) }
        }
        .sheet(isPresented: $tips) { TipsView().arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(28) }
        .sheet(item: $opened) { TakeView(take: $0).arabic(theme).presentationDragIndicator(.visible).presentationCornerRadius(28) }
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
            }
        }
        .padding(.top, 28)
    }

    private func row(_ t: Take) -> some View {
        HStack(spacing: 10) {
            Button { sure = nil; opened = t } label: {
                HStack(spacing: 12) {
                    Image(systemName: "play.fill").font(.system(size: 14, weight: .bold)).foregroundStyle(theme.gold)
                        .frame(width: 40, height: 40).background(theme.on, in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        Text(t.name).font(.ui(15, bold: true)).lineLimit(2).multilineTextAlignment(.leading)
                        Text("\(clock(t.duration)) · \(t.date.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ar@numbers=latn"))))")
                            .font(.ui(13)).foregroundStyle(theme.mut)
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
            Group {
                if live {
                    pill(recorder.phase == .paused ? "متابعة" : "إيقاف مؤقت", recorder.phase == .paused ? "mic" : "pause.fill") {
                        if recorder.phase == .paused { recorder.resume() } else { recorder.pause() }
                    }
                    .disabled(recorder.listening).opacity(recorder.listening ? 0.4 : 1)
                } else {
                    pill("استيراد ملف", "square.and.arrow.down", action: pick).disabled(importing).opacity(importing ? 0.4 : 1)
                }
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

    private func pill(_ title: String, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image).font(.ui(14.5)).padding(.horizontal, 16).frame(minHeight: 46).background(theme.surf, in: Capsule())
        }
        .buttonStyle(Press())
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

/// Écoute d'une prise : nom, onde, transport.
struct TakeView: View {
    let take: Take
    @EnvironmentObject var studio: StudioStore
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @StateObject private var listener = StudioListener()
    @State private var name = ""
    @State private var bars: [Float] = []

    var body: some View {
        ScrollView {
            VStack(spacing: 12) {
                SheetTitle(text: "الاستماع")
                TextField("اسم التسجيل", text: $name).font(.ruqaa(27)).multilineTextAlignment(.center)
                    .submitLabel(.done).onSubmit { studio.rename(take.id, name) }
                Wave(bars: bars, part: listener.duration > 0 ? listener.time / listener.duration : 0) { listener.seek($0 * listener.duration) }
                    .frame(height: 124)
                HStack {
                    Text(clock(listener.time))
                    Spacer()
                    Text(clock(take.duration))
                }
                .font(.ui(13)).monospacedDigit().foregroundStyle(theme.mut).environment(\.layoutDirection, .leftToRight)
                HStack(spacing: 22) {
                    skip("gobackward.5", "رجوع 5 ثوانٍ", -5)
                    Medal(size: 136, icon: listener.playing ? "pause.fill" : "play.fill", label: listener.playing ? "إيقاف مؤقت" : "تشغيل", active: listener.playing) {
                        if player.isPlaying { player.pause() }
                        listener.toggle()
                    }
                    .disabled(!listener.ready)
                    skip("goforward.5", "تقديم 5 ثوانٍ", 5)
                }
                .environment(\.layoutDirection, .leftToRight)
                Text("الصوت الخام").font(.ui(13)).foregroundStyle(theme.mut)
            }
            .padding(20)
        }
        .scrollIndicators(.hidden)
        .background(theme.bg.ignoresSafeArea())
        .onAppear {
            name = take.name
            let now = studio.takes.first { $0.id == take.id } ?? take
            listener.open(studio.url(of: now), from: now.silence)
        }
        .task {
            let now = studio.takes.first { $0.id == take.id } ?? take
            bars = await StudioAudio.peaks(studio.url(of: now), from: now.silence, count: 84)
        }
        .onChange(of: player.isPlaying) { _, on in if on { listener.pause() } }
        .onDisappear {
            listener.pause()
            studio.rename(take.id, name)
        }
    }

    private func skip(_ image: String, _ label: String, _ by: Double) -> some View {
        Button { listener.seek(listener.time + by) } label: { Image(systemName: image).font(.title2).frame(width: 56, height: 56).contentShape(Rectangle()) }
            .buttonStyle(Press()).accessibilityLabel(label)
    }
}

/// L'onde de la prise. Le doigt déplace la lecture.
private struct Wave: View {
    @Environment(\.theme) private var theme
    let bars: [Float]
    let part: Double
    let seek: (Double) -> Void
    var body: some View {
        GeometryReader { geo in
            Canvas { context, size in
                guard !bars.isEmpty else { return }
                let step = (size.width - 20) / CGFloat(bars.count)
                for (i, v) in bars.enumerated() {
                    let h = max(3, CGFloat(v) * (size.height - 24))
                    let r = CGRect(x: 10 + (CGFloat(i) + 0.25) * step, y: (size.height - h) / 2, width: step / 2, height: h)
                    context.fill(Path(roundedRect: r, cornerRadius: step / 4), with: .color((Double(i) + 0.5) / Double(bars.count) < part ? theme.gold : theme.mut))
                }
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { seek(min(1, max(0, Double(($0.location.x - 10) / max(1, geo.size.width - 20))))) })
        }
        .background(theme.surf, in: RoundedRectangle(cornerRadius: 18))
        .overlay { if bars.isEmpty { ProgressView().tint(theme.gold) } }
        .environment(\.layoutDirection, .leftToRight)
        .accessibilityHidden(true)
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
