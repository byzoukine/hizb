package ch.byzoukine.hizb

import android.content.Context
import android.net.Uri
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableDoubleStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.media3.common.AudioAttributes
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.exoplayer.DefaultLoadControl
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.ClippingMediaSource
import androidx.media3.exoplayer.source.MediaSource
import androidx.media3.exoplayer.source.ProgressiveMediaSource
import androidx.media3.exoplayer.upstream.DefaultLoadErrorHandlingPolicy
import androidx.media3.extractor.DefaultExtractorsFactory
import androidx.media3.extractor.ExtractorsFactory
import androidx.media3.extractor.mp3.Mp3Extractor
import kotlinx.coroutines.*
import kotlinx.serialization.Serializable
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.random.Random

/** Un morceau de la lecture : la récitation choisie, ou un passage. */
@Serializable data class Piece(val passage: String? = null, val from: Int, val to: Int)

/** Place dans la tournée. */
@Serializable data class Tour(
    val hizb: Int = 1, val time: Double = 0.0, val verse: Int = 1, val plan: List<Piece> = emptyList(),
    val done: Set<Int> = emptySet(), val scope: Set<Int> = (1..60).toSet(), val rounds: Int = 0, val recitation: String = "",
) {
    val doneCount get() = done.count { it in scope }
    fun next(after: Int) = (1..60).map { (after - 1 + it) % 60 + 1 }.firstOrNull { it in scope && it !in done }
}
class Span(val piece: Piece, val start: Double, val length: Double, val volume: Float)
private class Loaded(val gen: Int, val hizb: Int, val spans: List<Span>)

/** Le lecteur. Une liste ExoPlayer contient les morceaux du hizb en cours, puis ceux du suivant, préparés à l'avance. */
object Engine : Player.Listener {
    private lateinit var app: Context
    private val main = CoroutineScope(SupervisorJob() + Dispatchers.Main.immediate)
    var tour by mutableStateOf(Tour()); private set
    var hizb by mutableStateOf<Int?>(null); private set
    var inTour by mutableStateOf(true); private set
    var playing by mutableStateOf(false); private set
    var buffering by mutableStateOf(false); private set
    var time by mutableDoubleStateOf(0.0); private set
    var duration by mutableDoubleStateOf(0.0); private set
    var repeats by mutableStateOf(false); private set
    var stats by mutableStateOf(Stats()); private set
    var spans by mutableStateOf<List<Span>>(emptyList()); private set
    /** Prévient la notification et le widget d'un changement. */
    var onChange: (() -> Unit)? = null

    private var gen = 0
    /** Change à chaque nouveau hizb chargé. */
    val reading get() = now?.gen ?: 0
    private var now: Loaded? = null
    private var next: Loaded? = null
    private var ticker: Job? = null
    private var lastSave = 0L; private var lastStats = 0L
    private var broken = false
    private var shownSurah = 0

    fun load(c: Context) {
        app = c
        tour = Store.read<Tour>("tour") ?: Tour()
        stats = Store.read<Stats>("stats") ?: Stats()
    }

    val exo: ExoPlayer by lazy {
        ExoPlayer.Builder(app)
            .setAudioAttributes(AudioAttributes.Builder().setUsage(C.USAGE_MEDIA).setContentType(C.AUDIO_CONTENT_TYPE_MUSIC).build(), true)
            .setHandleAudioBecomingNoisy(true).setWakeMode(C.WAKE_MODE_NETWORK)
            .setLoadControl(DefaultLoadControl.Builder().setBufferDurationsMs(60_000, 240_000, 1_500, 3_000).setPrioritizeTimeOverSizeThresholds(true).build())
            .build().also { it.addListener(this) }
    }
    private val retry = DefaultLoadErrorHandlingPolicy(5)
    private val online by lazy {
        ProgressiveMediaSource.Factory(SliceSource.factory(), ExtractorsFactory { arrayOf(Mp3Extractor(Mp3Extractor.FLAG_ENABLE_CONSTANT_BITRATE_SEEKING_ALWAYS)) })
            .setLoadErrorHandlingPolicy(retry)
    }
    private val local by lazy {
        ProgressiveMediaSource.Factory(DefaultDataSource.Factory(app), DefaultExtractorsFactory().setMp3ExtractorFlags(Mp3Extractor.FLAG_ENABLE_INDEX_SEEKING).setConstantBitrateSeekingEnabled(true))
    }
    private val wholeM4a by lazy { ProgressiveMediaSource.Factory(SliceSource.factory(), DefaultExtractorsFactory()).setLoadErrorHandlingPolicy(retry) }
    fun source(slices: List<Slice>, id: String): MediaSource = online.createMediaSource(MediaItem.Builder().setMediaId(id).setUri(SliceSource.encode(slices)).build())
    fun source(p: Passage, start: Double, end: Double, id: String): MediaSource =
        if (p.media != null) {
            val m = Catalog.media[p.media]!!
            if (m.rate > 0) source(listOf(Library.slice(p, start, end)), id)
            else {
                // Débit variable ou M4A : fichier entier, coupé à l'instant exact.
                val f = if (m.toc.isEmpty()) wholeM4a else ProgressiveMediaSource.Factory(SliceSource.factory(), ExtractorsFactory { arrayOf(FrameExtractor(m)) }).setLoadErrorHandlingPolicy(retry)
                ClippingMediaSource(f.createMediaSource(MediaItem.Builder().setMediaId(id).setUri(SliceSource.encode(listOf(Library.whole(p.media)))).build()), (start * 1e6).toLong(), (end * 1e6).toLong())
            }
        } else ClippingMediaSource(local.createMediaSource(MediaItem.Builder().setMediaId(id).setUri(Uri.fromFile(Library.mineFile(p))).build()), (start * 1e6).toLong(), (end * 1e6).toLong())

    // Composition

    private fun baseSlices(h: Int, from: Int, to: Int): List<Slice> {
        val r = Library.selected; val f = Library.hizbFile(r, h)
        return r.slices(h, from, to, if (f.exists()) f.path else null)
    }
    private fun available(p: Piece, h: Int): Boolean {
        val id = p.passage ?: return Library.ready(baseSlices(h, p.from, p.to))
        val x = Library.passage(id) ?: return false; val s = x.slice(p.from, p.to) ?: return false
        return if (x.media != null) Library.ready(listOf(Library.needs(x, s.first, s.second))) else Library.mineFile(x).exists()
    }

    /** Suite des morceaux d'un hizb : à chaque passage possible, tirage au sort entre la récitation et les enregistrements. */
    fun makePlan(h: Int, first: Int? = null, tourMode: Boolean = inTour): List<Piece> {
        val range = Quran.bounds(h); val starting = HashMap<Int, MutableList<Piece>>()
        for (p in Library.candidates()) for (part in p.segments) {
            if (part.first !in range) continue
            // Dans la khatma, un morceau qui déborde ne doit pas sortir du محفوظ.
            if (tourMode && part.last > range.last && (h + 1..Quran.hizbOf(part.last)).any { it !in tour.scope }) continue
            starting.getOrPut(part.first) { ArrayList() } += Piece(p.id, part.first, part.last)
        }
        val plan = ArrayList<Piece>(); var v = first ?: range.first
        while (v <= range.last) {
            val options = starting[v]?.filter { available(it, h) } ?: emptyList()
            val pick = Random.nextInt(options.size + 1)
            if (pick < options.size) { plan += options[pick]; v = options[pick].to + 1 }
            else { join(plan, Piece(null, v, v), h); v++ }
        }
        return plan
    }
    private fun join(plan: MutableList<Piece>, p: Piece, h: Int) {
        val l = plan.lastOrNull()
        if (p.passage == null && l != null && l.passage == null && l.to + 1 == p.from && !Library.selected.breaks(h, p.from)) plan[plan.size - 1] = l.copy(to = p.to) else plan += p
    }

    private fun compose(wanted: List<Piece>, h: Int): Pair<Loaded, List<MediaSource>>? {
        val range = Quran.bounds(h); val plan = ArrayList<Piece>()
        for (p in wanted) {
            if (p.passage != null && !available(p, h)) { if (p.from <= range.last) for (v in p.from..min(p.to, range.last)) join(plan, Piece(null, v, v), h) }
            else if (p.passage == null) for (v in p.from..p.to) join(plan, Piece(null, v, v), h)
            else plan += p
        }
        if (plan.isEmpty() || plan.any { !available(it, h) }) return null
        val used = plan.mapNotNull { it.passage?.let(Library::passage) }; val level = Library.selected.data.level
        // Les volumes ne peuvent que baisser : si un passage est trop faible, c'est la récitation qui descend un peu.
        val base = used.minOfOrNull { it.level }?.let { min(1.0, max(0.5, 10.0.pow((it - level) / 20))) } ?: 1.0
        val g = ++gen; var at = 0.0; val spans = ArrayList<Span>(); val sources = ArrayList<MediaSource>()
        for ((i, p) in plan.withIndex()) {
            val id = "$g:$i"; val x = p.passage?.let(Library::passage)
            val len: Double; var vol = base
            if (x != null) {
                val (a, b) = x.slice(p.from, p.to)!!
                sources += source(x, a, b, id)
                len = b - a
                vol = min(1.0, base * 10.0.pow((level - x.level) / 20))
            } else { sources += source(baseSlices(h, p.from, p.to), id); len = Library.selected.length(h, p.from, p.to) }
            spans += Span(p, at, len, vol.toFloat()); at += len
        }
        return Loaded(g, h, spans) to sources
    }

    // Lecture

    private val samePlan get() = tour.recitation == Library.selected.id && tour.plan.isNotEmpty() &&
        tour.plan.all { it.passage == null || Library.passage(it.passage)?.slice(it.from, it.to) != null }
    val resumeTitle: String get() = when {
        samePlan && tour.time > 1 -> "متابعة من ${clock(tour.time)}"
        tour.verse > Quran.bounds(tour.hizb).first && tour.verse in Quran.bounds(tour.hizb) -> "متابعة من الآية ${Quran.place(tour.verse).second}"
        else -> "ابدأ الحزب ${tour.hizb}"
    }
    val currentPassage: Passage? get() = spanAt(time)?.piece?.passage?.let(Library::passage)

    fun resumeTour(): Boolean = if (hizb != null && inTour) { play(); true }
        else if (samePlan) open(tour.hizb, at = tour.time, plan = tour.plan, tourMode = true) else open(tour.hizb, verse = tour.verse, tourMode = true)

    fun open(n: Int, at: Double = 0.0, verse: Int? = null, first: Int? = null, plan: List<Piece>? = null, tourMode: Boolean): Boolean {
        save(true)
        val built = compose(plan ?: makePlan(n, first, tourMode), n) ?: run {
            Library.message = "لا يوجد اتصال، والحزب $n غير منزّل على الهاتف."
            return false
        }
        next = null; broken = false
        adopt(built.first, tourMode)
        var t = verse?.let { positionOf(it, n) } ?: at
        if (t >= duration - 1) t = 0.0
        time = t
        val i = indexAt(t)
        exo.setMediaSources(built.second, i, ((t - spans[i].start) * 1000).toLong())
        exo.volume = spans[i].volume
        exo.prepare()
        play()
        save(true)
        onChange?.invoke()
        return true
    }
    private fun adopt(l: Loaded, tourMode: Boolean) {
        now = l; spans = l.spans; duration = l.spans.last().let { it.start + it.length }
        hizb = l.hizb; inTour = tourMode; time = 0.0
    }
    private fun indexAt(t: Double) = spans.indexOfLast { it.start <= t + 0.05 }.coerceAtLeast(0)
    private fun spanAt(t: Double) = spans.lastOrNull { it.start <= t + 0.05 }

    private fun positionOf(verse: Int, h: Int): Double {
        val s = spans.firstOrNull { verse in it.piece.from..it.piece.to } ?: return 0.0
        return if (s.piece.passage != null) s.start else s.start + Library.selected.length(h, s.piece.from, verse - 1).let { if (verse <= s.piece.from) 0.0 else it }
    }
    /** Verset entendu à cet instant. Exact dans la récitation, estimé dans un enregistrement. */
    fun verseAt(t: Double): Int {
        val h = hizb ?: return tour.verse; val low = Quran.bounds(h).first
        val s = spanAt(t) ?: return low
        if (s.piece.passage == null) {
            val m = Library.selected.cut(h).marks; val inside = t + 0.05 - s.start + m[s.piece.from - low]
            return min(s.piece.to, low + m.indexOfLast { it <= inside }.coerceAtLeast(0))
        }
        return Catalog.verseAt((t - s.start) / max(s.length, 1.0), s.piece.from, s.piece.to)
    }
    fun surahAt(t: Double) = Quran.surahOf(verseAt(t))
    val surah get() = surahAt(time)
    val tourSurah get() = if (tour.verse in Quran.bounds(tour.hizb)) Quran.surahOf(tour.verse) else Quran.firstSurah(tour.hizb)

    fun play() {
        if (hizb == null) return
        if (exo.playbackState == Player.STATE_IDLE) { broken = false; exo.prepare() }
        exo.play()
    }
    fun pause() { exo.pause() }
    fun toggle() { if (playing) pause() else if (hizb != null) play() else resumeTour() }
    fun seek(t: Double) {
        if (hizb == null || spans.isEmpty()) return
        time = t.coerceIn(0.0, max(0.0, duration - 0.5))
        val i = indexAt(time)
        exo.seekTo(offset() + i, ((time - spans[i].start) * 1000).toLong())
        exo.volume = spans[i].volume
        save(true); onChange?.invoke()
    }
    fun skip(s: Double) = seek(time + s)
    fun step(d: Int) {
        var n = hizb ?: return
        do { n = (n - 1 + d + 60) % 60 + 1 } while (inTour && n !in tour.scope)
        open(n, tourMode = inTour)
    }
    fun toggleRepeat() { repeats = !repeats; forgetNext() }
    fun continueTourHere() {
        hizb?.let { tour = tour.copy(scope = tour.scope + it) }
        inTour = true; forgetNext(); save(true)
    }
    fun setScope(scope: Set<Int>) {
        if (scope.isEmpty() || scope == tour.scope) return
        save(true)
        tour = tour.copy(scope = scope)
        if (tour.hizb !in scope) {
            if (hizb == tour.hizb) inTour = false
            moveTour(tour.next(tour.hizb) ?: scope.min())
        }
        forgetNext(); persistTour()
    }
    /** Première ouverture : la tournée commence au premier hizb choisi. */
    fun setUp(scope: Set<Int>) { tour = Tour(hizb = scope.min(), verse = Quran.bounds(scope.min()).first, scope = scope); persistTour() }
    private fun moveTour(n: Int, verse: Int? = null) { tour = tour.copy(hizb = n, time = 0.0, plan = emptyList(), verse = verse ?: Quran.bounds(n).first) }

    fun stop() {
        save(true); persistStats()
        now = null; next = null
        exo.pause(); exo.stop(); exo.clearMediaItems()
        hizb = null; spans = emptyList(); time = 0.0; duration = 0.0; broken = false
        onChange?.invoke()
    }
    fun uses(id: String) = spans.any { it.piece.passage == id }
    fun usesMedia(key: String) = spans.any { it.piece.passage?.let(Library::passage)?.media == key }
    fun resetStats() { stats = Stats(); persistStats() }

    // Enchaînement

    private fun genOf(i: Int) = exo.getMediaItemAt(i).mediaId.substringBefore(':').toIntOrNull()
    /** Place du premier morceau du hizb en cours dans la liste ExoPlayer. */
    private fun offset(): Int { val g = now?.gen ?: return 0; return (0 until exo.mediaItemCount).firstOrNull { genOf(it) == g } ?: 0 }

    private class After(val hizb: Int, val first: Int?, val tour: Tour)
    private fun following(current: Int): After {
        if (repeats) return After(current, null, tour)
        // Un morceau peut déborder sur les hizbs suivants : on reprend juste après lui.
        var n = current % 60 + 1; var first: Int? = null; val covered = arrayListOf(current)
        val end = spans.lastOrNull()?.piece?.to ?: 0
        if (end > Quran.bounds(current).last) {
            if (end >= 6236) { covered += (current + 1)..60; n = 1 } else {
                n = Quran.hizbOf(end + 1); covered += (current + 1) until n
                if (end + 1 > Quran.bounds(n).first) first = end + 1
            }
        }
        if (!inTour) return After(n, first, tour)
        var after = tour.copy(done = tour.done + covered)
        if (after.next(current) == null) {
            after = after.copy(rounds = after.rounds + 1, done = after.done - after.scope)
            n = after.next(60) ?: current; first = null
        } else if (n !in after.scope || n in after.done) { n = after.next(covered.last()) ?: current; first = null }
        return After(n, first, after)
    }
    private fun prepareNext() {
        if (next != null || hizb == null) return
        val f = following(hizb!!)
        val built = compose(makePlan(f.hizb, f.first), f.hizb) ?: return
        next = built.first
        exo.addMediaSources(built.second)
    }
    /** Le hizb préparé d'avance ne vaut plus : réglages, connexion ou morceaux ont changé. */
    fun forgetNext() {
        val g = next?.gen ?: return
        next = null
        val i = (0 until exo.mediaItemCount).firstOrNull { genOf(it) == g } ?: return
        if (i > exo.currentMediaItemIndex) exo.removeMediaItems(i, exo.mediaItemCount)
    }
    private fun finished(into: Loaded?) {
        val current = hizb ?: return; val mode = inTour; val f = following(current)
        stats = stats.heard(current)
        if (mode && f.tour.rounds > tour.rounds) stats = stats.copy(rounds = stats.rounds + Stats.key())
        persistStats()
        if (mode && !repeats) { tour = f.tour; moveTour(f.hizb, f.first); persistTour() }
        if (into != null) {
            next = null; adopt(into, mode)
            val o = offset(); if (o > 0) exo.removeMediaItems(0, o)
            save(true); onChange?.invoke()
        } else {
            now = null; hizb = null
            if (!open(f.hizb, first = f.first, tourMode = mode)) { hizb = null; exo.stop(); exo.clearMediaItems(); spans = emptyList(); onChange?.invoke() }
        }
    }

    // Événements du lecteur

    override fun onEvents(player: Player, events: Player.Events) {
        val on = exo.playWhenReady && hizb != null && exo.playbackState != Player.STATE_ENDED && (exo.playbackState != Player.STATE_IDLE || broken)
        val wait = on && (exo.playbackState == Player.STATE_BUFFERING || broken); val changed = wait != buffering
        buffering = wait
        if (changed && on == playing) onChange?.invoke()
        if (on != playing) {
            playing = on
            if (on) startTicker() else { ticker?.cancel(); readTime(); persistStats(); save(true) }
            onChange?.invoke()
        }
    }
    override fun onMediaItemTransition(item: MediaItem?, reason: Int) {
        val g = item?.mediaId?.substringBefore(':')?.toIntOrNull() ?: return
        val n = next
        if (n != null && g == n.gen) { exo.volume = n.spans[0].volume; if (reason != Player.MEDIA_ITEM_TRANSITION_REASON_PLAYLIST_CHANGED) finished(n) }
        else if (g == now?.gen) item.mediaId.substringAfter(':').toIntOrNull()?.let { i -> spans.getOrNull(i)?.let { exo.volume = it.volume } }
    }
    override fun onPlaybackStateChanged(state: Int) {
        if (state == Player.STATE_READY) broken = false
        if (state == Player.STATE_ENDED && hizb != null) finished(null)
    }
    override fun onPlayerError(error: PlaybackException) {
        val h = hizb ?: return
        readTime()
        val i = indexAt(time); val p = spans[i].piece; val t = time
        val network = error.errorCode in setOf(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED, PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT, PlaybackException.ERROR_CODE_IO_UNSPECIFIED)
        android.util.Log.w("Hizb", "erreur ${error.errorCodeName} ${error.cause} hizb=$h t=$t morceau=$p")
        if (network) {
            // On garde la place : la lecture repart seule quand la connexion revient.
            next = null; broken = true
            Library.message = "انقطع الاتصال. ستتابع التلاوة وحدها عند عودته."
            main.launch { var wait = 4000L; while (broken && exo.playWhenReady) { delay(wait); wait = min(wait * 2, 30_000); if (broken && Library.online && exo.playerError != null) recover() } }
        } else if (p.passage != null) {
            // Enregistrement introuvable en ligne : la récitation le remplace.
            val last = Quran.bounds(h).last
            val plan = spans.mapIndexedNotNull { k, s -> if (k != i) s.piece else if (s.piece.from > last) null else Piece(null, s.piece.from, min(s.piece.to, last)) }
            open(h, at = spans[i].start, plan = plan, tourMode = inTour)
        } else { exo.pause(); Library.message = "تعذر تشغيل الحزب $h الآن. حاول مرة أخرى." }
    }
    private fun recover() {
        val h = hizb ?: return; val was = exo.playWhenReady
        val t = time; val plan = spans.map { it.piece }
        broken = false
        open(h, at = t, plan = plan, tourMode = inTour)
        if (!was) pause()
    }
    fun networkChanged(up: Boolean) { forgetNext(); if (up && broken) main.launch { delay(800); if (broken) recover() } }

    // Temps d'écoute

    private fun readTime() {
        if (now == null || exo.mediaItemCount == 0) return
        val i = exo.currentMediaItemIndex; val g = genOf(i)
        if (g != now!!.gen) return
        spans.getOrNull(i - offset())?.let { time = min(it.start + exo.currentPosition / 1000.0, duration) }
    }
    fun livePosition(): Long { readTime(); return (time * 1000).toLong() }
    private fun startTicker() {
        ticker?.cancel()
        ticker = main.launch {
            while (isActive) {
                delay(400)
                val before = time; readTime(); val heard = time - before
                // Les sauts ne comptent pas comme de l'écoute.
                if (heard > 0 && heard < 3) stats = stats.listened(heard)
                val s = surah.id
                if (s != shownSurah) { shownSurah = s; onChange?.invoke() }
                val t = SystemClock.elapsedRealtime()
                if (t - lastStats > 10_000) persistStats()
                if (t - lastSave > 5_000) save(false)
                if (duration - time < 60) prepareNext()
            }
        }
    }
    fun save(force: Boolean) {
        val h = hizb ?: return
        if (!inTour || (now == null && !force) || now == null) return
        tour = tour.copy(hizb = h, time = time, verse = verseSaved(h), plan = spans.map { it.piece }, recitation = Library.selected.id)
        persistTour()
    }
    private fun verseSaved(h: Int): Int { val s = spanAt(time) ?: return Quran.bounds(h).first; return if (s.piece.passage != null) s.piece.from else verseAt(time) }
    private fun persistStats() { lastStats = SystemClock.elapsedRealtime(); Store.write("stats", stats) }
    private fun persistTour() { lastSave = SystemClock.elapsedRealtime(); Store.write("tour", tour); HizbWidget.refresh(app) }
}
