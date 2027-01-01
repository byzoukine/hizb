import AVFoundation
import MediaPlayer
import SwiftUI
import WidgetKit

/// Un morceau de la lecture : la récitation choisie, ou un passage ajouté.
struct Piece: Codable, Equatable {
    var passage: String?
    var from: Int
    var to: Int
}

/// Place dans la tournée. Commune à toutes les récitations.
struct Tour: Codable {
    var hizb = 1
    var time = 0.0
    /// Verset en cours, pour retrouver sa place si la récitation change.
    var verse = 1
    var plan: [Piece] = []
    var done: Set<Int> = []
    /// Les hizbs appris : les seuls qui passent dans la tournée.
    var scope: Set<Int> = Set(1...60)
    var rounds = 0
    var recitation = ""

    var doneCount: Int { done.intersection(scope).count }
    func next(after h: Int) -> Int? {
        (1...60).map { (h - 1 + $0) % 60 + 1 }.first { scope.contains($0) && !done.contains($0) }
    }
}

/// Un morceau placé sur la barre de lecture.
struct Span { let piece: Piece; let start: Double; let length: Double }

/// Le hizb suivant, assemblé à l'avance pour enchaîner sans attendre.
private struct Prepared {
    let hizb: Int
    let first: Int?
    /// Clé du morceau, quand il vient d'une playlist.
    var track: String?
    let recitation: String
    let passages: [Passage]
    /// Réglages du tirage au moment de l'assemblage.
    let draw: [Bool]
    let item: AVPlayerItem
    let spans: [Span]
    let marks: [Double]?
}

/// La file d'une playlist : ses morceaux, et l'ordre dans lequel ils passent.
struct Queue: Equatable {
    let list: Playlist
    let keys: [String]
    var order: [Int]
    /// Place dans `order`.
    var at: Int
    var current: String { keys[order[at]] }
}

@MainActor
final class Player: NSObject, ObservableObject {
    @Published private(set) var tour: Tour
    @Published private(set) var hizb: Int?
    @Published private(set) var inTour = true
    @Published private(set) var isPlaying = false
    @Published private(set) var time = 0.0
    @Published private(set) var duration = 0.0
    @Published var repeats = false
    @Published private(set) var stats: Stats
    @Published private(set) var spans: [Span] = []
    /// Playlist en cours. Rien : khatma ou écoute libre.
    @Published private(set) var queue: Queue?
    @Published private(set) var track: Track?
    /// Sens du dernier passage à un autre hizb ou morceau : 1 en avant, −1 en arrière. Pour l'animation.
    @Published private(set) var heading = 1
    /// Le son se prépare ou se télécharge avant de partir.
    @Published private(set) var loadingKey: String?
    /// La lecture en ligne attend la suite du son.
    @Published private(set) var buffering = false
    var isLoading: Bool { loadingKey != nil || buffering }
    @Published private(set) var shuffles = UserDefaults.standard.bool(forKey: "listShuffle")
    @Published var loop = Loop(rawValue: UserDefaults.standard.integer(forKey: "listLoop")) ?? .off {
        didSet { UserDefaults.standard.set(loop.rawValue, forKey: "listLoop"); forgetPrepared() }
    }
    /// Passer seul au morceau suivant de la playlist.
    @Published var continues = UserDefaults.standard.object(forKey: "listContinues") as? Bool ?? true {
        didSet { UserDefaults.standard.set(continues, forKey: "listContinues"); forgetPrepared() }
    }
    enum Loop: Int { case off, all, one }

    let library: Library
    /// Remplacé quand iOS redémarre son service audio : l'ancien lecteur ne marche alors plus jamais.
    private var audio = AVPlayer()
    /// Le lecteur vient d'être remplacé : le son est à rouvrir avant de reprendre.
    private var stale = false
    private var lastRevival = Date.distantPast
    private var marks: [Double]?
    private var loading: Task<Void, Never>?
    private var preparing: Task<Void, Never>?
    private var prepared: Prepared?
    private var ticker: Timer?
    private var lastSave = Date.distantPast
    private var lastStats = Date.distantPast
    private var resumeAfterCall = false
    /// Entre deux hizbs : la position affichée ne doit plus être enregistrée.
    private var switching = false
    /// Sourate affichée sur l'écran verrouillé.
    private var shownSurah = 0

    init(library: Library) {
        self.library = library
        tour = UserDefaults.standard.data(forKey: "tour")
            .flatMap { try? JSONDecoder().decode(Tour.self, from: $0) } ?? Tour()
        stats = UserDefaults.standard.data(forKey: "stats")
            .flatMap { try? JSONDecoder().decode(Stats.self, from: $0) } ?? Stats()
        super.init()
        if stats.oldRounds < 0 { stats.oldRounds = tour.rounds }
        audio.automaticallyWaitsToMinimizeStalling = false
        setUpRemote()
        observeAudio()
        IntentBridge.toggle = { [weak self] in
            guard let self else { return }
            if isPlaying { pause() } else if hizb != nil && inTour { play() } else { resumeTour() }
        }
        IntentBridge.playing = { [weak self] in self?.isPlaying ?? false }
        publishWidget()
    }

    // MARK: Widget

    private var shownOnWidget: WidgetState?
    /// Envoie au widget le hizb, la sourate, la progression et l'état de lecture, s'ils ont changé.
    func publishWidget() {
        let v = hizb != nil && inTour ? verse(at: time) : tour.verse
        let state = WidgetState(hizb: hizb != nil && inTour ? hizb! : tour.hizb,
                                surah: Quran.place(v).surah,
                                done: tour.doneCount, total: tour.scope.count, playing: isPlaying,
                                theme: UserDefaults.standard.integer(forKey: "theme"))
        guard state != shownOnWidget else { return }
        shownOnWidget = state
        state.save()
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetState.kind)
    }

    private var samePlan: Bool {
        tour.recitation == library.selectedID && !tour.plan.isEmpty
            && tour.plan.allSatisfy { $0.passage == nil || library.passage($0.passage!)?.slice($0.from, $0.to) != nil }
    }
    /// Texte du bouton de reprise.
    var resumeTitle: String {
        if samePlan && tour.time > 0 { return "متابعة من \(clock(tour.time))" }
        if tour.verse > Quran.bounds(tour.hizb).lowerBound && Quran.bounds(tour.hizb).contains(tour.verse) {
            return "متابعة من الآية \(Quran.place(tour.verse).ayah)"
        }
        return "ابدأ الحزب \(tour.hizb)"
    }
    /// Passage ajouté en cours de lecture, s'il y en a un.
    var currentPassage: Passage? {
        spans.last { $0.start <= time + 0.05 }?.piece.passage.flatMap { library.passage($0) }
    }

    // MARK: Composition

    private var drawSettings: [Bool] { [library.baseDraw, library.qatamiDraw] }

    /// Refait le tirage du hizb en cours, sans perdre sa place : la lecture continue au même verset, avec une autre voix.
    /// Le verset vaut mieux que la minute : rien n'est sauté ni répété, même si les récitations n'ont pas la même vitesse.
    func redraw() {
        guard queue == nil, let n = hizb, loadingKey == nil else { return }
        let v = verse(at: time), low = Quran.bounds(n).lowerBound, begins = spans.first?.piece.from ?? low
        let voice = spans.last { $0.start <= time + 0.05 }?.piece.passage, hasFile = library.files[n] != nil
        for _ in 0..<60 {
            let plan = makePlan(n, from: begins > low ? begins : nil)
            guard let piece = plan.first(where: { $0.from <= v && v <= $0.to }), piece.passage != voice else { continue }
            guard hasFile || !plan.contains(where: { $0.passage == nil }) else { continue }
            open(n, verse: v, plan: plan, inTour: inTour, near: true)
            return
        }
        library.message = "لا توجد تلاوة أخرى لهذه الآيات. فعّل مجموعات أكثر من صفحة تعديل."
    }

    /// Suite des morceaux d'un hizb. À chaque passage possible, tirage au sort entre les récitations et les enregistrements.
    /// `auto` : enchaînement sans l'utilisateur ; on évite alors la récitation si elle n'est pas téléchargée.
    func makePlan(_ hizb: Int, from first: Int? = nil, auto: Bool = false) -> [Piece] {
        let range = Quran.bounds(hizb), hasFile = library.files[hizb] != nil
        let qatami = library.qatamiDraw ? Qatami.shared.parts[hizb - 1].filter { library.canPlayQatami($0.id) } : []
        let allQatami = qatami.count == Qatami.shared.parts[hizb - 1].count
        // Sans fichier, les repères viendront avec le téléchargement.
        var cuttable = library.marks(hizb) != nil || (!hasFile && library.selected.id == Library.builtIn.id)
        var base = library.baseDraw && !(auto && !hasFile && allQatami && !qatami.isEmpty)
        if !cuttable && allQatami && !qatami.isEmpty && (!base || Bool.random()) { cuttable = true; base = false }
        let mixes = cuttable
        var v = first ?? range.lowerBound, plan: [Piece] = []
        // Parties de morceaux qui commencent dans ce hizb, rangées par premier verset.
        // Sans repères de versets, seul un enregistrement du hizb entier peut remplacer la récitation.
        var starting: [Int: [Piece]] = [:]
        for p in library.candidates {
            for part in p.segments where range.contains(part.lowerBound) {
                guard mixes || (part.lowerBound == range.lowerBound && part.upperBound >= range.upperBound) else { continue }
                starting[part.lowerBound, default: []].append(Piece(passage: p.id, from: part.lowerBound, to: part.upperBound))
            }
        }
        // Une sourate garde la même récitation de fond, du début à la fin. Clé : premier verset de la partie.
        var voices: [Int: Bool] = [:]
        while v <= range.upperBound {
            let options = starting[v] ?? [], part = mixes ? qatami.first { $0.from <= v && v <= $0.to } : nil
            let grounds = (base ? 1 : 0) + (part != nil ? 1 : 0)
            let pick = Int.random(in: 0..<max(1, options.count + grounds))
            if pick < options.count {
                plan.append(options[pick])
                v = options[pick].to + 1
                continue
            }
            var id: String?
            if let part {
                let chosen = voices[part.from] ?? (!base || Bool.random())
                voices[part.from] = chosen
                if chosen { id = part.id }
            }
            if let last = plan.last, last.passage == id, last.to + 1 == v { plan[plan.count - 1].to = v } else { plan.append(Piece(passage: id, from: v, to: v)) }
            v += 1
        }
        return plan
    }

    /// Réunit les morceaux en une seule bande, sans coupure entre eux.
    /// `strict` : le morceau demandé, ou rien (playlist).
    private func compose(_ wanted: [Piece], hizb: Int, file: URL?, marks: [Double]?, strict: Bool = false) async throws -> (AVPlayerItem, [Span]) {
        // Tilawat à récupérer d'abord ; sans réseau, la récitation les remplace.
        var plan: [Piece] = [], file = file, marks = marks
        let ready = await library.ensure(wanted)
        try Task.checkCancellation()
        if strict && ready.map(\.passage) != wanted.map(\.passage) { throw AppError("تحقق من الاتصال، ثم حاول مرة أخرى.") }
        for piece in ready {
            if piece.passage == nil, let last = plan.last, last.passage == nil, last.to + 1 == piece.from { plan[plan.count - 1].to = piece.to }
            else { plan.append(piece) }
        }
        // Une tilawa n'est pas venue et le hizb n'est pas sur l'iPhone : la récitation se télécharge au lieu d'échouer.
        if file == nil, !strict, plan.contains(where: { $0.passage == nil }) {
            file = await library.obtain(hizb)
            try Task.checkCancellation()
            marks = library.marks(hizb)
        }
        let mix = AVMutableComposition(), precise = [AVURLAssetPreferPreciseDurationAndTimingKey: true]
        let scale: CMTimeScale = 44_100, range = Quran.bounds(hizb)
        var at = CMTime.zero, spans: [Span] = []
        var tracks: [AVMutableCompositionTrack] = []
        // Une piste ne retient pas son fichier : sans ces références, l'insertion échoue.
        var assets: [AVURLAsset] = []
        let used = plan.compactMap { $0.passage.flatMap { library.passage($0) } }
        // Les volumes ne peuvent que baisser : si un passage est trop faible, c'est la récitation qui descend un peu.
        var baseVolume = 1.0, level: Double?
        if !used.isEmpty { if let file { level = await library.baseLevel(file) } else { level = -14.7 } }
        if plan.contains(where: { $0.passage == nil }), let level, let weakest = used.map(\.level).min() { baseVolume = min(1, max(0.5, pow(10, (weakest - level) / 20))) }
        var baseTrack: AVMutableCompositionTrack?, base: (track: AVAssetTrack, length: CMTime)?
        for piece in plan {
            let source: AVAssetTrack, part: CMTimeRange, target: AVMutableCompositionTrack?
            if let id = piece.passage, let p = library.passage(id), let slice = p.slice(piece.from, piece.to) {
                let asset = AVURLAsset(url: library.url(of: p), options: precise)
                assets.append(asset)
                guard let t = try await asset.loadTracks(withMediaType: .audio).first else {
                    throw AppError("تعذرت قراءة المقطع \(p.name).")
                }
                source = t
                let all = try await t.load(.timeRange)
                part = CMTimeRange(start: CMTime(seconds: slice.start, preferredTimescale: scale),
                                   end: CMTime(seconds: slice.end, preferredTimescale: scale)).intersection(all)
                // Une piste à part : le format peut différer de celui de la récitation.
                target = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
            } else {
                if base == nil {
                    guard let file else { throw AppError("تحقق من الاتصال، ثم حاول مرة أخرى.") }
                    let asset = AVURLAsset(url: file, options: precise)
                    assets.append(asset)
                    guard let t = try await asset.loadTracks(withMediaType: .audio).first else {
                        throw AppError("تعذرت قراءة الحزب \(hizb).")
                    }
                    base = (t, try await t.load(.timeRange).duration)
                    baseTrack = mix.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid)
                }
                source = base!.track
                target = baseTrack
                let i = piece.from - range.lowerBound, j = piece.to - range.lowerBound + 1
                let start = marks.map { CMTime(seconds: $0[i], preferredTimescale: scale) } ?? .zero
                let end = marks.flatMap { j < $0.count ? CMTime(seconds: $0[j], preferredTimescale: scale) : nil } ?? base!.length
                part = CMTimeRange(start: start, end: CMTimeMinimum(end, base!.length))
            }
            guard let target else { throw AppError("تعذر تجهيز الصوت.") }
            try withExtendedLifetime(assets) { try target.insertTimeRange(part, of: source, at: at) }
            tracks.append(target)
            spans.append(Span(piece: piece, start: at.seconds, length: part.duration.seconds))
            at = CMTimeAdd(at, part.duration)
        }
        let item = AVPlayerItem(asset: mix)
        if spans.count > 1 || !used.isEmpty { item.audioMix = blend(spans, tracks, baseVolume: baseVolume, level: level) }
        return (item, spans)
    }

    /// Volume de chaque morceau, et un fondu très court à chaque changement.
    private func blend(_ spans: [Span], _ tracks: [AVMutableCompositionTrack], baseVolume: Double, level: Double?) -> AVAudioMix {
        var settings: [CMPersistentTrackID: AVMutableAudioMixInputParameters] = [:]
        for (i, span) in spans.enumerated() {
            let track = tracks[i]
            let input = settings[track.trackID] ?? AVMutableAudioMixInputParameters(track: track)
            settings[track.trackID] = input
            var volume = baseVolume
            if let id = span.piece.passage, let p = library.passage(id), let level {
                volume = min(1, baseVolume * pow(10, (level - p.level) / 20))
            }
            let v = Float(volume), fade = min(0.08, span.length / 4)
            func range(_ from: Double) -> CMTimeRange {
                CMTimeRange(start: CMTime(seconds: from, preferredTimescale: 44_100), duration: CMTime(seconds: fade, preferredTimescale: 44_100))
            }
            if i == 0 { input.setVolume(v, at: .zero) }
            else { input.setVolumeRamp(fromStartVolume: 0, toEndVolume: v, timeRange: range(span.start)) }
            if i < spans.count - 1 {
                input.setVolumeRamp(fromStartVolume: v, toEndVolume: 0, timeRange: range(span.start + span.length - fade))
            }
        }
        let result = AVMutableAudioMix()
        result.inputParameters = Array(settings.values)
        return result
    }

    // MARK: Lecture

    func resumeTour() {
        if samePlan { open(tour.hizb, at: tour.time, plan: tour.plan, inTour: true) }
        else { open(tour.hizb, verse: tour.verse, inTour: true) }
    }

    /// Ouvre un hizb : à la minute `at`, ou au verset `verse`. `first` fait commencer la bande plus loin dans le hizb.
    /// `auto` : suite du hizb précédent, sans rien télécharger de la récitation.
    func open(_ n: Int, at start: Double = 0, verse: Int? = nil, first: Int? = nil, plan: [Piece]? = nil, inTour tourMode: Bool, auto: Bool = false, near: Bool = false) {
        savePosition(force: true)
        if let old = hizb, old != n { heading = (n - old + 60) % 60 <= 30 ? 1 : -1 }
        let fresh = plan == nil && verse == nil && start == 0
        let ready = prepared.flatMap { p in
            fresh && p.track == nil && p.hizb == n && p.first == first && p.recitation == library.selectedID && p.passages == library.candidates
                && p.draw == drawSettings ? p : nil
        }
        let pieces = plan ?? makePlan(n, from: first, auto: auto), file = library.files[n]
        if ready == nil && file == nil && pieces.contains(where: { $0.passage == nil }) {
            if auto {
                library.message = "الحزب \(n) غير منزّل على هاتفك بعد."
                close()
            } else if library.selected.remote == nil {
                library.message = "الحزب \(n) غير موجود في هذه التلاوة."
            } else if library.downloading != nil {
                library.message = "انتظر حتى ينتهي التنزيل الجاري."
            } else {
                library.download(n) { [weak self] in
                    self?.open(n, at: start, verse: verse, first: first, plan: plan, inTour: tourMode, near: near)
                }
            }
            return
        }
        forgetPrepared()
        let marks = ready?.marks ?? library.marks(n)
        load("hizb-\(n)", hizb: n, marks: marks, ready: ready.map { ($0.item, $0.spans) }) { [self] in
            try await compose(pieces, hizb: n, file: file, marks: marks)
        } then: { [self] in
            queue = nil
            track = nil
            inTour = tourMode
            return verse.map { near ? place(of: $0, in: n) : position(of: $0, in: n) } ?? start
        }
    }

    /// Assemble le son puis le lance. `then` installe le mode de lecture et donne l'instant de départ.
    private func load(_ key: String, hizb n: Int, marks: [Double]?, ready: (AVPlayerItem, [Span])?, streams: Bool = false,
                      build: @escaping () async throws -> (AVPlayerItem, [Span]), then: @escaping () -> Double) {
        loading?.cancel()
        loadingKey = ready == nil ? key : nil
        // Garde l'app éveillée entre deux morceaux quand l'écran est verrouillé.
        let awake = UIApplication.shared.beginBackgroundTask()
        loading = Task {
            defer {
                UIApplication.shared.endBackgroundTask(awake)
                if !Task.isCancelled { loadingKey = nil }
            }
            do {
                let built: (AVPlayerItem, [Span])
                if let ready { built = ready } else { built = try await build() }
                let (item, spans) = built
                try Task.checkCancellation()
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                savePosition(force: true)
                // Plus rien de l'ancienne lecture ne doit être enregistré à partir d'ici.
                switching = true
                self.spans = spans
                self.marks = marks ?? library.marks(n)
                duration = spans.last.map { $0.start + $0.length } ?? 0
                hizb = n
                var target = then()
                if target >= duration - 1 { target = 0 }
                if audio.status == .failed { audio = AVPlayer() }
                stale = false
                audio.automaticallyWaitsToMinimizeStalling = streams
                audio.replaceCurrentItem(with: item)
                if target > 0 { await audio.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
                time = target
                switching = false
                play()
                savePosition(force: true)
            } catch is CancellationError {
            } catch {
                guard !Task.isCancelled else { return }
                if switching { close() }
                Journal.note("lancement \(key)", error)
                library.message = "تعذر التشغيل. " + error.localizedDescription
            }
        }
    }

    // MARK: Playlists

    /// Lance une playlist à partir d'un morceau. Sans morceau : le premier, ou un au hasard si le mélange est activé.
    func play(_ list: Playlist, keys: [String], start: String? = nil) {
        guard !keys.isEmpty else { return }
        let i = start.flatMap { keys.firstIndex(of: $0) } ?? (shuffles ? Int.random(in: keys.indices) : 0)
        openTrack(Queue(list: list, keys: keys, order: Self.order(keys.count, from: i, shuffled: shuffles), at: shuffles ? 0 : i), auto: false)
    }
    private static func order(_ n: Int, from i: Int, shuffled: Bool) -> [Int] {
        shuffled ? [i] + (0..<n).filter { $0 != i }.shuffled() : Array(0..<n)
    }
    func toggleShuffle() {
        shuffles.toggle()
        UserDefaults.standard.set(shuffles, forKey: "listShuffle")
        forgetPrepared()
        guard var q = queue else { return }
        let i = q.order[q.at]
        q.order = Self.order(q.keys.count, from: i, shuffled: shuffles)
        q.at = shuffles ? 0 : i
        queue = q
    }

    func nextLoop() { loop = loop == .off ? .all : loop == .all ? .one : .off }

    /// Morceau suivant ou précédent qu'on peut lire maintenant. `ended` : la fin du morceau, et non un appui.
    private func neighbor(_ q: Queue, _ delta: Int, ended: Bool) -> Queue? {
        var next = q
        if ended && loop == .one { return next }
        for _ in q.keys.indices {
            next.at += delta
            if !next.order.indices.contains(next.at) {
                guard loop == .all || !ended else { return nil }
                next.at = delta > 0 ? 0 : next.order.count - 1
            }
            if let t = library.track(next.current), library.playable(t) { return next }
        }
        return nil
    }

    private func openTrack(_ q: Queue, auto: Bool, at start: Double = 0) {
        guard let t = library.track(q.current) else { library.message = "هذا المقطع لم يعد موجودًا."; if auto { close() }; return }
        savePosition(force: true)
        let ready = prepared.flatMap { $0.track == t.id && $0.recitation == library.selectedID ? $0 : nil }
        let n = t.hizb, file = library.files[n]
        if ready == nil && file == nil && t.pieces.contains(where: { $0.passage == nil }) {
            guard library.selected.remote != nil else { library.message = "الحزب \(n) غير موجود في هذه التلاوة."; if auto { close() }; return }
            guard library.downloading == nil else {
                library.message = "انتظر حتى ينتهي التنزيل الجاري."
                if auto { close() }
                return
            }
            loading?.cancel()
            loadingKey = t.id
            library.download(n) { [weak self] in
                guard let self, self.loadingKey == t.id else { return }
                self.openTrack(q, auto: auto, at: start)
            } failed: { [weak self] in
                guard let self, self.loadingKey == t.id else { return }
                self.loadingKey = nil
                if auto { self.close() }
            }
            return
        }
        forgetPrepared()
        let marks = ready?.marks ?? library.marks(n)
        load(t.id, hizb: n, marks: marks, ready: ready.map { ($0.item, $0.spans) }, streams: t.stream != nil) { [self] in
            try await build(t, file: file, marks: marks)
        } then: { [self] in
            queue = q
            track = t
            inTour = false
            return start
        }
    }

    private func build(_ t: Track, file: URL?, marks: [Double]?) async throws -> (AVPlayerItem, [Span]) {
        guard let id = t.stream, let p = library.passage(id) else {
            return try await compose(t.pieces, hizb: t.hizb, file: file, marks: marks, strict: true)
        }
        guard library.online else { throw AppError("لا يوجد اتصال بالإنترنت.") }
        // Sourate entière lue en ligne, sans attendre son téléchargement.
        let item = AVPlayerItem(asset: AVURLAsset(url: library.url(of: p), options: [AVURLAssetPreferPreciseDurationAndTimingKey: true]))
        item.preferredForwardBufferDuration = 60
        return (item, [Span(piece: t.pieces[0], start: 0, length: p.end)])
    }

    /// Clé du morceau entendu maintenant, pour le bouton cœur.
    var currentKey: String? {
        if let track { return track.id }
        guard hizb != nil else { return nil }
        return spans.last { $0.start <= time + 0.05 }.map { library.key(for: $0.piece) }
    }
    var liked: Bool { currentKey.map(library.isFavorite) ?? false }
    func toggleLike() { if let k = currentKey { library.toggleFavorite(k) } }

    /// Instant de chaque verset d'un passage, s'il est connu : (repères, premier verset du passage).
    private func verses(_ span: Span) -> (marks: [Double], from: Int)? {
        guard let p = span.piece.passage.flatMap({ library.passage($0) }), let m = p.marks else { return nil }
        return (m, p.from)
    }

    private func position(of verse: Int, in hizb: Int) -> Double {
        guard let span = spans.first(where: { $0.piece.from <= verse && verse <= $0.piece.to }) else { return 0 }
        if let (m, low) = verses(span) { return span.start + m[verse - low] - m[span.piece.from - low] }
        guard span.piece.passage == nil, let marks else { return span.start }
        let low = Quran.bounds(hizb).lowerBound
        return span.start + marks[verse - low] - marks[span.piece.from - low]
    }

    /// Comme `position`, mais estime l'endroit dans un morceau dont les versets ne sont pas repérés.
    private func place(of verse: Int, in hizb: Int) -> Double {
        guard let span = spans.first(where: { $0.piece.from <= verse && verse <= $0.piece.to }), span.piece.passage != nil, verses(span) == nil
        else { return position(of: verse, in: hizb) }
        let share = Continuous.share(of: verse, from: span.piece.from, to: span.piece.to)
        return share == 0 ? span.start : span.start + max(0, share * span.length - 2)
    }

    /// Verset entendu à cet instant, pour l'affichage. Exact dans la récitation par défaut, estimé dans un morceau ajouté.
    func verse(at t: Double) -> Int {
        guard let hizb else { return tour.verse }
        guard let span = spans.last(where: { $0.start <= t + 0.05 }) else { return Quran.bounds(hizb).lowerBound }
        if span.piece.passage == nil, let marks {
            let low = Quran.bounds(hizb).lowerBound, inside = t + 0.05 - span.start + marks[span.piece.from - low]
            return min(span.piece.to, low + (marks.lastIndex { $0 <= inside } ?? 0))
        }
        if let (m, low) = verses(span) {
            let inside = t + 0.05 - span.start + m[span.piece.from - low]
            return min(span.piece.to, low + (m.lastIndex { $0 <= inside } ?? 0))
        }
        return Continuous.verse(at: (t - span.start) / max(span.length, 1), from: span.piece.from, to: span.piece.to)
    }
    func surah(at t: Double) -> Surah { Quran.shared.surahs[Quran.place(verse(at: t)).surah - 1] }
    /// Sourate en cours : elle change pendant le hizb.
    var surah: Surah { surah(at: time) }
    /// Sourate où la tournée va reprendre.
    var tourSurah: Surah {
        let inside = Quran.bounds(tour.hizb).contains(tour.verse)
        return inside ? Quran.shared.surahs[Quran.place(tour.verse).surah - 1] : Quran.shared.firstSurah(tour.hizb)
    }

    private func verseNow(_ hizb: Int) -> Int {
        let low = Quran.bounds(hizb).lowerBound
        guard let span = spans.last(where: { $0.start <= time }) else { return low }
        if verses(span) != nil { return verse(at: time) }
        guard span.piece.passage == nil, let marks else { return span.piece.from }
        let inside = time - span.start + marks[span.piece.from - low]
        return min(span.piece.to, low + (marks.lastIndex { $0 <= inside } ?? 0))
    }

    func play() {
        guard hizb != nil else { return }
        if stale { reopen(); return }
        try? AVAudioSession.sharedInstance().setActive(true)
        audio.play()
        isPlaying = true
        startTicker()
        updateNowPlaying()
        publishWidget()
    }

    func pause() {
        audio.pause()
        isPlaying = false
        ticker?.invalidate()
        persistStats()
        savePosition(force: true)
        updateNowPlaying()
        publishWidget()
    }

    func toggle() { if isPlaying { pause() } else { play() } }

    /// Un lecteur neuf, comme après un redémarrage de l'app. Le même son se rouvre au même endroit à la prochaine lecture.
    private func renew() {
        audio.replaceCurrentItem(with: nil)
        audio = AVPlayer()
        audio.automaticallyWaitsToMinimizeStalling = false
        stale = hizb != nil
        forgetPrepared()
    }
    private func reopen() {
        guard let n = hizb else { return }
        let t = time
        if let q = queue { openTrack(q, auto: false, at: t) } else { open(n, at: t, plan: spans.map(\.piece), inTour: inTour) }
    }

    /// iOS a redémarré son service audio. Avant la 1.9, toute lecture échouait ensuite jusqu'à la fermeture de l'app.
    func servicesReset() {
        Journal.note("service audio redémarré par iOS")
        let on = isPlaying
        if on { pause() }
        renew()
        if on { lastRevival = Date(); reopen() }
    }

    /// Le son ouvert ne marche plus : un seul nouvel essai avec un lecteur neuf, puis le message qui dit la bonne cause.
    func failed(_ error: Error?) {
        Journal.note("lecture interrompue, en ligne \(library.online)", error)
        pause()
        renew()
        if Date().timeIntervalSince(lastRevival) > 30 { lastRevival = Date(); reopen(); return }
        library.message = Journal.network(error) || !library.online ? "تعذر التشغيل. تحقق من الاتصال، ثم حاول مرة أخرى."
            : "تعذر التشغيل بسبب عطل في الصوت. حاول مرة أخرى."
    }

    func seek(to t: Double) {
        guard hizb != nil else { return }
        time = min(max(0, t), max(0, duration - 0.5))
        audio.seek(to: CMTime(seconds: time, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        savePosition(force: true)
        updateNowPlaying()
    }

    func skip(_ seconds: Double) { seek(to: time + seconds) }

    /// Dans la tournée, on ne passe que par les hizbs appris.
    func step(_ delta: Int) {
        heading = delta
        if let q = queue {
            // Comme partout : « précédent » reprend d'abord le début du morceau.
            if delta < 0 && time > 5 { seek(to: 0) } else if let next = neighbor(q, delta, ended: false) { openTrack(next, auto: false) }
            return
        }
        guard var n = hizb else { return }
        repeat { n = (n - 1 + delta + 60) % 60 + 1 } while inTour && !tour.scope.contains(n)
        open(n, inTour: inTour)
    }

    /// L'écoute libre devient la tournée, à partir d'ici.
    func continueTourHere() {
        if let hizb { tour.scope.insert(hizb) }
        inTour = true
        savePosition(force: true)
    }

    /// Choisit les hizbs appris. La tournée se déplace si le hizb en cours n'en fait plus partie.
    func setScope(_ scope: Set<Int>) {
        guard !scope.isEmpty else { return }
        savePosition(force: true)
        tour.scope = scope
        if !scope.contains(tour.hizb) {
            if hizb == tour.hizb { inTour = false }
            moveTour(to: tour.next(after: tour.hizb) ?? scope.min()!)
        }
        persistTour()
    }

    private func moveTour(to n: Int, verse: Int? = nil) {
        tour.hizb = n
        tour.time = 0
        tour.plan = []
        tour.verse = verse ?? Quran.bounds(n).lowerBound
    }

    /// À appeler quand on change de récitation ou qu'on supprime l'audio.
    func stop() {
        loading?.cancel()
        pause()
        close()
    }

    private func close() {
        forgetPrepared()
        ticker?.invalidate()
        audio.replaceCurrentItem(with: nil)
        isPlaying = false
        switching = false
        stale = false
        hizb = nil
        queue = nil
        track = nil
        loadingKey = nil
        buffering = false
        spans = []
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    /// Ce qui vient après le hizb en cours, et l'état de la tournée à ce moment-là.
    private func following(_ current: Int) -> (hizb: Int, first: Int?, tour: Tour) {
        var after = tour
        if repeats { return (current, nil, after) }
        // Un passage ajouté peut déborder sur les hizbs suivants : on reprend juste après lui.
        var next = current % 60 + 1, first: Int?, covered = [current]
        if let end = spans.last?.piece.to, end > Quran.bounds(current).upperBound, end < 6236 {
            next = Quran.hizb(of: end + 1)
            covered += Array((current + 1)..<max(next, current + 1))
            if end + 1 > Quran.bounds(next).lowerBound { first = end + 1 }
        }
        guard inTour else { return (next, first, after) }
        after.done.formUnion(covered)
        if after.next(after: current) == nil {
            after.rounds += 1
            after.done.subtract(after.scope)
            next = after.next(after: 60) ?? current
            first = nil
        } else if !after.scope.contains(next) || after.done.contains(next) {
            next = after.next(after: covered.last ?? current) ?? current
            first = nil
        }
        return (next, first, after)
    }

    private func prepareNext() {
        guard prepared == nil, preparing == nil, let current = hizb else { return }
        if let q = queue { prepareTrack(q); return }
        let (n, first, _) = following(current), file = library.files[n]
        let pieces = makePlan(n, from: first, auto: true)
        guard file != nil || !pieces.contains(where: { $0.passage == nil }) else { return }
        let draw = drawSettings, marks = library.marks(n)
        let recitation = library.selectedID, passages = library.candidates
        preparing = Task {
            if let (item, spans) = try? await compose(pieces, hizb: n, file: file, marks: marks), !Task.isCancelled {
                prepared = Prepared(hizb: n, first: first, recitation: recitation, passages: passages, draw: draw, item: item, spans: spans, marks: marks)
            }
        }
    }

    private func prepareTrack(_ q: Queue) {
        guard continues, let next = neighbor(q, 1, ended: true), let t = library.track(next.current), t.stream == nil else { return }
        let n = t.hizb, file = library.files[n]
        if file == nil && t.pieces.contains(where: { $0.passage == nil }) {
            // Le hizb suivant de la playlist se télécharge pendant la fin de celui-ci.
            if library.online && library.downloading == nil && library.selected.remote != nil { library.download(n) }
            return
        }
        let marks = library.marks(n), recitation = library.selectedID
        preparing = Task {
            if let (item, spans) = try? await build(t, file: file, marks: marks), !Task.isCancelled {
                prepared = Prepared(hizb: n, first: nil, track: t.id, recitation: recitation, passages: [], draw: [], item: item, spans: spans, marks: marks)
            }
        }
    }

    private func forgetPrepared() {
        preparing?.cancel()
        preparing = nil
        prepared = nil
    }

    private func finished() {
        guard let current = hizb else { return }
        heading = 1
        if let q = queue {
            if let t = track, t.from...t.to == Quran.bounds(t.hizb) { stats.heard(t.hizb) }
            persistStats()
            if continues || loop == .one, let next = neighbor(q, 1, ended: true) { switching = true; openTrack(next, auto: true) }
            else { pause(); seek(to: 0) }
            return
        }
        let tourMode = inTour, (next, first, after) = following(current)
        stats.heard(current)
        if tourMode && after.rounds > tour.rounds { stats.rounds.append(Stats.key(Date())) }
        persistStats()
        if tourMode && !repeats {
            tour = after
            moveTour(to: next, verse: first)
            persistTour()
        }
        // La place est déjà enregistrée : on ferme sans la réécrire.
        switching = true
        open(next, first: first, inTour: tourMode, auto: true)
    }

    // MARK: Temps d'écoute

    private func startTicker() {
        ticker?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        RunLoop.main.add(t, forMode: .common)
        ticker = t
    }

    private func tick() {
        guard isPlaying, !switching, hizb != nil else { return }
        if let item = audio.currentItem, item.status == .failed || audio.status == .failed {
            failed(item.error ?? audio.error)
            return
        }
        if track?.stream != nil {
            let waiting = audio.timeControlStatus == .waitingToPlayAtSpecifiedRate
            if waiting != buffering { buffering = waiting }
        } else if buffering { buffering = false }
        let position = audio.currentTime().seconds
        guard position.isFinite else { return }
        let heard = position - time
        // Les sauts (avance, retour) ne comptent pas comme de l'écoute.
        if heard > 0 && heard < 3 { stats.days[Stats.key(Date()), default: 0] += heard }
        time = position
        if surah.id != shownSurah { updateNowPlaying() }
        if Date().timeIntervalSince(lastStats) > 10 { persistStats() }
        savePosition(force: false)
        if duration - time < (library.online ? 120 : 45) { prepareNext() }
    }

    // MARK: Mémoire de la tournée

    func savePosition(force: Bool) {
        guard inTour, !switching, let hizb, force || Date().timeIntervalSince(lastSave) > 5 else { return }
        tour.hizb = hizb
        tour.time = time
        tour.verse = verseNow(hizb)
        tour.plan = spans.map(\.piece)
        tour.recitation = library.selectedID
        persistTour()
    }

    /// Remet les statistiques à zéro. La tournée, les hizbs appris et les morceaux ne changent pas.
    func resetStats() {
        stats = Stats()
        persistStats()
    }

    private func persistStats() {
        lastStats = Date()
        UserDefaults.standard.set(try? JSONEncoder().encode(stats), forKey: "stats")
    }

    private func persistTour() {
        lastSave = Date()
        UserDefaults.standard.set(try? JSONEncoder().encode(tour), forKey: "tour")
        publishWidget()
    }

    // MARK: Écran verrouillé, écouteurs, appels

    private func setUpRemote() {
        let c = MPRemoteCommandCenter.shared()
        func on(_ command: MPRemoteCommand, _ action: @escaping @MainActor (Player) -> Void) {
            command.addTarget { [weak self] _ in
                Task { @MainActor in if let self { action(self) } }
                return .success
            }
        }
        on(c.playCommand) { $0.play() }
        on(c.pauseCommand) { $0.pause() }
        on(c.togglePlayPauseCommand) { $0.toggle() }
        c.skipBackwardCommand.preferredIntervals = [15]
        c.skipForwardCommand.preferredIntervals = [15]
        on(c.skipBackwardCommand) { $0.skip(-15) }
        on(c.skipForwardCommand) { $0.skip(15) }
        on(c.nextTrackCommand) { $0.step(1) }
        on(c.previousTrackCommand) { $0.step(-1) }
        c.nextTrackCommand.isEnabled = false
        c.previousTrackCommand.isEnabled = false
        c.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let e = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let t = e.positionTime
            Task { @MainActor in self?.seek(to: t) }
            return .success
        }
    }

    private func observeAudio() {
        let nc = NotificationCenter.default
        nc.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let item = note.object as? AVPlayerItem
            Task { @MainActor in if let self, item != nil, item === self.audio.currentItem { self.finished() } }
        }
        nc.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.servicesReset() }
        }
        nc.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            Task { @MainActor in self?.interrupted(type: type, options: options) }
        }
        nc.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            // Écouteurs débranchés : on coupe au lieu de passer sur le haut-parleur.
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            Task { @MainActor in if let self, self.isPlaying { self.pause() } }
        }
    }

    private func interrupted(type: UInt?, options: UInt) {
        if type == AVAudioSession.InterruptionType.began.rawValue {
            resumeAfterCall = isPlaying
            if isPlaying { pause() }
        } else if type == AVAudioSession.InterruptionType.ended.rawValue {
            let wants = AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            if resumeAfterCall && wants { play() }
            resumeAfterCall = false
        }
    }

    /// Nom du cheikh entendu.
    private var voice: String {
        if let id = spans.last(where: { $0.start <= time + 0.05 })?.piece.passage, id.hasPrefix(Qatami.prefix) { return Qatami.name }
        return library.selected.name
    }

    private func updateNowPlaying() {
        guard let hizb else { return }
        // Playlist : morceau suivant et précédent ; khatma : sauts de 15 secondes.
        let c = MPRemoteCommandCenter.shared(), listed = queue != nil
        c.nextTrackCommand.isEnabled = listed
        c.previousTrackCommand.isEnabled = listed
        c.skipForwardCommand.isEnabled = !listed
        c.skipBackwardCommand.isEnabled = !listed
        let surah = self.surah
        shownSurah = surah.id
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track?.title ?? "الحزب \(hizb)، \(surah.ar)",
            MPMediaItemPropertyArtist: track?.detail ?? voice,
            MPMediaItemPropertyPlaybackDuration: duration,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: time,
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0,
        ]
        let renderer = ImageRenderer(content: CoverArt(hizb: hizb, surah: surah, theme: Theme.saved))
        renderer.scale = 2
        if let image = renderer.uiImage {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
