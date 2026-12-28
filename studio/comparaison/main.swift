// Passe un enregistrement dans le moteur Swift de l'app, avec les mêmes arguments que studio/reference.mjs.
import Foundation

struct AppError: LocalizedError {
    let errorDescription: String?
    init(_ text: String) { errorDescription = text }
}

let args = CommandLine.arguments
let data = try Data(contentsOf: URL(fileURLWithPath: args[1])), count = data.count / 4
let input = try Samples(count: count)
_ = data.copyBytes(to: UnsafeMutableBufferPointer(start: input.p, count: count))
var sound = StudioSound()
sound.space = StudioSound.Space(rawValue: args[3])!
sound.amount = Double(args[4])!
sound.warm = Double(args[5])!
sound.clear = Double(args[6])!
sound.clean = Int(args[7])
let started = Date()
let engine = try StudioEngine(input, silence: Double(args[8])!)
let a = engine.analysis
var pcm = Data()
let r = try engine.render(sound, from: a.start, to: a.end) { block in
    for s in block {
        let v = Int32((Double(s) * 8_388_607 + 0.5).rounded(.down))
        pcm.append(UInt8(truncatingIfNeeded: v)); pcm.append(UInt8(truncatingIfNeeded: v >> 8)); pcm.append(UInt8(truncatingIfNeeded: v >> 16))
    }
}
// Même longueur d'en-tête que le WAV de référence : 44 octets.
try (Data(count: 44) + pcm).write(to: URL(fileURLWithPath: args[2]))
print("{\"snr\":\(a.snr),\"start\":\(a.start),\"end\":\(a.end),\"bandwidth\":\(a.bandwidth),\"peak\":\(a.peak),\"clip\":\(a.clip),\"duree\":\(r.duration),\"lufs\":\(r.lufs),\"crete\":\(r.peak),\"limiteur\":\(r.limiter),\"secondes\":\(Date().timeIntervalSince(started))}")
