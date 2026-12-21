package ch.byzoukine.hizb

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.Uri
import android.os.StatFs
import android.provider.OpenableColumns
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.PlaybackException
import androidx.media3.database.StandaloneDatabaseProvider
import androidx.media3.datasource.cache.LeastRecentlyUsedCacheEvictor
import androidx.media3.datasource.cache.SimpleCache
import kotlinx.coroutines.*
import java.io.File
import java.io.IOException
import java.io.RandomAccessFile
import java.net.HttpURLConnection
import java.net.URL
import java.util.UUID

class AppError(message: String) : IOException(message)

/** Un fichier à télécharger : une ou plusieurs portions, mises bout à bout. */
class Need(val parts: List<Triple<String, LongRange, Long>>, val dest: File) { val size = parts.sumOf { it.second.last - it.second.first + 1 } }
class Batch(val group: String, val title: String, val needs: List<Need>) { val size = needs.sumOf { it.size } }
data class Progress(val group: String, val title: String, val done: Int, val total: Int, val part: Float, val waiting: Boolean = false) {
    val all get() = (done + part) / maxOf(total, 1)
}

/** Cheikh choisi, fichiers gardés sur le téléphone, morceaux de l'utilisateur, connexion. */
object Library {
    private lateinit var app: Context
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    lateinit var cache: SimpleCache private set
    const val CACHE_LIMIT = 1_000_000_000L

    var reciter by mutableStateOf<Reciter?>(null); private set
    val selected get() = reciter ?: Catalog.reciters[0]
    /** Hizbs téléchargés du cheikh choisi. */
    var hizbs by mutableStateOf<Set<Int>>(emptySet()); private set
    /** Fichiers téléchargés des collections. */
    var kept by mutableStateOf<Set<String>>(emptySet()); private set
    var mine by mutableStateOf<List<Passage>>(emptyList()); private set
    /** Débuts de hizb donnés par l'utilisateur pour un enregistrement en ligne. */
    var cuts by mutableStateOf<Map<String, Map<Int, Double>>>(emptyMap()); private set
    var online by mutableStateOf(false); private set
    var message by mutableStateOf<String?>(null)
    var progress by mutableStateOf<Progress?>(null); private set
    var queue by mutableStateOf<List<Batch>>(emptyList()); private set
    /** Fichier en cours de téléchargement. */
    var fetching by mutableStateOf<String?>(null); private set
    private var job: Job? = null

    private val root get() = File(app.filesDir, "audio")
    fun hizbFile(r: Reciter, h: Int) = File(root, "${r.id}/${two(h)}.mp3")
    fun mediaFile(key: String) = File(root, "media/${key.replace(':', '-')}.mp3")
    fun mineFile(p: Passage) = File(root, "mine/${p.file}")

    fun load(c: Context) {
        app = c
        cache = SimpleCache(File(c.cacheDir, "ecoute"), LeastRecentlyUsedCacheEvictor(CACHE_LIMIT), StandaloneDatabaseProvider(c))
        reciter = Store.p.getString("reciter", null)?.let { id -> Catalog.reciters.firstOrNull { it.id == id } }
        mine = Store.read<List<Passage>>("mine") ?: emptyList()
        cuts = Store.read<Map<String, Map<Int, Double>>>("cuts") ?: emptyMap()
        scan()
        val cm = c.getSystemService(ConnectivityManager::class.java)
        online = cm.activeNetwork != null
        cm.registerDefaultNetworkCallback(object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(network: Network) { main.launch { online = true; Engine.networkChanged(true) } }
            override fun onLost(network: Network) { main.launch { online = false; Engine.networkChanged(false) } }
        })
    }

    private fun scan() {
        hizbs = (1..60).filter { hizbFile(selected, it).exists() }.toSet()
        kept = (Catalog.haram + Catalog.dakheel).mapNotNull { it.media }.toSet().filter { mediaFile(it).exists() }.toSet()
    }

    fun select(r: Reciter) {
        if (r.id == reciter?.id) return
        if (reciter != null) Engine.stop()
        reciter = r
        Store.p.edit().putString("reciter", r.id).apply()
        scan()
    }

    // Passages

    fun passage(id: String): Passage? = mine.firstOrNull { it.id == id } ?: Catalog.byId[id]?.let { p -> cuts[id]?.let { p.copy(cuts = p.cuts + it) } ?: p }

    /** Morceaux qui peuvent entrer dans le tirage maintenant : hors ligne, seulement ceux déjà sur le téléphone. */
    fun candidates(): List<Passage> {
        val out = ArrayList<Passage>(); val mixes = selected.mixes
        for (p in mine) {
            if (p.group == Catalog.dakheelName) { if (mixes && Store.dakheelDraw) out += p } else if (Store.mineDraw) out += p
        }
        if (mixes) {
            if (Store.dakheelDraw) Catalog.dakheel.mapNotNullTo(out) { passage(it.id) }
            if (Store.haramDraw) Catalog.haram.mapNotNullTo(out) { passage(it.id) }
        }
        return out
    }

    /** Fichier entier d'une collection, sur le téléphone ou en ligne. */
    fun whole(key: String) = Slice(mediaFile(key).let { if (it.exists()) it.path else Catalog.url(key) }, 0, Catalog.media[key]!!.size)
    /** Ce que demande un passage : sa portion exacte si le débit est constant, sinon le fichier entier. */
    fun needs(p: Passage, start: Double, end: Double) = if (Catalog.media[p.media!!]!!.rate > 0) slice(p, start, end) else whole(p.media)

    /** Portion d'un passage de collection, dans son fichier ou en ligne. */
    fun slice(p: Passage, start: Double, end: Double): Slice {
        val m = Catalog.media[p.media!!]!!; val f = mediaFile(p.media)
        val a = (m.a + start * m.rate).toLong().coerceIn(m.a, m.b); val b = (m.a + end * m.rate).toLong().coerceIn(a, m.b)
        return Slice(if (f.exists()) f.path else Catalog.url(p.media), a, b)
    }
    fun ready(s: List<Slice>) = online || s.all { !it.src.startsWith("http") || cache.isCached(it.src, it.from, it.size) }

    suspend fun addMine(uri: Uri?, temp: File?, name: String, from: Int, to: Int, group: String? = null, source: String? = null): Passage {
        val id = UUID.randomUUID().toString()
        val ext = (temp?.name ?: fileName(uri!!)).substringAfterLast('.', "mp3").lowercase().take(5)
        val dest = File(root, "mine/$id.$ext")
        val sound = withContext(Dispatchers.IO) {
            dest.parentFile!!.mkdirs()
            try {
                if (temp != null) { if (!temp.renameTo(dest)) temp.copyTo(dest, true) }
                else app.contentResolver.openInputStream(uri!!)?.use { i -> dest.outputStream().use { i.copyTo(it) } } ?: throw AppError("تعذر فتح الملف.")
                Sound.measure(dest)
            } catch (e: Throwable) { dest.delete(); throw e }
        }
        val p = Passage(id, name, from, to, sound.start, sound.end, sound.level, group = group, file = dest.name, source = source)
        mine = mine + p; Store.write("mine", mine)
        Engine.forgetNext()
        return p
    }
    fun fileName(uri: Uri): String = runCatching {
        app.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
    }.getOrNull() ?: uri.lastPathSegment ?: "mp3"

    fun deleteMine(p: Passage) {
        if (Engine.uses(p.id)) Engine.stop()
        mine = mine - p; Store.write("mine", mine)
        mineFile(p).delete(); Engine.forgetNext()
    }

    suspend fun setCut(id: String, hizb: Int, at: Double?) {
        val p = passage(id) ?: return
        var t = at
        if (t != null && p.file != null) t = withContext(Dispatchers.IO) { Sound.quietest(mineFile(p), at!!) }
        if (t != null) {
            val before = p.cuts.filter { it.key < hizb }.values.maxOrNull() ?: p.start
            val after = p.cuts.filter { it.key > hizb }.values.minOrNull() ?: p.end
            if (t <= before + 1 || t >= after - 1) throw AppError("هذه اللحظة يجب أن تكون بين ${clock(before)} و${clock(after)}.")
        }
        val c = if (t == null) p.cuts - hizb else p.cuts + (hizb to t)
        if (p.file != null) { mine = mine.map { if (it.id == id) it.copy(cuts = c) else it }; Store.write("mine", mine) }
        else { cuts = cuts + (id to c); Store.write("cuts", cuts) }
        Engine.forgetNext()
    }

    // Téléchargements

    fun hizbBatch(list: Collection<Int>, title: String): Batch {
        val r = selected
        return Batch("rec:${r.id}", title, list.sorted().filter { !hizbFile(r, it).exists() }.map { h ->
            Need(r.cut(h).parts.map { Triple(r.url(it.s), it.from until it.to, it.size) }, hizbFile(r, h))
        })
    }
    fun mediaBatch(group: String, title: String, keys: Collection<String>) = Batch(group, title, keys.distinct().filter { it !in kept }.map { k ->
        val m = Catalog.media[k]!!
        Need(listOf(Triple(Catalog.url(k), 0L until m.size, m.size)), mediaFile(k))
    })
    fun busy(group: String) = progress?.group == group || queue.any { it.group == group }

    fun download(b: Batch) {
        val asked = (queue.flatMap { it.needs } + (current?.needs ?: emptyList())).map { it.dest.path }.toSet()
        val batch = Batch(b.group, b.title, b.needs.filter { it.dest.path !in asked })
        if (batch.needs.isEmpty()) return
        val free = StatFs(app.filesDir.path).availableBytes
        val need = batch.size + queue.sumOf { it.size }
        if (free < need + 300_000_000) { message = "المساحة غير كافية: يلزم ${megas(need)}، والمتاح ${megas(free)} فقط."; return }
        if (!online) { message = "لا يوجد اتصال بالإنترنت للتنزيل."; return }
        queue = queue + batch
        if (job?.isActive != true) start()
    }
    private var current: Batch? = null
    val downloading get() = job?.isActive == true

    private fun start() {
        job = main.launch(start = CoroutineStart.DEFAULT) {
            try {
                yield()
                while (queue.isNotEmpty()) {
                    val b = queue.first(); current = b; queue = queue.drop(1)
                    for ((i, n) in b.needs.withIndex()) {
                        fetching = n.dest.path
                        progress = Progress(b.group, b.title, i, b.needs.size, 0f)
                        fetch(n) { f, waiting -> progress = Progress(b.group, b.title, i, b.needs.size, f, waiting) }
                        scan(); Engine.forgetNext()
                    }
                }
            } catch (e: CancellationException) { throw e
            } catch (e: Throwable) {
                queue = emptyList()
                message = "توقف التنزيل. " + (if (e is AppError) e.message else "تحقق من الاتصال، ثم أعد المحاولة ليكمل من حيث توقف.")
            } finally {
                current = null; job = null; fetching = null; progress = null
                scan()
            }
        }
        runCatching { DownloadService.start(app) }
    }
    fun stopDownloads() { queue = emptyList(); job?.cancel() }

    /** Écrit dans un fichier provisoire, qui reste pour reprendre après une coupure. */
    private suspend fun fetch(n: Need, report: (Float, Boolean) -> Unit) = withContext(Dispatchers.IO) {
        n.dest.parentFile!!.mkdirs()
        val part = File(n.dest.path + ".part"); var fails = 0; var shown = 0L
        if (part.length() > n.size) part.delete()
        RandomAccessFile(part, "rw").use { out ->
            while (out.length() < n.size) {
                ensureActive()
                val have = out.length(); out.seek(have)
                var skip = have
                val (url, range, size) = n.parts.first { p -> val l = p.second.last - p.second.first + 1; if (skip < l) true else { skip -= l; false } }
                try {
                    open(url, range.first + skip, range.last, size) { c ->
                        val buf = ByteArray(64 * 1024); var left = range.last - range.first + 1 - skip
                        c.inputStream.use { i ->
                            while (left > 0) {
                                ensureActive()
                                val r = i.read(buf, 0, minOf(buf.size.toLong(), left).toInt())
                                if (r < 0) throw IOException("fin")
                                out.write(buf, 0, r); left -= r; fails = 0
                                val now = System.currentTimeMillis()
                                if (now - shown > 200) { shown = now; val f = out.filePointer.toFloat() / n.size; withContext(Dispatchers.Main) { report(f, false) } }
                            }
                        }
                    }
                } catch (e: CancellationException) { throw e
                } catch (e: AppError) { part.delete(); throw e
                } catch (e: IOException) {
                    if (++fails > 40) throw e
                    withContext(Dispatchers.Main) { report(out.length().toFloat() / n.size, true) }
                    delay(minOf(1000L * fails, 15_000L))
                }
            }
        }
        if (part.length() != n.size || !part.renameTo(n.dest)) { part.delete(); throw IOException("fichier incomplet") }
    }

    /** `size` : taille connue du fichier. Si elle a changé en ligne, nos repères ne vaudraient plus rien. */
    private inline fun open(url: String, from: Long, to: Long, size: Long, use: (HttpURLConnection) -> Unit) {
        val c = URL(url).openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 15_000; c.readTimeout = 30_000
            c.setRequestProperty("User-Agent", AGENT); c.setRequestProperty("Accept-Encoding", "identity")
            c.setRequestProperty("Range", "bytes=$from-$to")
            when (c.responseCode) {
                206 -> if (c.getHeaderField("Content-Range")?.endsWith("/$size") != true) throw AppError("تغيّر الملف على الموقع.")
                200 -> { if (c.contentLengthLong != size) throw AppError("تغيّر الملف على الموقع."); if (from > 0) c.inputStream.skipFully(from) }
                404, 410, 403 -> throw AppError("الملف غير متوفر الآن.")
                else -> throw IOException("code ${c.responseCode}")
            }
            use(c)
        } finally { c.disconnect() }
    }
    private fun java.io.InputStream.skipFully(n: Long) { var left = n; val b = ByteArray(64 * 1024); while (left > 0) { val r = read(b, 0, minOf(left, b.size.toLong()).toInt()); if (r < 0) throw IOException("fin"); left -= r } }
    const val AGENT = "Mozilla/5.0 (Android) Hizb"

    /** Un enregistrement non classé, téléchargé pour que l'utilisateur en donne les versets. */
    suspend fun fetchUnsorted(r: Recording): File = withContext(Dispatchers.IO) {
        val tmp = File(app.cacheDir, "classer-${r.u}.mp3")
        if (tmp.exists()) return@withContext tmp
        val part = File(tmp.path + ".part")
        val c = URL(Catalog.url(r.u)).openConnection() as HttpURLConnection
        try {
            c.connectTimeout = 15_000; c.readTimeout = 30_000; c.setRequestProperty("User-Agent", AGENT); c.setRequestProperty("Accept-Encoding", "identity")
            if (c.responseCode != 200) throw AppError("الملف غير متوفر الآن.")
            val n = c.contentLengthLong
            c.inputStream.use { i -> part.outputStream().use { o -> val b = ByteArray(65536); while (true) { ensureActive(); val k = i.read(b); if (k < 0) break; o.write(b, 0, k) } } }
            if (n > 0 && part.length() != n) throw IOException("fin")
            part.renameTo(tmp); tmp
        } finally { c.disconnect(); part.delete() }
    }

    fun deleteMedia(key: String) { if (Engine.usesMedia(key)) Engine.stop(); mediaFile(key).delete(); scan(); Engine.forgetNext() }
    fun size(r: Reciter) = (1..60).sumOf { hizbFile(r, it).length() }
    fun deleteHizb(h: Int) { if (Engine.hizb == h) Engine.stop(); hizbFile(selected, h).delete(); scan(); Engine.forgetNext() }
    fun deleteAudio(r: Reciter) { if (r.id == reciter?.id) Engine.stop(); File(root, r.id).deleteRecursively(); scan() }
}
