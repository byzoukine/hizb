import AVFoundation

/// Mesure d'un enregistrement : où commence et finit la voix, et son volume moyen.
struct SoundProfile {
    let start: Double
    let end: Double
    /// Volume de la voix, en décibels.
    let level: Double

    /// `limit` n'analyse que les premières secondes : assez pour le volume d'un long fichier.
    static func measure(_ url: URL, limit: Double? = nil) async throws -> SoundProfile {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else {
            throw AppError("لا يحتوي هذا الملف على صوت.")
        }
        let length = try await track.load(.timeRange).duration.seconds
        return try await Task.detached(priority: .userInitiated) {
            try read(asset, track, length: length, limit: limit)
        }.value
    }

    /// L'endroit le plus calme autour de `time`, pour ne pas couper au milieu d'un mot.
    static func quietest(_ url: URL, near time: Double, radius: Double = 0.7) async throws -> Double {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return time }
        return try await Task.detached(priority: .userInitiated) {
            let range = CMTimeRange(start: CMTime(seconds: max(0, time - radius), preferredTimescale: 44_100),
                                    end: CMTime(seconds: time + radius, preferredTimescale: 44_100))
            let (first, e) = try scan(asset, track, range: range)
            guard e.count >= 5 else { return time }
            // Moyenne sur 100 ms, puis le creux le plus proche de l'instant donné.
            var places: [Double] = [], values: [Double] = []
            for i in 2..<(e.count - 2) {
                let sum: Double = e[i - 2] + e[i - 1] + e[i] + e[i + 1] + e[i + 2]
                places.append(first + (Double(i) + 0.5) * step)
                values.append(sum / 5)
            }
            let low: Double = values.min() ?? 0
            let ceiling: Double = low * 2 + 1e-9
            var best = time, gap = Double.infinity
            for i in places.indices where values[i] <= ceiling && abs(places[i] - time) < gap {
                best = places[i]
                gap = abs(best - time)
            }
            return best
        }.value
    }

    private static let rate = 16_000, window = 320
    private static let step = Double(window) / Double(rate)

    /// Énergie par tranche de 20 ms, et instant de la première.
    private static func scan(_ asset: AVAsset, _ track: AVAssetTrack, range: CMTimeRange?) throws -> (Double, [Double]) {
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        if let range { reader.timeRange = range }
        guard reader.startReading() else { throw reader.error ?? AppError("تعذرت قراءة الملف.") }
        var energies: [Double] = [], sum = 0.0, filled = 0, first: Double?
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
            if first == nil { first = CMSampleBufferGetPresentationTimeStamp(buffer).seconds }
            let bytes = CMBlockBufferGetDataLength(block)
            var samples = [Int16](repeating: 0, count: bytes / 2)
            CMBlockBufferCopyDataBytes(block, atOffset: 0, dataLength: samples.count * 2, destination: &samples)
            for s in samples {
                let x = Double(s) / 32_768
                sum += x * x
                filled += 1
                if filled == window { energies.append(sum / Double(window)); sum = 0; filled = 0 }
            }
        }
        if reader.status == .failed { throw reader.error ?? AppError("تعذرت قراءة الملف.") }
        return (first ?? range?.start.seconds ?? 0, energies)
    }

    private static func read(_ asset: AVAsset, _ track: AVAssetTrack, length: Double, limit: Double?) throws -> SoundProfile {
        let range = limit.map { CMTimeRange(start: .zero, duration: CMTime(seconds: $0, preferredTimescale: 600)) }
        let energies = try scan(asset, track, range: range).1
        let loud = energies.sorted()
        guard !loud.isEmpty else { throw AppError("لا يحتوي هذا الملف على صوت.") }
        let reference = loud[Int(Double(loud.count - 1) * 0.9)]
        guard reference > 1e-9 else { throw AppError("هذا الملف صامت.") }

        // La voix : tout ce qui n'est pas 25 dB sous les moments forts.
        let voiced = energies.filter { $0 > reference / 316 }
        let level = 10 * log10(voiced.reduce(0, +) / Double(voiced.count))
        // Le silence : 35 dB plus bas. On garde une marge, plus longue à la fin pour laisser mourir l'écho.
        let floor = reference / 3_162
        let first = Double(energies.firstIndex { $0 > floor } ?? 0) * step
        let last = Double((energies.lastIndex { $0 > floor } ?? energies.count - 1) + 1) * step
        return SoundProfile(start: max(0, first - 0.12), end: min(length, last + 0.35), level: level)
    }
}
