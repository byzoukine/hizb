import Accelerate
import Foundation

// Moteur audio du studio : portage fidèle de studio/dsp.js, étape par étape, à 48 kHz.
// Toute modification doit être faite des deux côtés, puis vérifiée par « Comparer le moteur du studio ».

private let SR = 48_000.0
private let N = 2048, H = 512, K = N / 2 + 1

private func db(_ x: Double) -> Double { 10 * log10(x + 1e-20) }
private func lin(_ d: Double) -> Double { pow(10, d / 20) }
@inline(__always) private func clamp(_ x: Double, _ a: Double, _ b: Double) -> Double { x < a ? a : x > b ? b : x }
/// Arrondi de JavaScript : la moitié monte toujours.
@inline(__always) private func roundJS(_ x: Double) -> Int { Int((x + 0.5).rounded(.down)) }

/// Réglages du son. `clean` : nil = choisi selon le bruit, sinon 0 à 3.
struct StudioSound: Codable, Equatable, Sendable {
    enum Space: String, Codable, CaseIterable, Sendable { case cabine, studio, mosquee, haram }
    var space = Space.studio
    var amount = 66.0
    var warm = 1.5
    var clear = 1.5
    var clean: Int?
}

/// Un long son rangé dans un fichier temporaire : l'iPhone n'en garde en mémoire que la partie utile.
/// Le fichier est effacé dès son ouverture, il ne peut donc jamais rester derrière.
final class Samples: @unchecked Sendable {
    let p: UnsafeMutablePointer<Float>
    private(set) var count: Int
    private let bytes: Int

    init(count: Int) throws {
        self.count = count
        bytes = max(1, count) * 4
        let path = FileManager.default.temporaryDirectory.appendingPathComponent("son-\(UUID().uuidString)").path
        let fd = open(path, O_RDWR | O_CREAT | O_EXCL, 0o600)
        guard fd >= 0 else { throw AppError("تعذر إنشاء ملف مؤقت.") }
        defer { close(fd); unlink(path) }
        // Place réservée d'avance : un disque plein donne une erreur ici, pas une fermeture brutale plus tard.
        var want = fstore_t(fst_flags: UInt32(F_ALLOCATEALL), fst_posmode: F_PEOFPOSMODE, fst_offset: 0, fst_length: off_t(bytes), fst_bytesalloc: 0)
        guard fcntl(fd, F_PREALLOCATE, &want) != -1, ftruncate(fd, off_t(bytes)) == 0,
              let map = mmap(nil, bytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0), map != MAP_FAILED else {
            throw AppError("المساحة غير كافية لمعالجة هذا التسجيل.")
        }
        p = map.bindMemory(to: Float.self, capacity: max(1, count))
    }

    /// Le son décodé est un peu plus court que la place réservée.
    func shrink(to n: Int) { count = min(count, n) }
    deinit { munmap(p, bytes) }
}

/// Mémoire de travail, rendue d'un coup.
private final class Arena {
    private var all: [UnsafeMutableRawPointer] = []
    func doubles(_ n: Int, _ v: Double = 0) -> UnsafeMutablePointer<Double> {
        let p = UnsafeMutablePointer<Double>.allocate(capacity: n)
        p.initialize(repeating: v, count: n)
        all.append(UnsafeMutableRawPointer(p))
        return p
    }
    func floats(_ n: Int) -> UnsafeMutablePointer<Float> {
        let p = UnsafeMutablePointer<Float>.allocate(capacity: n)
        p.initialize(repeating: 0, count: n)
        all.append(UnsafeMutableRawPointer(p))
        return p
    }
    func free() { for p in all { p.deallocate() }; all = [] }
    deinit { free() }
}

private final class FFT {
    private let n: Int, bits: vDSP_Length, setup: FFTSetupD
    init(_ n: Int) {
        self.n = n
        bits = vDSP_Length(n.trailingZeroBitCount)
        setup = vDSP_create_fftsetupD(bits, FFTRadix(kFFTRadix2))!
    }
    deinit { vDSP_destroy_fftsetupD(setup) }
    func run(_ re: UnsafeMutablePointer<Double>, _ im: UnsafeMutablePointer<Double>, inverse: Bool = false) {
        var s = DSPDoubleSplitComplex(realp: re, imagp: im)
        vDSP_fft_zipD(setup, &s, 1, bits, FFTDirection(inverse ? kFFTDirection_Inverse : kFFTDirection_Forward))
        guard inverse else { return }
        var k = 1 / Double(n)
        vDSP_vsmulD(re, 1, &k, re, 1, vDSP_Length(n))
        vDSP_vsmulD(im, 1, &k, im, 1, vDSP_Length(n))
    }
}

/// Filtre du second ordre (formules RBJ).
private struct Biquad {
    enum Kind { case hp, lp, pk, ls, hs }
    private var b0, b1, b2, a1, a2: Double
    private var z1 = 0.0, z2 = 0.0

    init(_ b0: Double, _ b1: Double, _ b2: Double, _ a1: Double, _ a2: Double) {
        self.b0 = b0; self.b1 = b1; self.b2 = b2; self.a1 = a1; self.a2 = a2
    }

    init(_ kind: Kind, _ f: Double, _ q: Double, _ g: Double = 0) {
        let w = 2 * Double.pi * f / SR, c = cos(w), s = sin(w), A = pow(10, g / 40), al = s / (2 * q), r = 2 * sqrt(A) * al
        let up = A + 1, dn = A - 1
        var n0 = 0.0, n1 = 0.0, n2 = 0.0, d0 = 1 + al, d1 = -2 * c, d2 = 1 - al
        switch kind {
        case .hp: n0 = (1 + c) / 2; n1 = -(1 + c); n2 = n0
        case .lp: n0 = (1 - c) / 2; n1 = 1 - c; n2 = n0
        case .pk: n0 = 1 + al * A; n1 = -2 * c; n2 = 1 - al * A; d0 = 1 + al / A; d2 = 1 - al / A
        case .ls:
            n0 = A * (up - dn * c + r); n1 = 2 * A * (dn - up * c); n2 = A * (up - dn * c - r)
            d0 = up + dn * c + r; d1 = -2 * (dn + up * c); d2 = up + dn * c - r
        case .hs:
            n0 = A * (up + dn * c + r); n1 = -2 * A * (dn + up * c); n2 = A * (up + dn * c - r)
            d0 = up - dn * c + r; d1 = 2 * (dn - up * c); d2 = up - dn * c - r
        }
        self.init(n0 / d0, n1 / d0, n2 / d0, d1 / d0, d2 / d0)
    }

    @inline(__always) mutating func callAsFunction(_ x: Double) -> Double {
        let y = b0 * x + z1
        z1 = b1 * x - a1 * y + z2
        z2 = b2 * x - a2 * y
        return y
    }
}

/// Volume perçu, selon l'ITU-R BS.1770.
private struct Loudness {
    private var a = [Biquad](repeating: Biquad(1.53512485958697, -2.69169618940638, 1.19839281085285, -1.69065929318241, 0.73248077421585), count: 2)
    private var b = [Biquad](repeating: Biquad(1, -2, 1, -1.99004745483398, 0.99007225036621), count: 2)
    private var e: [Double] = [], acc = 0.0, n = 0

    mutating func push(_ l: Double) { let v = b[0](a[0](l)); acc += v * v; step() }
    mutating func push(_ l: Double, _ r: Double) {
        let v = b[0](a[0](l)), w = b[1](a[1](r))
        acc += v * v; acc += w * w
        step()
    }
    private mutating func step() { n += 1; if n == 4800 { e.append(acc / 4800); acc = 0; n = 0 } }

    var value: Double {
        func level(_ p: Double) -> Double { -0.691 + db(p) }
        func mean(_ v: [Double]) -> Double { v.reduce(0, +) / Double(max(1, v.count)) }
        guard e.count > 3 else { return -70 }
        var g: [Double] = []
        for i in 3..<e.count {
            let p = (e[i] + e[i - 1] + e[i - 2] + e[i - 3]) / 4
            if level(p) > -70 { g.append(p) }
        }
        guard !g.isEmpty else { return -70 }
        let floor = level(mean(g)) - 10
        return level(mean(g.filter { level($0) > floor }))
    }

    static func of(_ x: UnsafeMutablePointer<Float>, _ a: Int, _ b: Int) -> Double {
        var m = Loudness()
        for i in stride(from: a, to: b, by: 1) { m.push(Double(x[i])) }
        return m.value
    }
}

/// Ce que l'analyse a trouvé : bruit de la pièce, timbre de la voix, début et fin.
struct StudioAnalysis: Codable {
    fileprivate(set) var noise = [Double](repeating: 0, count: K)
    fileprivate(set) var speech = [Double](repeating: 0, count: K)
    fileprivate(set) var snr = 0.0, start = 0.0, end = 0.0, bandwidth = 0.0, peak = 0.0
    fileprivate(set) var clip = 0
    fileprivate(set) var voiced = false
    /// Le détail par bande ne sert qu'au moteur, qui le recalcule.
    private enum CodingKeys: String, CodingKey { case snr, start, end, bandwidth, peak, clip, voiced }
}

struct StudioResult {
    var peaks = [Float](repeating: 0, count: 900)
    var duration = 0.0, lufs = 0.0, peak = 0.0, limiter = 0.0
}

/// Une prise ouverte. Garde les étapes déjà calculées : changer la salle ne refait pas le nettoyage.
final class StudioEngine: @unchecked Sendable {
    typealias Progress = (Double) throws -> Void
    /// À augmenter quand le son change, pour que les rendus gardés soient refaits.
    static let version = 1
    let analysis: StudioAnalysis
    private let x: Samples
    private let fft = FFT(N)
    private let window: [Double]
    private var room: Room?, roomKnown = false
    private var cleaned: Samples?, cleanedLevel: Int?
    private var dry: Samples?, dryKey: String?
    private var impulse: (space: StudioSound.Space, value: Impulse)?

    init(_ x: Samples, silence: Double, progress: Progress = { _ in }) throws {
        self.x = x
        window = (0..<N).map { sqrt(0.5 - 0.5 * cos(2 * Double.pi * (Double($0) + 0.5) / Double(N))) }
        analysis = try Self.analyse(x, silence, fft, window, progress)
    }

    /// Nettoie, égalise et place la voix dans la salle. `sink` reçoit le son stéréo entrelacé, par blocs.
    func render(_ sound: StudioSound, from start: Double, to end: Double, progress: @escaping Progress = { _ in },
                sink: @escaping ([Float]) throws -> Void) throws -> StudioResult {
        let snr = analysis.snr, level = sound.clean ?? (snr > 40 ? 1 : snr > 22 ? 2 : 3)
        let key = "\(level),\(sound.warm),\(sound.clear)", long = Double(x.count) > SR * 480
        if dryKey != key || dry == nil {
            dry = nil; dryKey = nil
            if cleanedLevel != level || cleaned == nil {
                cleaned = nil; cleanedLevel = nil
                if level > 0, !roomKnown { room = try learnRoom { try progress(0.25 * $0) }; roomKnown = true }
                cleaned = try clean(level) { try progress(0.25 + 0.2 * $0) }
                cleanedLevel = level
            }
            dry = try strip(cleaned!, sound.warm, sound.clear) { try progress(0.45 + 0.05 * $0) }
            dryKey = key
            if long { cleaned = nil; cleanedLevel = nil }
        }
        let a = min(max(0, x.count - 2400), Int(max(0, start) * SR)), b = min(x.count, max(a + 2400, Int(end * SR)))
        return try mix(dry!, a, b, sound, { try progress(0.5 + 0.5 * $0) }, sink)
    }

    /// Le son brut, seulement mis à un volume proche, pour une comparaison honnête.
    func raw(from start: Double, to end: Double, sink: ([Float]) throws -> Void) throws {
        let a = min(x.count, Int(max(0, start) * SR)), b = min(x.count, max(a, Int(end * SR)))
        var top = 1e-9
        for i in a..<b { top = max(top, Double(abs(x.p[i]))) }
        let g = min(lin(-19 - Loudness.of(x.p, a, b)), 0.98 / top)
        for s in stride(from: a, to: b, by: 65_536) {
            try sink((s..<min(b, s + 65_536)).map { Float(clamp(Double(x.p[$0]) * g, -1, 1)) })
        }
    }

    // MARK: Analyse

    private static func analyse(_ x: Samples, _ silence: Double, _ fft: FFT, _ window: [Double], _ progress: Progress) throws -> StudioAnalysis {
        let mem = Arena(); defer { mem.free() }
        var out = StudioAnalysis()
        let frames = max(1, (x.count + H - 1) / H), re = mem.doubles(N), im = mem.doubles(N)
        let hop = max(1, frames / 5000), M = (frames + hop - 1) / hop
        let headEnd = silence > 0 ? Int(silence * SR / Double(H)) - 2 : 0, headStart = Int(0.35 * SR / Double(H))
        let P = mem.floats(M * K), head = mem.doubles(K)
        var heads = 0
        for f in 0..<frames {
            let inHead = f >= headStart && f < headEnd
            if f % hop != 0, !inHead { continue }
            let s = f * H - N / 2
            for i in 0..<N { let p = s + i; re[i] = p >= 0 && p < x.count ? Double(x.p[p]) * window[i] : 0; im[i] = 0 }
            fft.run(re, im)
            if inHead { heads += 1 }
            for k in 0..<K {
                let e = Float(re[k] * re[k] + im[k] * im[k])
                if inHead { head[k] += Double(e) }
                if f % hop == 0 { P[f / hop * K + k] = e }
            }
            if f % 1024 == 0 { try progress(Double(f) / Double(frames)) }
        }
        // Plancher de bruit : 10e centile par bande, lissé dans le temps
        var noise = out.noise, sm = [Float](repeating: 0, count: M)
        let a = hop == 1 ? 0.75 : 0.0
        for k in 0..<K {
            var s = Double(P[k])
            for m in 0..<M { s = a * s + (1 - a) * Double(P[m * K + k]); sm[m] = Float(s) }
            vDSP_vsort(&sm, vDSP_Length(M), 1)
            noise[k] = Double(sm[Int(Double(M) * 0.1)]) * (hop == 1 ? 1.6 : 6)
            if heads > 20 { let h = head[k] / Double(heads); if h < noise[k] * 6 { noise[k] = max(h, noise[k] * 0.5) } }
        }
        for _ in 0..<2 { for k in 1..<(K - 1) { noise[k] = 0.25 * noise[k - 1] + 0.5 * noise[k] + 0.25 * noise[k + 1] } }
        // Activité vocale : énergie 100 Hz à 6 kHz par rapport au bruit
        let k0 = roundJS(100 * Double(N) / SR), k1 = roundJS(6000 * Double(N) / SR)
        var nb = 0.0
        for k in k0...k1 { nb += noise[k] }
        let level: [Double] = (0..<M).map { m in
            var e = 0.0
            for k in k0...k1 { e += Double(P[m * K + k]) }
            return db(e) - db(nb)
        }
        let top = level.sorted()[Int(Double(M) * 0.95)], limit = clamp(top - 26, 6, 20)
        var speech = out.speech, spoken = 0, act: [Int] = []
        for m in 0..<M {
            if level[m] > max(limit, top - 18) { spoken += 1; for k in 0..<K { speech[k] += Double(P[m * K + k]) } }
            if level[m] > limit, m * hop >= headEnd { act.append(m * hop) }
        }
        for k in 0..<K { speech[k] /= Double(max(1, spoken)) }
        // Début et fin : au moins 5 trames actives proches, pour ignorer un clic isolé
        func near(_ i: Int, _ d: Int) -> Bool {
            for j in 1..<5 { let q = i + d * j; if q < 0 || q >= act.count || abs(act[q] - act[i]) > 12 * hop { return false } }
            return true
        }
        var first = 0, last = act.count - 1
        while first < last, !near(first, 1) { first += 1 }
        while last > first, !near(last, -1) { last -= 1 }
        let length = Double(x.count) / SR
        out.start = act.isEmpty ? 0 : clamp(Double(act[first] * H) / SR - 0.25, 0, length)
        out.end = act.isEmpty ? length : clamp(Double(act[last] * H) / SR + 0.45, 0, length)
        // Largeur de bande réelle du micro (micro Bluetooth = 8 kHz ou moins)
        var bw = K - 1
        let high = speech.max() ?? 0
        while bw > 50, speech[bw] < noise[bw] * 1.5 || speech[bw] < high * 1e-9 { bw -= 1 }
        var peak: Float = 0
        for i in 0..<x.count { let v = abs(x.p[i]); if v > peak { peak = v }; if v > 0.985 { out.clip += 1 } }
        out.noise = noise; out.speech = speech; out.snr = top
        out.bandwidth = Double(bw) * SR / Double(N)
        out.peak = 20 * log10(Double(peak) + 1e-9)
        out.voiced = act.count > 5
        return out
    }

    // MARK: Timbre : spectre moyen de la voix (Byrne et al., 1994) et couleur studio

    private static let TF: [Double] = [80, 100, 125, 160, 200, 250, 315, 400, 500, 630, 800, 1000, 1250, 1600, 2000, 2500, 3150, 4000, 5000, 6300, 8000, 10000, 12500, 16000]
    private static let TL: [Double] = [43.5, 54.4, 57.7, 56.8, 60.2, 60.3, 59, 62.1, 62.1, 60.5, 56.8, 53.7, 53, 52, 48.7, 48.1, 46.8, 45.6, 44.5, 44.3, 43.7, 43.4, 41.3, 40.7]
    private static let TC: [Double] = [0, 0, 0.5, 1.2, 1.4, 0.4, -2, -2.4, -1.6, -0.8, 0, 0.2, 0.5, 1.2, 1.2, 1.7, 1.7, 2, 1, 1, 1.2, 1.8, 2.4, 2.4]

    private func tone() -> [Double] {
        let an = analysis, size = Double(N), count = Self.TF.count
        var level: [Double] = [], snr: [Double] = []
        for f in Self.TF {
            let a = max(1, Int(f / 1.122 * size / SR)), b = min(K - 1, Int((f * 1.122 * size / SR).rounded(.up)))
            var s = 0.0, n = 0.0
            for k in a...b { s += max(an.speech[k] - an.noise[k], 1e-12); n += an.noise[k] }
            let w = (f * 0.2316) / (Double(b - a + 1) * SR / size)
            level.append(db(s * w)); snr.append(db(s) - db(n))
        }
        var d = (0..<count).map { Self.TL[$0] - level[$0] }
        let ref = (0..<count).filter { Self.TF[$0] >= 200 && Self.TF[$0] <= 4000 }
        let m = ref.reduce(0.0) { $0 + d[$1] } / Double(ref.count)
        d = d.map { $0 - m }
        // Lissage large (environ une octave) : on corrige le micro, pas la voix
        return (0..<count).map { i in
            var a = 0.0, w = 0.0
            for j in 0..<count { let g = exp(-Double((i - j) * (i - j)) / 8) * (snr[j] > 3 ? 1 : 0.05); a += g * d[j]; w += g }
            var g = clamp(a / w * 0.6, -6, 6)
            if Self.TF[i] < 125 { g = min(g, 0) }
            g += Self.TC[i]
            return g > 0 ? min(g * clamp((snr[i] - 4) / 12, 0, 1), 6.5) : g
        }
    }

    private func curve(_ g: [Double]) -> [Double] {
        let TF = Self.TF, last = TF.count - 1
        return (0..<K).map { k in
            let f = max(Double(k) * SR / Double(N), 20), i = TF.firstIndex { $0 >= f } ?? TF.count
            if i == 0 { return lin(g[0]) }
            if i > last { return lin(g[last]) }
            return lin(g[i - 1] + (g[i] - g[i - 1]) * log(f / TF[i - 1]) / log(TF[i] / TF[i - 1]))
        }
    }

    // MARK: Écho de la pièce : WPE. Un filtre par bande, appris sur la prise, soustrait ce qui revient des murs.

    private struct Room { var re: [Float], im: [Float] }
    private static let WD = 3, WL = 10, HOLD = 0.4
    private static let WK = roundJS(12_000 * Double(N) / SR), WK0 = roundJS(100 * Double(N) / SR)

    private func learnRoom(_ progress: Progress) throws -> Room? {
        let hop = Double(H), T = min(Int((analysis.end - analysis.start) * SR / hop), Int(50 * SR / hop))
        guard T >= 120 else { return nil }
        let middle = max(0, (analysis.end - analysis.start - Double(T) * hop / SR) / 2)
        let f0 = Int((analysis.start + middle) * SR / hop), nk = Self.WK - Self.WK0, WL = Self.WL
        let mem = Arena(); defer { mem.free() }
        let Xr = mem.floats(nk * T), Xi = mem.floats(nk * T), re = mem.doubles(N), im = mem.doubles(N)
        for t in 0..<T {
            let s = (f0 + t) * H - N / 2
            for i in 0..<N { let p = s + i; re[i] = p >= 0 && p < x.count ? Double(x.p[p]) * window[i] : 0; im[i] = 0 }
            fft.run(re, im)
            for k in 0..<nk { Xr[k * T + t] = Float(re[k + Self.WK0]); Xi[k * T + t] = Float(im[k + Self.WK0]) }
        }
        let Gr = mem.floats(nk * WL), Gi = mem.floats(nk * WL)
        // Les bandes sont indépendantes : réparties sur les cœurs, par paquets pour pouvoir annuler.
        for first in stride(from: 0, to: nk, by: 32) {
            try progress(Double(first) / Double(nk))
            DispatchQueue.concurrentPerform(iterations: min(32, nk - first)) { i in
                let k = first + i
                Self.learnBand(Xr + k * T, Xi + k * T, T, Gr + k * WL, Gi + k * WL)
            }
        }
        return Room(re: Array(UnsafeBufferPointer(start: Gr, count: nk * WL)), im: Array(UnsafeBufferPointer(start: Gi, count: nk * WL)))
    }

    private static func learnBand(_ xr: UnsafeMutablePointer<Float>, _ xi: UnsafeMutablePointer<Float>, _ T: Int,
                                  _ gr: UnsafeMutablePointer<Float>, _ gi: UnsafeMutablePointer<Float>) {
        let mem = Arena(); defer { mem.free() }
        let pw = mem.doubles(T), wt = mem.doubles(T), dr = mem.doubles(T), di = mem.doubles(T)
        let R = mem.doubles(WL * WL), I = mem.doubles(WL * WL), br = mem.doubles(WL), bi = mem.doubles(WL)
        var m = 0.0
        for t in 0..<T { dr[t] = Double(xr[t]); di[t] = Double(xi[t]); m += dr[t] * dr[t] + di[t] * di[t] }
        m /= Double(T)
        /// Corrélation pondérée entre deux retards.
        func correlate(_ p: Int, _ q: Int) -> (Double, Double) {
            var sr = 0.0, si = 0.0
            for t in (WD + WL)..<T {
                let w = wt[t], pr = Double(xr[t - p]), pi = Double(xi[t - p]), qr = Double(xr[t - q]), qi = Double(xi[t - q])
                sr += w * (pr * qr + pi * qi)
                si += w * (pi * qr - pr * qi)
            }
            return (sr, si)
        }
        for _ in 0..<3 {
            for t in 0..<T { pw[t] = dr[t] * dr[t] + di[t] * di[t] }
            for t in 0..<T { wt[t] = 1 / ((pw[max(0, t - 1)] + pw[t] + pw[min(T - 1, t + 1)]) / 3 + 0.01 * m + 1e-20) }
            for a in 0..<WL {
                (br[a], bi[a]) = correlate(WD + a, 0)
                for b in 0...a {
                    let (sr, si) = correlate(WD + a, WD + b)
                    R[a * WL + b] = sr; I[a * WL + b] = si
                    R[b * WL + a] = sr; I[b * WL + a] = -si
                }
            }
            var tr = 0.0
            for a in 0..<WL { tr += R[a * WL + a] }
            for a in 0..<WL { R[a * WL + a] += tr / Double(WL) * 2e-3 + 1e-20 }
            // Élimination de Gauss (matrice hermitienne définie positive)
            for c in 0..<WL {
                let pr = R[c * WL + c], pi = I[c * WL + c], pm = pr * pr + pi * pi
                for r in stride(from: c + 1, to: WL, by: 1) {
                    let ar = R[r * WL + c], ai = I[r * WL + c], fr = (ar * pr + ai * pi) / pm, fi = (ai * pr - ar * pi) / pm
                    for j in c..<WL {
                        let ur = R[c * WL + j], ui = I[c * WL + j]
                        R[r * WL + j] -= fr * ur - fi * ui
                        I[r * WL + j] -= fr * ui + fi * ur
                    }
                    br[r] -= fr * br[c] - fi * bi[c]
                    bi[r] -= fr * bi[c] + fi * br[c]
                }
            }
            for r in stride(from: WL - 1, through: 0, by: -1) {
                var sr = br[r], si = bi[r]
                for j in stride(from: r + 1, to: WL, by: 1) {
                    sr -= R[r * WL + j] * br[j] - I[r * WL + j] * bi[j]
                    si -= R[r * WL + j] * bi[j] + I[r * WL + j] * br[j]
                }
                let pr = R[r * WL + r], pi = I[r * WL + r], pm = pr * pr + pi * pi
                br[r] = (sr * pr + si * pi) / pm
                bi[r] = (si * pr - sr * pi) / pm
            }
            for t in 0..<T {
                var sr = Double(xr[t]), si = Double(xi[t])
                for l in 0..<WL {
                    let q = t - WD - l
                    if q < 0 { break }
                    let ur = Double(xr[q]), ui = Double(xi[q])
                    sr -= br[l] * ur + bi[l] * ui
                    si -= br[l] * ui - bi[l] * ur
                }
                dr[t] = sr; di[t] = si
            }
        }
        for l in 0..<WL { gr[l] = Float(br[l]); gi[l] = Float(bi[l]) }
    }

    // MARK: Bruit de fond : OM-LSA (Cohen), avec probabilité de présence de la voix

    private static let CLEAN: [(floor: Double, late: Double, room: Double)] = [(0, 0, 0), (-10, 0, 0.7), (-18, 0.6, 1), (-28, 1.2, 1)]
    /// exp(0,5·E1(v)), v de 1e-4 à 1e2 en échelle log
    private static let E1: [Double] = (0..<600).map { i in
        let v = pow(10, -4 + Double(i) / 100)
        var e = 0.0
        if v < 1 {
            e = -0.5772156649 - log(v)
            var t = 1.0
            for n in 1..<25 { t *= -v / Double(n); e -= t / Double(n) }
        } else {
            var c = 0.0
            for n in stride(from: 60.0, to: 0, by: -1) { c = n / (1 + n / (v + c)) }
            e = exp(-v) / (v + c)
        }
        return exp(0.5 * e)
    }

    private func clean(_ level: Int, _ progress: Progress) throws -> Samples {
        let c = Self.CLEAN[level], count = x.count, out = try Samples(count: count), frames = (count + H - 1) / H + 3
        let mem = Arena(); defer { mem.free() }
        let re = mem.doubles(N), im = mem.doubles(N), floor = lin(c.floor), lf = c.floor * 0.1151292546
        let eq = curve(tone()), E1 = Self.E1, WL = Self.WL, WD = Self.WD, WK = Self.WK, WK0 = Self.WK0
        let nz = mem.doubles(K), prevS = mem.doubles(K), G = mem.doubles(K, 1), xiS = mem.doubles(K), prio = mem.doubles(K), cum = mem.doubles(K + 1)
        for k in 0..<K { nz[k] = analysis.noise[k] * 1.15 + 1e-20 }
        let D = 5, hist = (0..<D).map { _ in mem.doubles(K) }
        let env = mem.doubles(K), decay = pow(10, -6 * (Double(D * H) / SR) / 0.42), use = room == nil ? 0 : c.room
        let RB = WD + WL + 1, br = (0..<RB).map { _ in mem.doubles(K) }, bi = (0..<RB).map { _ in mem.doubles(K) }
        let er = mem.doubles(K), ei = mem.doubles(K)
        let Xr = [mem.doubles(K), mem.doubles(K)], Xi = [mem.doubles(K), mem.doubles(K)]

        /// Prévision de l'écho, puis soustraction.
        func dereverb(_ F: Int, _ xr: UnsafeMutablePointer<Double>, _ xi: UnsafeMutablePointer<Double>, _ old: UnsafeMutablePointer<Double>) {
            guard use > 0, let room else { return }
            er.update(repeating: 0, count: K); ei.update(repeating: 0, count: K)
            br[F % RB].update(from: xr, count: K); bi[F % RB].update(from: xi, count: K)
            if F >= RB {
                room.re.withUnsafeBufferPointer { gr in
                    room.im.withUnsafeBufferPointer { gi in
                        for l in 0..<WL {
                            let ur = br[(F - WD - l) % RB], ui = bi[(F - WD - l) % RB]
                            var o = l
                            for k in WK0..<WK {
                                let a = Double(gr[o]), b = Double(gi[o])
                                er[k] += a * ur[k] + b * ui[k]
                                ei[k] += a * ui[k] - b * ur[k]
                                o += WL
                            }
                        }
                    }
                }
            }
            // Pleine correction quand le son retombe, retenue sur une note tenue ou une attaque
            for k in WK0..<WK {
                let p = xr[k] * xr[k] + xi[k] * xi[k]
                let w = use * (Self.HOLD + (1 - Self.HOLD) * clamp((old[k] / (p + 1e-20) - 0.8) / 1.5, 0, 1))
                xr[k] -= er[k] * w; xi[k] -= ei[k] * w
            }
        }

        func denoise(_ xr: UnsafeMutablePointer<Double>, _ xi: UnsafeMutablePointer<Double>, _ old: UnsafeMutablePointer<Double>) {
            var e = 0.0, n = 0.0
            for k in 5..<256 { e += xr[k] * xr[k] + xi[k] * xi[k]; n += nz[k] }
            let pf = clamp((db(e / (n + 1e-20)) - 1) / 5, 0, 1)
            for k in 0..<K {
                let p = xr[k] * xr[k] + xi[k] * xi[k], q = 0.94 * prevS[k] / nz[k] + 0.06 * max(p / nz[k] - 1, 0)
                prio[k] = max(q, 0.003)
                xiS[k] = 0.7 * xiS[k] + 0.3 * prio[k]
                cum[k + 1] = cum[k] + xiS[k]
            }
            @inline(__always) func local(_ k: Int, _ w: Int) -> Double {
                let a = max(0, k - w), b = min(K, k + w + 1)
                return clamp((db((cum[b] - cum[a]) / Double(b - a)) + 10) / 10, 0, 1)
            }
            for k in 0..<K {
                let p = xr[k] * xr[k] + xi[k] * xi[k], g = p / nz[k], r = prio[k], v = max(g * r / (1 + r), 1e-4)
                let g1 = min(1, r / (1 + r) * E1[min(599, max(0, roundJS((log10(v) + 4) * 100)))])
                let q = min(0.97, 1 - local(k, 1) * local(k, 15) * pf)
                let pp = q >= 0.97 ? 0.02 : 1 / (1 + q / (1 - q) * (1 + r) * exp(-min(v, 60)))
                var gg = exp(pp * log(max(g1, floor)) + (1 - pp) * lf)
                if c.late > 0 {
                    let past = old[k] / (p + 1e-20), fall = clamp((past - 2) / 5, 0, 1)
                    if fall > 0 { gg *= 1 - fall * (1 - max(1 - c.late * decay * old[k] / (p + 1e-20), 0.4)) }
                }
                prevS[k] = g1 * g1 * p
                env[k] = 0.6 * env[k] + 0.4 * p
                old[k] = env[k]
                gg = max(gg, floor)
                G[k] = gg > G[k] ? 0.2 * G[k] + 0.8 * gg : 0.55 * G[k] + 0.45 * gg
                // Suivi lent du bruit quand la voix est absente (ventilateur, circulation)
                if pp < 0.1 { nz[k] += 0.01 * (min(p, nz[k] * 4) - nz[k]) }
            }
        }

        // Deux trames à la fois, dans une seule FFT
        for f in stride(from: 0, to: frames, by: 2) {
            let base = f * H - N / 2
            for i in 0..<N {
                let p = base + i, q = p + H
                re[i] = p >= 0 && p < count ? Double(x.p[p]) * window[i] : 0
                im[i] = q >= 0 && q < count ? Double(x.p[q]) * window[i] : 0
            }
            fft.run(re, im)
            for k in 0..<K {
                let j = (N - k) % N
                Xr[0][k] = (re[k] + re[j]) / 2; Xi[0][k] = (im[k] - im[j]) / 2
                Xr[1][k] = (im[k] + im[j]) / 2; Xi[1][k] = (re[j] - re[k]) / 2
            }
            for t in 0..<2 {
                let xr = Xr[t], xi = Xi[t], F = f + t, old = hist[F % D]
                dereverb(F, xr, xi, old)
                if level > 0 { denoise(xr, xi, old) }
                for k in 0..<K { let a = G[k] * eq[k]; xr[k] *= a; xi[k] *= a }
            }
            for k in 0..<K {
                let j = (N - k) % N, ar = Xr[0][k], ai = Xi[0][k], cr = Xr[1][k], ci = Xi[1][k]
                re[k] = ar - ci; im[k] = ai + cr
                if j != k { re[j] = ar + ci; im[j] = -ai + cr }
            }
            fft.run(re, im, inverse: true)
            for i in 0..<N {
                let p = base + i, q = p + H
                if p >= 0, p < count { out.p[p] = Float(Double(out.p[p]) + re[i] * window[i] / 2) }
                if q >= 0, q < count { out.p[q] = Float(Double(out.p[q]) + im[i] * window[i] / 2) }
            }
            if f % 400 == 0 { try progress(Double(f) / Double(frames)) }
        }
        return out
    }

    // MARK: Tranche de voix : filtres, niveau, dé-esseur, compression douce

    /// Suit la part d'aigu et dit de combien la baisser, en décibels.
    private struct DeEsser {
        let offset: Double, most: Double
        private var eh = 1e-9, ef = 1e-9, dg = 0.0
        private let eA = exp(-1 / (0.004 * SR)), eR = exp(-1 / (0.06 * SR)), dA = exp(-1 / (0.001 * SR)), dR = exp(-1 / (0.05 * SR))
        init(offset: Double, most: Double) { self.offset = offset; self.most = most }
        @inline(__always) mutating func cut(_ h: Double, _ v: Double) -> Double {
            let ph = h * h, pf = v * v
            eh = ph > eh ? eA * eh + (1 - eA) * ph : eR * eh + (1 - eR) * ph
            ef = pf > ef ? eA * ef + (1 - eA) * pf : eR * ef + (1 - eR) * pf
            let over = 4.343 * log((eh + 1e-12) / (ef + 1e-9)) + offset, want = ef > 1e-5 ? clamp(over * 0.7, 0, most) : 0
            dg = want > dg ? dA * dg + (1 - dA) * want : dR * dg + (1 - dR) * want
            return exp(-dg * 0.1151292546)
        }
    }

    private func strip(_ x: Samples, _ warm: Double, _ clear: Double, _ progress: Progress) throws -> Samples {
        let n = x.count, y = try Samples(count: n), from = Int(analysis.start * SR), to = min(n, Int(analysis.end * SR))
        let pre = lin(clamp(-20 - Loudness.of(x.p, from, to), -30, 50))
        // Niveau lent (la main bouge, la tête tourne) : ±4 dB, figé pendant les silences
        let B = 4800, nb = max(1, (n + B - 1) / B)
        var e = [Double](repeating: 0, count: nb), ride = [Double](repeating: 0, count: nb + 1)
        for i in 0..<n { let v = Double(x.p[i]) * pre; e[i / B] += v * v / Double(B) }
        var slow = -20.0, first = true
        for i in 0..<nb {
            let l = db(e[i])
            if l > -34 { slow = first ? l : slow + (l - slow) * 0.045; first = false }
            ride[i] = clamp((-20 - slow) * 0.45, -4, 4)
        }
        ride[nb] = ride[nb - 1]
        var f0 = Biquad(.hp, 75, 0.54), f1 = Biquad(.hp, 75, 1.31), f2 = Biquad(.ls, 210, 0.7, warm), f3 = Biquad(.pk, 320, 0.9, -warm * 0.25)
        var f4 = Biquad(.pk, 3400, 0.8, clear * 0.7), f5 = Biquad(.hs, 9000, 0.7, clear)
        var lp1 = Biquad(.lp, 5200, 0.5), hi2 = Biquad(.hp, 5200, 0.7), lp3 = Biquad(.lp, 6200, 0.5), hi4 = Biquad(.hp, 6200, 0.7)
        // Harmoniques : un peu de lampe dans le grave, un peu d'air au-dessus de 6 kHz
        var w0 = Biquad(.hp, 110, 0.7), w1 = Biquad(.lp, 550, 0.7), w2 = Biquad(.hp, 180, 0.7)
        var a0 = Biquad(.hp, 3000, 0.7), a1 = Biquad(.lp, 8500, 0.7), a2 = Biquad(.hp, 6500, 0.7), a3 = Biquad(.hp, 6500, 0.7)
        let kw = 0.05 + 0.02 * max(0, warm), ka = 0.1 + 0.05 * max(0, clear)
        func c(_ t: Double) -> Double { exp(-1 / (t * SR)) }
        let at1 = c(0.03), rt1 = c(0.4), at2 = c(0.005), rt2 = c(0.13), sM = c(0.02), rm = c(0.012)
        var ess1 = DeEsser(offset: 6, most: 6), ess2 = DeEsser(offset: 7, most: 5)
        var r = 1e-9, g1 = 0.0, g2 = 0.0, ew = 1e-6, ea = 1e-6
        @inline(__always) func knee(_ l: Double, _ th: Double, _ ratio: Double, _ w: Double) -> Double {
            let o = l - th, s = 1 - 1 / ratio
            if o <= -w / 2 { return 0 }
            return o >= w / 2 ? s * o : s * (o + w / 2) * (o + w / 2) / (2 * w)
        }
        for i in 0..<n {
            let q = Double(i) / Double(B), j = i / B, gr = ride[j] + (ride[j + 1] - ride[j]) * (q - Double(j))
            var v = Double(x.p[i]) * pre * exp(gr * 0.1151292546)
            v = f3(f2(f1(f0(v))))
            // Dé-esseur avant compression : seulement quand l'aigu dépasse sa part normale
            var lo = lp1(v), hi = v - lo
            v = lo + hi * ess1.cut(hi2(v), v)
            // Deux compresseurs doux en série : un lent pour le corps, un rapide pour les pointes
            r = rm * r + (1 - rm) * v * v
            let l = 4.343 * log(r + 1e-12)
            let k1 = knee(l, -23, 2, 10); g1 = k1 > g1 ? at1 * g1 + (1 - at1) * k1 : rt1 * g1 + (1 - rt1) * k1
            let k2 = knee(l - g1, -17, 3, 8); g2 = k2 > g2 ? at2 * g2 + (1 - at2) * k2 : rt2 * g2 + (1 - rt2) * k2
            v *= exp(-(g1 + g2) * 0.1151292546)
            let bw = w1(w0(v)), ba = a1(a0(v))
            ew = max(abs(bw), sM * ew, 1e-5); ea = max(abs(ba), sM * ea, 1e-5)
            v += kw * w2(bw * bw / ew) + ka * a3(a2(ba * ba / ea))
            v = f5(f4(v))
            // Second dé-esseur, léger, après la mise en brillance
            lo = lp3(v); hi = v - lo
            y.p[i] = Float(lo + hi * ess2.cut(hi4(v), v))
            if i % 480_000 == 0 { try progress(Double(i) / Double(n)) }
        }
        let g = lin(-20 - Loudness.of(y.p, from, to))
        for i in 0..<n { y.p[i] = Float(Double(y.p[i]) * g) }
        return y
    }

    // MARK: Réverbération : salle calculée (sources images) et queue dense par bandes

    /// rt : traîne principale ; near : couche courte qui colle à la voix (durée, niveau)
    private struct Hall {
        let rt: Double, near: (Double, Double), pre: Double, build: Double, room: (Double, Double, Double)
        let early: Double, abs: Double, bands: [Double], hp: Double, lp: Double

        static func of(_ s: StudioSound.Space) -> Hall {
            switch s {
            case .cabine: return Hall(rt: 0.4, near: (0.18, 0.6), pre: 0.006, build: 0.004, room: (3.4, 4.2, 2.6), early: 0.7, abs: 0.55, bands: [0.9, 1, 1, 1, 0.9, 0.7, 0.5], hp: 200, lp: 9000)
            case .studio: return Hall(rt: 3, near: (0.8, 1.1), pre: 0.032, build: 0.015, room: (9, 13, 5), early: 0.4, abs: 0.35, bands: [0.75, 0.92, 1, 1, 0.9, 0.68, 0.42], hp: 260, lp: 8500)
            case .mosquee: return Hall(rt: 3, near: (1.1, 0.8), pre: 0.035, build: 0.03, room: (16, 20, 7), early: 0.5, abs: 0.4, bands: [0.95, 1.05, 1, 1, 0.82, 0.58, 0.36], hp: 220, lp: 7000)
            case .haram: return Hall(rt: 4.6, near: (1.6, 0.6), pre: 0.065, build: 0.07, room: (38, 52, 16), early: 0.4, abs: 0.3, bands: [0.95, 1.05, 1, 1, 0.75, 0.48, 0.28], hp: 240, lp: 6000)
            }
        }
    }

    /// Le même hasard que la version web : mêmes salles, au bit près.
    private struct Dice {
        private var seed: UInt32 = 7
        mutating func roll() -> Double {
            seed = seed &+ 0x6D2B_79F5
            var t = (seed ^ (seed >> 15)) &* (1 | seed)
            t = (t &+ ((t ^ (t >> 7)) &* (61 | t))) ^ t
            return Double(t ^ (t >> 14)) / 4_294_967_296
        }
        mutating func gauss() -> Double {
            let a = sqrt(-2 * log(roll() + 1e-12))
            return a * cos(2 * Double.pi * roll())
        }
    }

    private struct Impulse { var left: [Float], right: [Float] }

    private static func power(_ n: Int) -> Int { var p = 1; while p < n { p <<= 1 }; return p }

    private static func makeImpulse(_ space: StudioSound.Space) -> Impulse {
        let S = Hall.of(space), len = Int(((S.pre + S.rt * 1.05) * SR).rounded(.up)), n = power(len + 1), fft = FFT(n)
        let mem = Arena(); defer { mem.free() }
        var dice = Dice()
        let cen: [Double] = [125, 250, 500, 1000, 2000, 4000, 8000]
        let nr = mem.doubles(n), ni = mem.doubles(n), re = mem.doubles(n), im = mem.doubles(n), er = mem.doubles(n)
        var out: [[Float]] = []
        for c in 0..<2 {
            nr.update(repeating: 0, count: n); ni.update(repeating: 0, count: n); er.update(repeating: 0, count: n)
            for i in 0..<len { nr[i] = dice.gauss() }
            fft.run(nr, ni)
            var h = [Double](repeating: 0, count: len)
            for (b, f) in cen.enumerated() {
                re.update(repeating: 0, count: n); im.update(repeating: 0, count: n)
                for k in 1..<(n / 2) {
                    let o = log2(Double(k) * SR / Double(n) / f), co = cos(o * Double.pi / 2)
                    var w = Swift.abs(o) < 1 ? co * co : 0
                    if (b == 0 && o < 0) || (b == 6 && o > 0) { w = 1 }
                    if w != 0 { re[k] = nr[k] * w; im[k] = ni[k] * w; re[n - k] = nr[n - k] * w; im[n - k] = ni[n - k] * w }
                }
                fft.run(re, im, inverse: true)
                let a = -6.9078 / (S.rt * S.bands[b] * SR), a0 = -6.9078 / (S.near.0 * S.bands[b] * SR), bu = -1 / (S.build * SR)
                let p = Int(S.pre * SR), p0 = Int(S.pre * 0.35 * SR), k1 = 1 / sqrt(S.rt), k0 = S.near.1 / sqrt(S.near.0)
                for i in p0..<len {
                    let t0 = Double(i - p0), t = Double(i - p)
                    let close = k0 * exp(a0 * t0) * (1 - exp(-t0 / 190))
                    let far = t > 0 ? k1 * exp(a * t) * (1 - exp(bu * t)) : 0
                    h[i] += re[i] * (close + far)
                }
            }
            var et = 0.0
            for v in h { et += v * v }
            // Premières réflexions d'une vraie salle rectangulaire, légèrement diffusées
            let (X, Y, Z) = S.room, s = (X * 0.47, Y * 0.3, 1.6), m = (X * 0.53 + (c == 1 ? 0.35 : -0.35), Y * 0.62, 1.7)
            func gap(_ x: Double, _ y: Double, _ z: Double) -> Double { let a = x - m.0, b = y - m.1, c = z - m.2; return sqrt(a * a + b * b + c * c) }
            func image(_ i: Int, _ size: Double, _ at: Double) -> Double { i % 2 != 0 ? Double(i + 1) * size - at : Double(i) * size + at }
            let d0 = gap(s.0, s.1, s.2)
            for i in -2...2 { for j in -2...2 { for k in -2...2 {
                let o = Swift.abs(i) + Swift.abs(j) + Swift.abs(k)
                if o == 0 || o > 3 { continue }
                let d = gap(image(i, X, s.0), image(j, Y, s.1), image(k, Z, s.2))
                let at = roundJS((d - d0) / 343 * SR), g = pow(sqrt(1 - S.abs), Double(o)) * d0 / d
                for _ in 0..<24 {
                    let p = at + Int(dice.roll() * 190)
                    if p > 0, p < len { er[p] += g * (dice.roll() < 0.5 ? -1 : 1) / 4.9 }
                }
            } } }
            var ee = 0.0
            for i in 0..<len { ee += er[i] * er[i] }
            let ge = sqrt(et / (ee + 1e-20)) * S.early
            var hp = Biquad(.hp, S.hp, 0.7), lp = Biquad(.lp, S.lp, 0.6)
            var o = (0..<len).map { Float(lp(hp(h[$0] + er[$0] * ge))) }
            let fo = Int(0.05 * S.rt * SR)
            for i in 0..<fo { o[len - 1 - i] = Float(Double(o[len - 1 - i]) * Double(i) / Double(fo)) }
            out.append(o)
        }
        // Niveau calé pour une voix : réverbération à 100 % = même énergie que la voix
        re.update(repeating: 0, count: n); im.update(repeating: 0, count: n)
        for i in 0..<len { re[i] = Double(out[0][i]); im[i] = Double(out[1][i]) }
        fft.run(re, im)
        var num = 0.0, den = 0.0
        for k in 1..<(n / 2) {
            let fr = Double(k) * SR / Double(n), j = n - k
            if fr < 80 || fr > 16_000 { continue }
            let i = TF.firstIndex { $0 >= fr } ?? TF.count - 1, w = pow(10, TL[i] / 10) / fr
            num += w * (re[k] * re[k] + im[k] * im[k] + re[j] * re[j] + im[j] * im[j]) / 4
            den += w
        }
        let g = 1 / sqrt(num / den)
        return Impulse(left: out[0].map { Float(Double($0) * g) }, right: out[1].map { Float(Double($0) * g) })
    }

    /// Convolution rapide, par blocs, stéréo en une seule FFT.
    private final class Wet {
        let step: Int
        private let n: Int, len: Int, fft: FFT, mem = Arena()
        private let hr, hi, re, im, tl, tr: UnsafeMutablePointer<Double>

        init(_ ir: Impulse) {
            len = ir.left.count
            n = StudioEngine.power(max(len * 2, 65_536))
            step = n - len + 1
            fft = FFT(n)
            hr = mem.doubles(n); hi = mem.doubles(n); re = mem.doubles(n); im = mem.doubles(n); tl = mem.doubles(len); tr = mem.doubles(len)
            for i in 0..<len { hr[i] = Double(ir.left[i]); hi[i] = Double(ir.right[i]) }
            fft.run(hr, hi)
        }

        func reset() { tl.update(repeating: 0, count: len); tr.update(repeating: 0, count: len) }

        func next(_ m: Int, _ source: (Int) -> Double) -> ([Float], [Float]) {
            re.update(repeating: 0, count: n); im.update(repeating: 0, count: n)
            if m > 0 {
                for i in 0..<m { re[i] = source(i) }
                fft.run(re, im)
                for k in 0..<n { let r = re[k] * hr[k] - im[k] * hi[k]; im[k] = re[k] * hi[k] + im[k] * hr[k]; re[k] = r }
                fft.run(re, im, inverse: true)
            }
            for i in 0..<(len - 1) {
                re[i] += tl[i]; im[i] += tr[i]
                tl[i] = re[step + i]; tr[i] = im[step + i]
            }
            return ((0..<step).map { Float(re[$0]) }, (0..<step).map { Float(im[$0]) })
        }
    }

    // MARK: Limiteur à crête vraie, avec anticipation

    private final class Limiter {
        static let look = 144, delay = 149
        private static let S = 512, M = 511
        /// Trois points intermédiaires entre deux échantillons.
        private static let OS: [Double] = (1...3).flatMap { p in
            (-5...6).map { t in
                let u = Double(t) - Double(p) / 4, s = Swift.abs(u) < 1e-9 ? 1 : sin(Double.pi * u) / (Double.pi * u)
                return s * (0.5 + 0.5 * cos(Double.pi * u / 6.5))
            }
        }
        private let mem = Arena()
        private let bl, br, hold, os: UnsafeMutablePointer<Double>
        private let ceil: Double, rel = 1 - exp(-1 / (0.09 * SR))
        private var i = 0, sum = Double(Limiter.look), env = 1.0, cnt = 0
        private(set) var least = 1.0

        init(_ ceil: Double) {
            self.ceil = ceil
            bl = mem.doubles(Self.S); br = mem.doubles(Self.S); hold = mem.doubles(Self.S, 1); os = mem.doubles(36)
            for (i, v) in Self.OS.enumerated() { os[i] = v }
        }

        func run(_ l: Double, _ r: Double) -> (Double, Double) {
            let M = Self.M, LA = Self.look
            bl[i & M] = l; br[i & M] = r
            // Crête entre échantillons, mesurée 6 échantillons en arrière
            var p = max(abs(bl[(i - 6) & M]), abs(br[(i - 6) & M]))
            if p > ceil * 0.5 {
                for h in 0..<3 {
                    var a = 0.0, b = 0.0
                    for t in 0..<12 { let q = (i - 11 + t) & M, w = os[h * 12 + t]; a += bl[q] * w; b += br[q] * w }
                    p = max(p, abs(a), abs(b))
                }
            }
            let g = p > ceil ? ceil / p : 1
            if g < 1, g <= env * 1.04 { if g < env { env = g }; cnt = LA } else if cnt > 0 { cnt -= 1 } else { env += (1 - env) * rel }
            sum += env - hold[(i - LA) & M]
            hold[i & M] = env
            let k = min(1, sum / Double(LA)), d = (i - LA - 5) & M
            if k < least { least = k }
            i += 1
            return (bl[d] * k, br[d] * k)
        }
    }

    // MARK: Rendu final : voix et salle, volume normalisé à −16 LUFS, crêtes à −1,2 dB

    private func mix(_ x: Samples, _ a: Int, _ b: Int, _ sound: StudioSound, _ progress: @escaping Progress,
                     _ sink: @escaping ([Float]) throws -> Void) throws -> StudioResult {
        let S = Hall.of(sound.space), wet = sound.amount > 0, gw = wet ? lin(-20 + 0.25 * sound.amount) : lin(-120), size = b - a
        let tail = wet ? Int(SR * min(S.rt * 1.05 + S.pre, 5)) : 2400, total = size + tail
        let cIn = Int(0.02 * SR), cOut = min(size, Int(0.25 * SR)), p = x.p
        /// La voix coupée, avec un fondu de 20 ms au début et de 250 ms à la fin.
        func src(_ i: Int) -> Double {
            var v = p[a + i]
            if i < cIn { v = Float(Double(v) * (Double(i) / Double(cIn))) }
            let left = size - 1 - i
            if left < cOut { v = Float(Double(v) * (Double(left) / Double(cOut))) }
            return Double(v)
        }
        func level(_ count: Int) -> Double { var m = Loudness(); for i in 0..<count { m.push(src(i)) }; return m.value }

        var hall: Wet?
        if wet {
            if impulse?.space != sound.space { impulse = (sound.space, Self.makeImpulse(sound.space)) }
            hall = Wet(impulse!.value)
        }
        let step = hall?.step ?? 65_536, short = Double(total) < SR * 150
        let at = exp(-1 / (0.02 * SR)), rt = exp(-1 / (0.25 * SR))
        var cache: [([Float], [Float])] = []

        func pass(_ p0: Double, _ only: Int, _ out: (Double, Double) throws -> Void) throws {
            hall?.reset()
            var env = 0.0, turn = 0
            for pos in stride(from: 0, to: only > 0 ? only : total, by: step) {
                var c: ([Float], [Float])?
                if let hall {
                    if turn < cache.count { c = cache[turn] } else {
                        c = hall.next(max(0, min(step, size - pos))) { src(pos + $0) }
                        if short { cache.append(c!) }
                    }
                }
                turn += 1
                for i in 0..<min(step, total - pos) {
                    let d = pos + i < size ? src(pos + i) : 0, q = abs(d)
                    env = q > env ? at * env + (1 - at) * q : rt * env + (1 - rt) * q
                    // La salle s'efface un peu sous la voix et s'ouvre aux pauses : les lettres restent nettes
                    guard let c else { try out(d, d); continue }
                    let k = gw * (1.12 - 0.4 * min(1, env * 8))
                    try out(d + Double(c.0[i]) * k, d + Double(c.1[i]) * k)
                }
                if only == 0 { try progress(p0 + (1 - p0) * Double(pos) / Double(total)) }
            }
        }

        // Volume visé. Prise longue : l'apport de la salle est mesuré sur un extrait, la voix sur toute la durée
        var before = Loudness()
        let part = short ? 0 : Int(SR) * 60
        try pass(0, part) { before.push($0, $1) }
        var gain = lin(-16 - before.value)
        if !short {
            let seen = min(size, (part + step - 1) / step * step)
            gain = lin(-16 - (level(size) + before.value - level(seen)))
        }

        let limiter = Limiter(lin(-1.2)), delay = Limiter.delay
        var result = StudioResult(), after = Loudness(), block: [Float] = [], n = 0, top = 0.0
        block.reserveCapacity(131_072)
        func out(_ l: Double, _ r: Double) throws {
            let (u, v) = limiter.run(l * gain, r * gain)
            n += 1
            if n <= delay || n - delay > total { return }
            after.push(u, v)
            let k = n - delay - 1, q = max(abs(u), abs(v)), z = min(899, Int(Double(k) / Double(total) * 900))
            if Float(q) > result.peaks[z] { result.peaks[z] = Float(q) }
            if q > top { top = q }
            block.append(Float(clamp(u, -1, 1))); block.append(Float(clamp(v, -1, 1)))
            if block.count == 131_072 { try sink(block); block.removeAll(keepingCapacity: true) }
        }
        try pass(short ? 0.4 : 0.1, 0, out)
        for _ in 0..<delay { try out(0, 0) }
        if !block.isEmpty { try sink(block) }
        result.duration = Double(total) / SR
        result.lufs = after.value
        result.peak = 20 * log10(top + 1e-9)
        result.limiter = -20 * log10(limiter.least)
        try progress(1)
        return result
    }
}
