package ch.byzoukine.hizb

import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import java.io.File
import java.nio.ByteOrder
import kotlin.math.abs
import kotlin.math.log10

/** Mesure d'un fichier de l'utilisateur : où commence et finit la voix, et son volume moyen. */
class Sound(val start: Double, val end: Double, val level: Double) {
    companion object {
        private const val STEP = 0.02

        fun measure(f: File): Sound {
            val e = energies(f, null)
            if (e.second.isEmpty()) throw AppError("لا يحتوي هذا الملف على صوت.")
            val v = e.second; val ref = v.sorted()[((v.size - 1) * 0.9).toInt()]
            if (ref < 1e-9) throw AppError("هذا الملف صامت.")
            val voiced = v.filter { it > ref / 316 }
            val first = v.indexOfFirst { it > ref / 3162 } * STEP; val last = (v.indexOfLast { it > ref / 3162 } + 1) * STEP
            return Sound(maxOf(0.0, first - 0.12), minOf(v.size * STEP, last + 0.35), 10 * log10(voiced.average()))
        }

        /** L'endroit le plus calme autour de `t`, pour ne pas couper au milieu d'un mot. */
        fun quietest(f: File, t: Double, radius: Double = 0.7): Double = runCatching {
            val (first, e) = energies(f, maxOf(0.0, t - radius)..(t + radius))
            if (e.size < 5) return t
            val places = (2 until e.size - 2).map { first + (it + 0.5) * STEP }
            val values = (2 until e.size - 2).map { i -> (i - 2..i + 2).sumOf { e[it] } / 5 }
            val low = values.min() * 2 + 1e-9
            places.indices.filter { values[it] <= low }.minByOrNull { abs(places[it] - t) }?.let { places[it] } ?: t
        }.getOrDefault(t)

        /** Énergie par tranche de 20 ms, et instant de la première. */
        private fun energies(f: File, range: ClosedFloatingPointRange<Double>?): Pair<Double, List<Double>> {
            val x = MediaExtractor(); var codec: MediaCodec? = null
            try {
                try { x.setDataSource(f.path) } catch (e: Exception) { throw AppError("تعذرت قراءة الملف.") }
                val track = (0 until x.trackCount).firstOrNull { x.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                    ?: throw AppError("لا يحتوي هذا الملف على صوت.")
                x.selectTrack(track)
                val format = x.getTrackFormat(track)
                if (range != null) x.seekTo((range.start * 1e6).toLong(), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
                val c = MediaCodec.createDecoderByType(format.getString(MediaFormat.KEY_MIME)!!); codec = c
                c.configure(format, null, null, 0); c.start()
                var rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE); var ch = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT); var float = false
                val out = ArrayList<Double>(); var sum = 0.0; var filled = 0; var first = -1.0; var fed = false; var done = false
                val info = MediaCodec.BufferInfo(); var idle = 0
                while (!done && idle < 500) {
                    if (!fed) {
                        val i = c.dequeueInputBuffer(5000)
                        if (i >= 0) {
                            val n = x.readSampleData(c.getInputBuffer(i)!!, 0)
                            if (n < 0 || (range != null && x.sampleTime / 1e6 > range.endInclusive)) { c.queueInputBuffer(i, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM); fed = true }
                            else { c.queueInputBuffer(i, 0, n, x.sampleTime, 0); x.advance() }
                        }
                    }
                    val o = c.dequeueOutputBuffer(info, 5000)
                    if (o == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                        val g = c.outputFormat; rate = g.getInteger(MediaFormat.KEY_SAMPLE_RATE); ch = g.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
                        float = g.containsKey(MediaFormat.KEY_PCM_ENCODING) && g.getInteger(MediaFormat.KEY_PCM_ENCODING) == AudioFormat.ENCODING_PCM_FLOAT
                    } else if (o >= 0) {
                        idle = 0
                        if (info.size > 0) {
                            val b = c.getOutputBuffer(o)!!; b.position(info.offset); b.limit(info.offset + info.size); b.order(ByteOrder.nativeOrder())
                            val window = (rate * STEP).toInt()
                            if (first < 0) first = info.presentationTimeUs / 1e6
                            fun add(v: Double) { sum += v * v; if (++filled == window) { out += sum / window; sum = 0.0; filled = 0 } }
                            if (float) { val s = b.asFloatBuffer(); while (s.remaining() >= ch) { var m = 0.0; repeat(ch) { m += s.get() }; add(m / ch) } }
                            else { val s = b.asShortBuffer(); while (s.remaining() >= ch) { var m = 0.0; repeat(ch) { m += s.get() / 32768.0 }; add(m / ch) } }
                        }
                        c.releaseOutputBuffer(o, false)
                        if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) done = true
                    } else idle++
                }
                return maxOf(first, 0.0) to out
            } catch (e: AppError) { throw e
            } catch (e: Exception) { throw AppError("تعذرت قراءة الملف.")
            } finally { runCatching { codec?.stop() }; runCatching { codec?.release() }; x.release() }
        }
    }
}
