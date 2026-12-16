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
    @State private var preview: AVAudioPlayer?
    @State private var previewID: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text("تعديل").font(.ruqaa(38))
                Text("حين تصل إلى آيات أحد هذه المقاطع، يختار التطبيق عشوائيًا بين التلاوة الأصلية ومقاطعك لنفس الآيات.")
                    .foregroundStyle(theme.mut)
                ForEach(library.passages) { row($0).transition(.opacity.combined(with: .offset(y: 12))) }
                WideButton(title: "إضافة مقطع") { stopPreview(); adding = true }.padding(.top, 10)
            }
            .padding(20)
            .animation(.snappy(duration: 0.35), value: library.passages)
        }
        .scrollIndicators(.hidden)
        .sheet(isPresented: $adding) { AddPassageView().arabic(theme) }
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
        return HStack(spacing: 4) {
            VStack(alignment: .leading, spacing: 2) {
                Text(p.name).font(.ui(16, bold: true))
                Text("\(Quran.text(p.from, p.to))، الحزب \(first)" + (last > first ? "–\(last)" : "")).font(.ui(13)).foregroundStyle(theme.mut)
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

    private var from: Int { Quran.verse(surahs[0], ayahs[0]) }
    private var to: Int { Quran.verse(surahs[1], ayahs[1]) }

    var body: some View {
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
        return "\(Quran.text(from, to)). عدد الآيات: \(to - from + 1)."
    }

    private func end(_ title: String, _ i: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).foregroundStyle(theme.mut)
            HStack(spacing: 8) {
                Picker("السورة", selection: Binding(get: { surahs[i] }, set: { choose($0, i) })) {
                    ForEach(Quran.shared.surahs) { Text("\($0.id)  \($0.ar)").tag($0.id) }
                }
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(theme.surf, in: RoundedRectangle(cornerRadius: 14))
                Picker("الآية", selection: $ayahs[i]) {
                    ForEach(1...Quran.ayahCounts[surahs[i] - 1], id: \.self) { Text("\($0)").tag($0) }
                }
                .id(surahs[i])
                .frame(width: 110).frame(minHeight: 50)
                .background(theme.surf, in: RoundedRectangle(cornerRadius: 14))
            }
        }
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
                try await library.addPassage(file, name: title.isEmpty ? "مقطع" : title, from: from, to: to)
                dismiss()
            } catch { failure = error.localizedDescription }
            saving = false
        }
    }
}
