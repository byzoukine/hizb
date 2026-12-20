import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

/// Les enregistrements ajoutés, tirés au sort avec la récitation pendant la lecture.
struct PassagesView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @State private var adding = false
    @State private var toDelete: Passage?
    @State private var cutting: Passage?
    @State private var preview: AVAudioPlayer?
    @State private var previewID: String?
    @State private var opened: Set<String> = []
    @State private var groupToDelete: String?
    @State private var choosingRecordings = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("تعديل").font(.ruqaa(38))
                Text("حين تصل إلى آيات أحد هذه المقاطع، يختار التطبيق عشوائيًا بين التلاوة الأصلية ومقاطعك لنفس الآيات.")
                    .foregroundStyle(theme.mut)
                packCard(Pack.haram)
                if let set = Recordings.dakheel { recordingsCard(set) }
                ForEach(groups, id: \.self) { folder($0) }
                ForEach(library.passages.filter { $0.group == nil }) { row($0).transition(.opacity.combined(with: .offset(y: 12))) }
                WideButton(title: "إضافة مقطع") { stopPreview(); adding = true }.padding(.top, 10)
            }
            .padding(20)
            .animation(.snappy(duration: 0.35), value: library.passages)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $adding) { AddPassageView().arabic(theme) }
        .sheet(item: $cutting) { CutsView(id: $0.id).arabic(theme) }
        .sheet(isPresented: $choosingRecordings) {
            if let set = Recordings.dakheel { RecordingsView(set: set).arabic(theme).presentationCornerRadius(28) }
        }
        .onDisappear { stopPreview() }
        .onChange(of: library.pack == nil) { _, idle in UIApplication.shared.isIdleTimerDisabled = !idle }
        .alert("حذف المجلد كله؟", isPresented: Binding(get: { groupToDelete != nil }, set: { if !$0 { groupToDelete = nil } }), presenting: groupToDelete) { g in
            Button("حذف", role: .destructive) {
                stopPreview()
                let ids = Set(library.passages.filter { $0.group == g }.map(\.id))
                if player.spans.contains(where: { $0.piece.passage.map(ids.contains) == true }) { player.stop() }
                library.deleteGroup(g)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { g in Text("ستُحذف كل مقاطع «\(g)» وبدايات الأحزاب التي حددتها فيها.") }
        .alert("حذف المقطع؟", isPresented: Binding(get: { toDelete != nil }, set: { if !$0 { toDelete = nil } }), presenting: toDelete) { p in
            Button("حذف", role: .destructive) {
                stopPreview()
                if player.spans.contains(where: { $0.piece.passage == p.id }) { player.stop() }
                library.deletePassage(p)
            }
            Button("إلغاء", role: .cancel) {}
        } message: { Text($0.name) }
    }

    /// Dossiers, dans l'ordre où ils apparaissent.
    private var groups: [String] {
        var out: [String] = []
        for p in library.passages { if let g = p.group, !out.contains(g) { out.append(g) } }
        return out
    }

    private func packCard(_ pack: Pack) -> some View {
        let have = library.surahs(in: pack.name).count, total = pack.surahs.count
        return Group {
            if have < total {
                VStack(alignment: .leading, spacing: 10) {
                    Text(pack.name).font(.ui(18, bold: true))
                    Text(pack.detail + "، \(total) سورة، نحو 1.5 غيغابايت. يُفضّل اتصال Wi-Fi.").font(.ui(14)).foregroundStyle(theme.mut)
                    if let p = library.pack, library.packName == pack.name {
                        Text("السورة \(min(p.done + 1, p.total)) من \(p.total)").font(.ui(15, bold: true))
                        ProgressView(value: (Double(p.done) + p.current) / Double(p.total)).tint(theme.gold)
                        Text("اترك التطبيق مفتوحًا حتى ينتهي التنزيل.").font(.ui(13)).foregroundStyle(theme.mut)
                        Button("إيقاف") { library.stopPack() }.foregroundStyle(theme.red).frame(minHeight: 44)
                    } else {
                        WideButton(title: have == 0 ? "تنزيل السور كلها" : "متابعة التنزيل (\(have) من \(total))") { library.downloadPack(pack) }
                            .disabled(library.pack != nil).opacity(library.pack != nil ? 0.5 : 1)
                    }
                }
                .padding(16)
                .background(theme.surf, in: RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.line, lineWidth: 1))
            }
        }
    }

    /// Tilawat en prière : téléchargées pour les hizbs de محفوظي, ou hizb par hizb.
    private func recordingsCard(_ set: Recordings) -> some View {
        let mine = set.touching(player.tour.scope), have = library.recordings(in: set.name)
        let missing = mine.filter { !have.contains($0.u) }
        let mb = missing.reduce(0) { $0 + $1.sz } / 1_000_000
        return VStack(alignment: .leading, spacing: 10) {
            Text(set.name).font(.ui(18, bold: true))
            Text(set.detail + "، \(set.items.count) تلاوة مسجلة في الصلاة، مرتبة بالآيات.").font(.ui(14)).foregroundStyle(theme.mut)
            if let p = library.pack, library.packName == set.name {
                Text("التلاوة \(min(p.done + 1, p.total)) من \(p.total)").font(.ui(15, bold: true))
                    .contentTransition(.numericText()).animation(.smooth, value: p.done)
                ProgressView(value: (Double(p.done) + p.current) / Double(max(p.total, 1))).tint(theme.gold)
                Text("اترك التطبيق مفتوحًا حتى ينتهي التنزيل.").font(.ui(13)).foregroundStyle(theme.mut)
                Button("إيقاف") { library.stopPack() }.foregroundStyle(theme.red).frame(minHeight: 44)
            } else {
                if missing.isEmpty {
                    Text(mine.isEmpty ? "لا توجد تلاوات لأحزاب محفوظي." : "كل تلاوات أحزاب محفوظي منزّلة (\(mine.count)).")
                        .font(.ui(14, bold: true)).foregroundStyle(theme.gold)
                } else {
                    WideButton(title: "تنزيل تلاوات محفوظي (\(missing.count)، \(mb) م.ب)") { library.downloadRecordings(missing, of: set) }
                        .disabled(library.pack != nil).opacity(library.pack != nil ? 0.5 : 1)
                }
                Button { choosingRecordings = true } label: {
                    Text("اختيار حسب الحزب").font(.ui(15, bold: true)).foregroundStyle(theme.gold).frame(minHeight: 44)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(theme.surf, in: RoundedRectangle(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(theme.line, lineWidth: 1))
    }

    private func folder(_ g: String) -> some View {
        let items = library.passages.filter { $0.group == g }.sorted { $0.from < $1.from }
        let open = opened.contains(g), marked = items.filter { !$0.crossed.isEmpty }
        let done = marked.filter { ($0.cuts?.count ?? 0) == $0.crossed.count }.count
        return VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    withAnimation(.snappy(duration: 0.3)) { if open { opened.remove(g) } else { opened.insert(g) } }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: open ? "folder.fill" : "folder").font(.title2).foregroundStyle(theme.gold)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(g).font(.ui(17, bold: true))
                            Text("\(items.count) " + (g == Pack.haram.name ? "سورة" : "مقطع") + (marked.isEmpty ? "" : "، بدايات الأحزاب مكتملة في \(done) من \(marked.count)"))
                                .font(.ui(13)).foregroundStyle(theme.mut)
                        }
                        Spacer(minLength: 4)
                        Image(systemName: "chevron.down").rotationEffect(.degrees(open ? 180 : 0)).foregroundStyle(theme.mut)
                    }
                    .frame(minHeight: 72).contentShape(Rectangle())
                }
                .accessibilityIdentifier("dossier")
                Menu {
                    Button(role: .destructive) { groupToDelete = g } label: { Label("حذف المجلد", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis").frame(width: 44, height: 44).contentShape(Rectangle()) }
                .accessibilityLabel("خيارات المجلد")
            }
            .buttonStyle(.plain)
            .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
            if open {
                LazyVStack(spacing: 0) { ForEach(items) { row($0).padding(.leading, 18) } }
                    .transition(.opacity)
            }
        }
    }

    private func row(_ p: Passage) -> some View {
        let first = Quran.hizb(of: p.from), last = Quran.hizb(of: p.to)
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.ui(16, bold: true))
                Text("\(Quran.text(p.from, p.to))، الحزب \(first)" + (last > first ? "–\(last)" : "")).font(.ui(13)).foregroundStyle(theme.mut)
                if !p.crossed.isEmpty {
                    Button { stopPreview(); cutting = p } label: {
                        Text("بدايات الأحزاب: \(p.cuts?.count ?? 0) من \(p.crossed.count)")
                            .font(.ui(14, bold: true)).foregroundStyle(theme.gold).frame(minHeight: 44).contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("bidayat")
                }
            }
            Spacer(minLength: 8)
            Button { listen(p) } label: {
                Image(systemName: previewID == p.id ? "stop.fill" : "play.fill").frame(width: 46, height: 46)
            }
            .accessibilityLabel(previewID == p.id ? "إيقاف" : "استماع")
            Button { toDelete = p } label: { Image(systemName: "trash").frame(width: 46, height: 46) }
                .accessibilityLabel("حذف")
        }
        .buttonStyle(.plain)
        .frame(minHeight: 72)
        .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
    }

    private func listen(_ p: Passage) {
        let same = previewID == p.id
        stopPreview()
        guard !same else { return }
        if player.isPlaying { player.pause() }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        preview = try? AVAudioPlayer(contentsOf: library.url(of: p))
        preview?.currentTime = p.start
        if preview?.play() == true { previewID = p.id }
    }

    private func stopPreview() {
        preview?.stop()
        preview = nil
        previewID = nil
    }
}

struct AddPassageView: View {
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
    @State private var choosing: Choice?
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
                SheetTitle(text: "إضافة مقطع")
                Button { picking = true } label: {
                    Text(file?.lastPathComponent ?? "اختر ملف MP3").multilineTextAlignment(.center)
                        .padding(12).frame(maxWidth: .infinity, minHeight: 84)
                        .overlay(RoundedRectangle(cornerRadius: 18)
                            .stroke(file == nil ? theme.off : theme.gold, style: StrokeStyle(lineWidth: 2, dash: file == nil ? [7] : [])))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                VStack(alignment: .leading, spacing: 6) {
                    Text("اسم المقطع").foregroundStyle(theme.mut)
                    TextField("مثال: تراويح 1445", text: $name)
                        .padding(.horizontal, 14).frame(minHeight: 50)
                        .background(theme.surf, in: RoundedRectangle(cornerRadius: 14))
                        .overlay(RoundedRectangle(cornerRadius: 14).stroke(theme.off, lineWidth: 1))
                }
                end("من", 0)
                end("إلى", 1)
                Text(failure ?? summary).foregroundStyle(failure != nil || to < from ? theme.red : theme.mut)
                WideButton(title: saving ? "جارٍ الحفظ" : "حفظ المقطع", disabled: file == nil || to < from || saving, action: save)
            }
            .padding(20)
        }
        .background(theme.bg.ignoresSafeArea())
        .onAppear(perform: prefill)
        .sheet(item: $choosing) { c in
            ChoiceView(choice: c, surah: surahs[c.end], ayah: ayahs[c.end]) { value in
                if c.ayah { ayahs[c.end] = value } else { choose(value, c.end) }
            }
            .arabic(theme)
        }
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
        .buttonStyle(.plain)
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

    private func prefill() {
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
                let p = try await library.addPassage(file, name: title.isEmpty ? "مقطع" : title, from: from, to: to)
                if p.crossed.isEmpty { dismiss() } else { withAnimation(.snappy(duration: 0.3)) { added = p } }
            } catch { failure = error.localizedDescription }
            saving = false
        }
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
                .buttonStyle(.plain)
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
                .buttonStyle(.plain)
                .id(n)
                .accessibilityIdentifier("ayah-\(n)")
            }
        }
        .padding(.horizontal, 20).padding(.bottom, 30)
    }

    private func choose(_ n: Int) { pick(n); dismiss() }
}

/// Les tilawat en prière, hizb par hizb : combien existent, combien sont déjà dans l'app.
struct RecordingsView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    let set: Recordings

    var body: some View {
        let have = library.recordings(in: set.name)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                SheetTitle(text: set.name)
                if let p = library.pack, library.packName == set.name {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("التلاوة \(min(p.done + 1, p.total)) من \(p.total)").font(.ui(15, bold: true))
                        ProgressView(value: (Double(p.done) + p.current) / Double(max(p.total, 1))).tint(theme.gold)
                        Button("إيقاف") { library.stopPack() }.foregroundStyle(theme.red).frame(minHeight: 44)
                    }
                    .padding(.bottom, 10)
                    .transition(.opacity)
                }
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
                            Text(all.isEmpty ? "لا توجد تلاوات" : "\(all.count) تلاوة، منزّل منها \(all.count - missing.count)")
                                .font(.ui(13)).foregroundStyle(theme.mut)
                                .contentTransition(.numericText())
                        }
                        Spacer(minLength: 4)
                        if !missing.isEmpty {
                            Button {
                                library.downloadRecordings(missing, of: set)
                            } label: {
                                Text("\(missing.reduce(0) { $0 + $1.sz } / 1_000_000) م.ب").font(.ui(13, bold: true))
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
                }
            }
            .padding(20)
            .animation(.smooth(duration: 0.3), value: library.pack == nil)
        }
        .background(theme.bg.ignoresSafeArea())
    }
}
