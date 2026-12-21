import AVFoundation
import SwiftUI

/// Les hizbs traversés par un morceau : l'utilisateur donne, s'il le connaît, l'instant où chacun commence.
struct CutsView: View {
    @EnvironmentObject var library: Library
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var choosing: Crossing?

    var body: some View {
        ScrollView {
            if let p = library.passage(id) {
                VStack(alignment: .leading, spacing: 12) {
                    SheetTitle(text: "متى يبدأ كل حزب؟")
                    Text("مقطع «\(p.name)» يمر بأكثر من حزب. حدد لحظة بداية كل حزب ليُستعمل المقطع في كل واحد منها.")
                    Text("اختياري: الحزب الذي لا تحدد بدايته يبقى متصلًا بما قبله.").foregroundStyle(theme.mut)
                    ForEach(p.crossed, id: \.self) { row($0, p) }
                    WideButton(title: "تم") { dismiss() }.padding(.top, 14)
                }
                .padding(20)
            }
        }
        .background(theme.bg.ignoresSafeArea())
        .sheet(item: $choosing) { InstantView(id: id, hizb: $0.id).arabic(theme) }
    }

    private func row(_ h: Int, _ p: Passage) -> some View {
        let time = p.cuts?[h]
        return Button { choosing = Crossing(id: h) } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("الحزب \(h)").font(.ui(18, bold: true))
                    Text(Quran.shared.hizb(h).open).font(.hafs(18)).foregroundStyle(theme.mut).lineLimit(1)
                }
                Spacer(minLength: 4)
                Text(time.map(clock) ?? "تحديد").font(.ui(16, bold: true)).monospacedDigit()
                    .foregroundStyle(time == nil ? theme.ink : theme.onb)
                    .padding(.horizontal, 16).frame(minHeight: 44)
                    .background(time == nil ? theme.surf : theme.gold, in: Capsule())
            }
            .frame(minHeight: 72).contentShape(Rectangle())
            .overlay(alignment: .bottom) { theme.line.frame(height: 1) }
        }
        .buttonStyle(Press(scale: 0.97))
        .accessibilityIdentifier("bidaya-\(h)")
    }
}

private struct Crossing: Identifiable { let id: Int }

/// Écoute d'un fichier, avec la même horloge que la lecture finale.
@MainActor
private final class Listener: ObservableObject {
    @Published var time = 0.0
    @Published private(set) var playing = false
    private let audio = AVPlayer()
    private var observer: Any?
    private var limit = 0.0

    func load(_ url: URL, at start: Double, limit: Double) {
        self.limit = limit
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        audio.replaceCurrentItem(with: AVPlayerItem(asset: asset))
        seek(start)
        observer = audio.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 10), queue: .main) { [weak self] t in
            Task { @MainActor in
                guard let self, self.playing, t.seconds.isFinite else { return }
                self.time = t.seconds
                if t.seconds >= self.limit { self.pause() }
            }
        }
    }
    func seek(_ t: Double) {
        time = min(max(0, t), limit)
        audio.seek(to: CMTime(seconds: time, preferredTimescale: 44_100), toleranceBefore: .zero, toleranceAfter: .zero)
    }
    func toggle() { if playing { pause() } else { audio.play(); playing = true } }
    func pause() { audio.pause(); playing = false }
    func close() {
        pause()
        if let observer { audio.removeTimeObserver(observer) }
        observer = nil
        audio.replaceCurrentItem(with: nil)
    }
}

/// Écouter et marquer l'instant précis où commence un hizb.
private struct InstantView: View {
    @EnvironmentObject var library: Library
    @EnvironmentObject var player: Player
    @Environment(\.theme) private var theme
    @Environment(\.dismiss) private var dismiss
    @StateObject private var listener = Listener()
    @FocusState private var typing: Bool
    @State private var text = ""
    @State private var estimated = false
    @State private var saving = false
    @State private var failure: String?
    let id: String
    let hizb: Int

    var body: some View {
        ScrollView {
            if let p = library.passage(id) {
                VStack(spacing: 14) {
                    SheetTitle(text: "بداية الحزب \(hizb)")
                    Text(Quran.shared.hizb(hizb).open).font(.hafs(26)).foregroundStyle(theme.gold).multilineTextAlignment(.center)
                    let place = Quran.place(Quran.bounds(hizb).lowerBound)
                    Text("\(Quran.shared.surahs[place.surah - 1].ar)، الآية \(place.ayah)").foregroundStyle(theme.mut)
                    Text(clock(listener.time)).font(.ui(46, bold: true)).monospacedDigit()
                    Text(estimated ? "هذا تقدير فقط. استمع وصحّح حتى تصل إلى أول كلمة." : "قف قبل أول كلمة من الحزب مباشرة.")
                        .foregroundStyle(theme.mut).multilineTextAlignment(.center)
                    controls(p).environment(\.layoutDirection, .leftToRight)
                    HStack(spacing: 8) {
                        TextField("أو اكتب اللحظة، مثال 1:05:30", text: $text)
                            .keyboardType(.numbersAndPunctuation).focused($typing).onSubmit(go)
                            .padding(.horizontal, 14).frame(minHeight: 50)
                            .background(theme.surf, in: RoundedRectangle(cornerRadius: 14))
                            .accessibilityIdentifier("lahza")
                        Button("انتقال", action: go).font(.ui(15, bold: true)).foregroundStyle(theme.gold)
                            .frame(minWidth: 64, minHeight: 50).disabled(text.isEmpty)
                    }
                    if let failure { Text(failure).foregroundStyle(theme.red).multilineTextAlignment(.center) }
                    WideButton(title: "الحزب \(hizb) يبدأ هنا", disabled: saving) { save(listener.time) }
                    if p.cuts?[hizb] != nil {
                        Button("إزالة هذه اللحظة") { save(nil) }.foregroundStyle(theme.red).frame(minHeight: 44)
                    }
                }
                .buttonStyle(Press(scale: 0.97))
                .padding(20)
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(theme.bg.ignoresSafeArea())
        .onAppear(perform: start)
        .onDisappear { listener.close() }
    }

    private func controls(_ p: Passage) -> some View {
        VStack(spacing: 6) {
            Slider(value: Binding(get: { listener.time }, set: { listener.seek($0) }), in: 0...max(p.end, 1))
                .accessibilityLabel("الموضع في المقطع")
            HStack(spacing: 0) {
                jump(-10); jump(-1)
                Button { listener.toggle() } label: {
                    Image(systemName: listener.playing ? "pause.fill" : "play.fill").font(.title)
                        .foregroundStyle(theme.onb).frame(width: 70, height: 70).background(theme.button, in: Circle())
                }
                .accessibilityLabel(listener.playing ? "إيقاف مؤقت" : "تشغيل")
                .frame(maxWidth: .infinity)
                jump(1); jump(10)
            }
        }
    }

    private func jump(_ s: Int) -> some View {
        Button { listener.seek(listener.time + Double(s)) } label: {
            Text(verbatim: s > 0 ? "+\(s)" : "−\(-s)").font(.ui(18, bold: true)).frame(maxWidth: .infinity, minHeight: 56).contentShape(Rectangle())
        }
        .accessibilityLabel(s > 0 ? "تقديم \(s) ثانية" : "رجوع \(-s) ثانية")
    }

    private func start() {
        guard let p = library.passage(id) else { return }
        if player.isPlaying { player.pause() }
        let known = p.cuts?[hizb]
        estimated = known == nil
        // Estimation à partir du rythme de la récitation par défaut : elle ouvre près du bon endroit.
        let guess = p.start + (p.end - p.start) * Continuous.share(of: Quran.bounds(hizb).lowerBound, from: p.from, to: p.to)
        listener.load(library.url(of: p), at: known ?? guess, limit: p.end)
    }

    private func go() {
        typing = false
        guard let t = seconds(text) else { failure = "اكتب اللحظة هكذا: 1:05:30 أو 65:30"; return }
        failure = nil
        listener.seek(t)
    }

    private func save(_ time: Double?) {
        saving = true
        failure = nil
        listener.pause()
        Task {
            do {
                try await library.setCut(id, hizb: hizb, at: time)
                dismiss()
            } catch { failure = error.localizedDescription }
            saving = false
        }
    }
}

/// « 1:05:30 », « 65:30 » ou « 3930 » en secondes. Accepte aussi les chiffres arabes.
func seconds(_ text: String) -> Double? {
    var latin = ""
    for c in text.trimmingCharacters(in: .whitespaces) {
        if let n = c.wholeNumberValue, n < 10 { latin += String(n) } else { latin.append(c) }
    }
    let parts = latin.split(separator: ":", omittingEmptySubsequences: false)
    guard (1...3).contains(parts.count) else { return nil }
    var total = 0
    for part in parts {
        guard let n = Int(part), (0..<100_000).contains(n) else { return nil }
        total = total * 60 + n
    }
    return Double(total)
}
