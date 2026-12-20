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
    let recitation: String
    let passages: [Passage]
    let item: AVPlayerItem
    let spans: [Span]
    let marks: [Double]?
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

    let library: Library
    private let audio = AVPlayer()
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
        publishWidget()
    }

    // MARK: Widget

    private var shownOnWidget: WidgetState?
    /// Envoie au widget le hizb, la sourate, la progression et l'état de lecture, s'ils ont changé.
    func publishWidget() {
        let v = hizb != nil && inTour ? verse(at: time) : tour.verse
        let state = WidgetState(hizb: hizb != nil && inTour ? hizb! : tour.hizb,
                                surah: Quran.shared.surahs[Quran.place(v).surah - 1].ar,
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

    /// Suite des morceaux d'un hizb. À chaque passage ajouté, tirage au sort entre la récitation et les enregistrements.
    func makePlan(_ hizb: Int, from first: Int? = nil) -> [Piece] {
        let range = Quran.bounds(hizb), cuttable = library.marks(hizb) != nil
        var v = first ?? range.lowerBound, plan: [Piece] = []
        // Parties de morceaux qui commencent dans ce hizb, rangées par premier verset.
        // Sans repères de versets, seul un enregistrement du hizb entier peut remplacer la récitation.
        var starting: [Int: [Piece]] = [:]
        for p in library.candidates {
            for part in p.segments where range.contains(part.lowerBound) {
                guard cuttable || (part.lowerBound == range.lowerBound && part.upperBound >= range.upperBound) else { continue }
                starting[part.lowerBound, default: []].append(Piece(passage: p.id, from: part.lowerBound, to: part.upperBound))
            }
        }
        while v <= range.upperBound {
            let options = starting[v] ?? []
            let pick = Int.random(in: 0...options.count)
            if pick < options.count {
                plan.append(options[pick])
                v = options[pick].to + 1
            } else {
                if let last = plan.last, last.passage == nil { plan[plan.count - 1].to = v } else { plan.append(Piece(passage: nil, from: v, to: v)) }
                v += 1
            }
        }
        return plan
    }

    /// Réunit les morceaux en une seule bande, sans coupure entre eux.
    private func compose(_ wanted: [Piece], hizb: Int, file: URL, marks: [Double]?) async throws -> (AVPlayerItem, [Span]) {
        // Tilawat à récupérer d'abord ; sans réseau, la récitation les remplace.
        var plan: [Piece] = []
        for piece in await library.ensure(wanted) {
            if piece.passage == nil, let last = plan.last, last.passage == nil, last.to + 1 == piece.from { plan[plan.count - 1].to = piece.to }
            else { plan.append(piece) }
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
        if !used.isEmpty { level = await library.baseLevel(file) }
        if let level, let weakest = used.map(\.level).min() { baseVolume = min(1, max(0.5, pow(10, (weakest - level) / 20))) }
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
    func open(_ n: Int, at start: Double = 0, verse: Int? = nil, first: Int? = nil, plan: [Piece]? = nil, inTour tourMode: Bool) {
        savePosition(force: true)
        guard let file = library.files[n] else {
            if library.selected.remote == nil {
                library.message = "الحزب \(n) غير موجود في هذه التلاوة."
            } else if library.downloading != nil {
                library.message = "انتظر حتى ينتهي التنزيل الجاري."
            } else {
                library.download(n) { [weak self] in
                    self?.open(n, at: start, verse: verse, first: first, plan: plan, inTour: tourMode)
                }
            }
            return
        }
        let fresh = plan == nil && verse == nil && start == 0
        let ready = prepared.flatMap { p in
            fresh && p.hizb == n && p.first == first && p.recitation == library.selectedID && p.passages == library.candidates ? p : nil
        }
        forgetPrepared()
        let pieces = plan ?? makePlan(n, from: first), marks = ready?.marks ?? library.marks(n)
        loading?.cancel()
        // Garde l'app éveillée entre deux hizbs quand l'écran est verrouillé.
        let awake = UIApplication.shared.beginBackgroundTask()
        loading = Task {
            defer { UIApplication.shared.endBackgroundTask(awake) }
            do {
                let built: (AVPlayerItem, [Span])
                if let ready { built = (ready.item, ready.spans) }
                else { built = try await compose(pieces, hizb: n, file: file, marks: marks) }
                let (item, spans) = built
                try Task.checkCancellation()
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
                try AVAudioSession.sharedInstance().setActive(true)
                self.spans = spans
                self.marks = marks
                duration = spans.last.map { $0.start + $0.length } ?? 0
                var target = verse.map { position(of: $0, in: n) } ?? start
                if target >= duration - 1 { target = 0 }
                audio.replaceCurrentItem(with: item)
                if target > 0 { await audio.seek(to: CMTime(seconds: target, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) }
                switching = false
                hizb = n
                inTour = tourMode
                time = target
                play()
                savePosition(force: true)
            } catch is CancellationError {
            } catch {
                if switching { close() }
                library.message = "تعذر التشغيل. " + error.localizedDescription
            }
        }
    }

    private func position(of verse: Int, in hizb: Int) -> Double {
        guard let span = spans.first(where: { $0.piece.from <= verse && verse <= $0.piece.to }) else { return 0 }
        guard span.piece.passage == nil, let marks else { return span.start }
        let low = Quran.bounds(hizb).lowerBound
        return span.start + marks[verse - low] - marks[span.piece.from - low]
    }

    /// Verset entendu à cet instant, pour l'affichage. Exact dans la récitation par défaut, estimé dans un morceau ajouté.
    func verse(at t: Double) -> Int {
        guard let hizb else { return tour.verse }
        guard let span = spans.last(where: { $0.start <= t + 0.05 }) else { return Quran.bounds(hizb).lowerBound }
        if span.piece.passage == nil, let marks {
            let low = Quran.bounds(hizb).lowerBound, inside = t + 0.05 - span.start + marks[span.piece.from - low]
            return min(span.piece.to, low + (marks.lastIndex { $0 <= inside } ?? 0))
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
        guard span.piece.passage == nil, let marks else { return span.piece.from }
        let inside = time - span.start + marks[span.piece.from - low]
        return min(span.piece.to, low + (marks.lastIndex { $0 <= inside } ?? 0))
    }

    func play() {
        guard hizb != nil else { return }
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
        hizb = nil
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
        let (n, first, _) = following(current)
        guard let file = library.files[n] else { return }
        let pieces = makePlan(n, from: first), marks = library.marks(n)
        let recitation = library.selectedID, passages = library.candidates
        preparing = Task {
            if let (item, spans) = try? await compose(pieces, hizb: n, file: file, marks: marks), !Task.isCancelled {
                prepared = Prepared(hizb: n, first: first, recitation: recitation, passages: passages, item: item, spans: spans, marks: marks)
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
        if library.files[next] == nil {
            library.message = "انتهى الحزب \(current). الحزب \(next) غير منزّل على هاتفك بعد."
            close()
        } else {
            open(next, first: first, inTour: tourMode)
        }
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
        let position = audio.currentTime().seconds
        guard position.isFinite else { return }
        let heard = position - time
        // Les sauts (avance, retour) ne comptent pas comme de l'écoute.
        if heard > 0 && heard < 3 { stats.days[Stats.key(Date()), default: 0] += heard }
        time = position
        if surah.id != shownSurah { updateNowPlaying() }
        if Date().timeIntervalSince(lastStats) > 10 { persistStats() }
        savePosition(force: false)
        if duration - time < 45 { prepareNext() }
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

    private func updateNowPlaying() {
        guard let hizb else { return }
        let surah = self.surah
        shownSurah = surah.id
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: "الحزب \(hizb)، \(surah.ar)",
            MPMediaItemPropertyArtist: library.selected.name,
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
