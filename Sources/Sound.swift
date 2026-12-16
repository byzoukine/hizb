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

    private static func read(_ asset: AVAsset, _ track: AVAssetTrack, length: Double, limit: Double?) throws -> SoundProfile {
        let rate = 16_000, window = 320
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false,
        ])
        output.alwaysCopiesSampleData = false
        reader.add(output)
        if let limit { reader.timeRange = CMTimeRange(start: .zero, duration: CMTime(seconds: limit, preferredTimescale: 600)) }
        guard reader.startReading() else { throw reader.error ?? AppError("تعذرت قراءة الملف.") }

        // Énergie par tranche de 20 ms.
        var energies: [Double] = [], sum = 0.0, filled = 0
        while let buffer = output.copyNextSampleBuffer(), let block = CMSampleBufferGetDataBuffer(buffer) {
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
        let loud = energies.sorted()
        guard !loud.isEmpty else { throw AppError("لا يحتوي هذا الملف على صوت.") }
        let reference = loud[Int(Double(loud.count - 1) * 0.9)]
        guard reference > 1e-9 else { throw AppError("هذا الملف صامت.") }

        // La voix : tout ce qui n'est pas 25 dB sous les moments forts.
        let voiced = energies.filter { $0 > reference / 316 }
        let level = 10 * log10(voiced.reduce(0, +) / Double(voiced.count))
        // Le silence : 35 dB plus bas. On garde une marge, plus longue à la fin pour laisser mourir l'écho.
        let floor = reference / 3_162, step = Double(window) / Double(rate)
        let first = Double(energies.firstIndex { $0 > floor } ?? 0) * step
        let last = Double((energies.lastIndex { $0 > floor } ?? energies.count - 1) + 1) * step
        return SoundProfile(start: max(0, first - 0.12), end: min(length, last + 0.35), level: level)
    }
}
