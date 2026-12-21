package ch.byzoukine.hizb

import androidx.media3.common.C
import androidx.media3.common.Format
import androidx.media3.common.ParserException
import androidx.media3.common.util.ParsableByteArray
import androidx.media3.extractor.*

/** Lit un MP3 à débit variable avec notre table des positions : les sauts tombent juste, sans parcourir tout le fichier. */
class FrameExtractor(private val m: Media) : Extractor {
    private lateinit var out: TrackOutput
    private val scratch = ParsableByteArray(4); private val header = MpegAudioUtil.Header()
    private var ready = false; private var base = 0L; private var samples = 0L; private var left = 0; private var locked = false

    override fun sniff(input: ExtractorInput) = true
    override fun init(output: ExtractorOutput) {
        out = output.track(0, C.TRACK_TYPE_AUDIO); output.endTracks()
        output.seekMap(IndexSeekMap(LongArray(m.toc.size) { m.toc[it] }, LongArray(m.times.size) { (m.times[it] * 1e6).toLong() }, (m.dur * 1e6).toLong()))
    }
    override fun seek(position: Long, timeUs: Long) {
        val i = m.toc.indexOfLast { it <= position }.coerceAtLeast(0)
        base = if (position == 0L) 0 else (m.times[i] * 1e6).toLong()
        samples = 0; left = 0; locked = position != 0L
    }
    override fun read(input: ExtractorInput, seek: PositionHolder): Int {
        if (left == 0) {
            // Au tout début, on saute l'étiquette ID3 jusqu'à la première trame connue.
            if (!locked) { val skip = m.toc[0] - input.position; if (skip > 0) input.skipFully(skip.toInt()); locked = true }
            var lost = 0
            while (true) {
                input.resetPeekPosition()
                if (input.position >= m.b || !input.peekFully(scratch.data, 0, 4, true)) return Extractor.RESULT_END_OF_INPUT
                scratch.position = 0
                if (header.setForHeaderData(scratch.readInt())) break
                input.skipFully(1); if (++lost > 65_536) throw ParserException.createForMalformedContainer("trames perdues", null)
            }
            if (!ready) {
                out.format(Format.Builder().setSampleMimeType(header.mimeType).setMaxInputSize(MpegAudioUtil.MAX_FRAME_SIZE_BYTES).setChannelCount(header.channels).setSampleRate(header.sampleRate).build())
                ready = true
            }
            input.resetPeekPosition(); left = header.frameSize
        }
        val n = out.sampleData(input, left, true)
        if (n == C.RESULT_END_OF_INPUT) return Extractor.RESULT_END_OF_INPUT
        left -= n
        if (left > 0) return Extractor.RESULT_CONTINUE
        out.sampleMetadata(base + samples * 1_000_000 / header.sampleRate, C.BUFFER_FLAG_KEY_FRAME, header.frameSize, 0, null)
        samples += header.samplesPerFrame
        return Extractor.RESULT_CONTINUE
    }
    override fun release() {}
}
