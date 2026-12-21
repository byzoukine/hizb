package ch.byzoukine.hizb

import android.net.Uri
import android.util.Base64
import androidx.media3.common.C
import androidx.media3.datasource.*
import androidx.media3.datasource.cache.CacheDataSource
import androidx.media3.common.PlaybackException

/** Présente plusieurs portions de fichiers MP3 comme un seul fichier continu, en ligne, en cache ou sur le téléphone. */
class SliceSource(private val http: DataSource.Factory, private val file: DataSource.Factory) : BaseDataSource(true) {
    private var slices = emptyList<Slice>(); private var uri: Uri? = null
    private var index = 0; private var up: DataSource? = null; private var left = 0L; private var total = 0L; private var opened = false

    override fun open(spec: DataSpec): Long {
        transferInitializing(spec)
        uri = spec.uri; slices = decode(spec.uri)
        var skip = spec.position; index = 0
        val size = slices.sumOf { it.size }
        if (skip > size) throw DataSourceException(PlaybackException.ERROR_CODE_IO_READ_POSITION_OUT_OF_RANGE)
        while (index < slices.size && skip >= slices[index].size) { skip -= slices[index].size; index++ }
        total = if (spec.length != C.LENGTH_UNSET.toLong()) minOf(spec.length, size - spec.position) else size - spec.position
        if (index < slices.size && total > 0) next(skip)
        opened = true; transferStarted(spec)
        return total
    }
    private fun next(skip: Long) {
        val s = slices[index]
        val d = (if (s.src.startsWith("http")) http else file).createDataSource()
        up = d; left = s.size - skip
        d.open(DataSpec.Builder().setUri(if (s.src.startsWith("http")) Uri.parse(s.src) else Uri.fromFile(java.io.File(s.src))).setPosition(s.from + skip).setLength(left).build())
    }
    override fun read(buffer: ByteArray, offset: Int, length: Int): Int {
        if (length == 0) return 0
        if (total == 0L) return C.RESULT_END_OF_INPUT
        if (left == 0L) { up?.close(); up = null; index++; if (index >= slices.size) return C.RESULT_END_OF_INPUT; next(0) }
        val n = up!!.read(buffer, offset, minOf(length.toLong(), left, total).toInt())
        if (n < 0) throw DataSourceException(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED)
        left -= n; total -= n; bytesTransferred(n)
        return n
    }
    override fun getUri() = uri
    override fun close() { try { up?.close() } finally { up = null; if (opened) { opened = false; transferEnded() } } }

    companion object {
        fun encode(s: List<Slice>): Uri = Uri.parse("slice:///" + Base64.encodeToString(s.joinToString("\n") { "${it.src}|${it.from}|${it.to}" }.toByteArray(), Base64.URL_SAFE or Base64.NO_WRAP or Base64.NO_PADDING))
        fun decode(u: Uri) = String(Base64.decode(u.path!!.drop(1), Base64.URL_SAFE)).split("\n").map { l -> val p = l.split("|"); Slice(p[0], p[1].toLong(), p[2].toLong()) }
        fun factory(): DataSource.Factory {
            val http = DefaultHttpDataSource.Factory().setUserAgent(Library.AGENT).setAllowCrossProtocolRedirects(true).setConnectTimeoutMs(15_000).setReadTimeoutMs(20_000)
            val cached = CacheDataSource.Factory().setCache(Library.cache).setUpstreamDataSourceFactory(http).setFlags(CacheDataSource.FLAG_IGNORE_CACHE_ON_ERROR)
            return DataSource.Factory { SliceSource(cached, FileDataSource.Factory()) }
        }
    }
}
