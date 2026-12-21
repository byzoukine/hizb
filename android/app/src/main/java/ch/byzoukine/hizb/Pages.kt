package ch.byzoukine.hizb

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.*
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*
import androidx.media3.common.MediaItem
import androidx.media3.common.Player
import androidx.media3.exoplayer.ExoPlayer
import kotlinx.coroutines.*
import java.io.File
import kotlin.math.abs
import kotlin.math.roundToInt

// Écoute d'un seul enregistrement, à part de la tournée

object Preview {
    var id by mutableStateOf<String?>(null); private set
    var time by mutableDoubleStateOf(0.0); private set
    var length by mutableDoubleStateOf(0.0); private set
    var playing by mutableStateOf(false); private set
    private var exo: ExoPlayer? = null; private var job: Job? = null; private var from = 0.0
    fun load(c: Context, key: String, p: Passage?, file: File?, at: Double = 0.0) {
        close()
        val e = ExoPlayer.Builder(c.applicationContext).setHandleAudioBecomingNoisy(true)
            .setAudioAttributes(androidx.media3.common.AudioAttributes.Builder().setUsage(androidx.media3.common.C.USAGE_MEDIA).setContentType(androidx.media3.common.C.AUDIO_CONTENT_TYPE_MUSIC).build(), true).build()
        exo = e; id = key
        if (p != null) { e.setMediaSource(Engine.source(p, p.start, p.end, "essai")); from = p.start; length = p.end } else { e.setMediaItem(MediaItem.fromUri(Uri.fromFile(file!!))); from = 0.0; length = 0.0 }
        e.addListener(object : Player.Listener {
            override fun onEvents(x: Player, ev: Player.Events) { playing = e.playWhenReady && e.playbackState != Player.STATE_ENDED && e.playbackState != Player.STATE_IDLE; if (p == null && e.duration > 0) length = e.duration / 1000.0 }
            override fun onPlayerError(x: androidx.media3.common.PlaybackException) { Library.message = "تعذر الاستماع. تحقق من الاتصال."; close() }
        })
        e.prepare(); seek(if (at > 0) at else from)
        job = CoroutineScope(Dispatchers.Main).launch { while (isActive) { delay(150); if (playing) time = from + e.currentPosition / 1000.0 } }
    }
    fun seek(t: Double) { time = t.coerceIn(from, maxOf(from, length)); exo?.seekTo(((time - from) * 1000).toLong()) }
    fun toggle() { val e = exo ?: return; if (playing) e.pause() else { if (Engine.playing) Engine.pause(); if (e.playbackState == Player.STATE_ENDED) e.seekTo(0); e.play() } }
    fun pause() { exo?.pause() }
    fun close() { job?.cancel(); exo?.release(); exo = null; id = null; playing = false; time = 0.0; length = 0.0 }
}

// الإحصائيات

@Composable fun StatsPage() {
    val t = LocalTheme.current; val st = Engine.stats; var period by remember { mutableStateOf(Period.WEEK) }; var ask by remember { mutableStateOf(false) }; var menu by remember { mutableStateOf(false) }
    var touched by remember(period) { mutableIntStateOf(-1) }; val s = remember(st, period) { st.summary(period) }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 190.dp)) {
        item {
            Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) { T("الإحصائيات", 38f, font = Ruqaa, modifier = Modifier.weight(1f)); Box { IconBtn(Icons.Rounded.MoreHoriz, "خيارات", color = t.mut) { menu = true }; Menu(menu, { menu = false }) { Choice("تصفير الإحصائيات", t.red) { menu = false; ask = true } } } }
            Row(verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(8.dp)) { val n by animateIntAsState((st.today / 60).toInt(), tween(700), label = "minutes"); T("$n", 72f, true, t.gold, height = 1.2f); T("دقائق الاستماع اليوم", modifier = Modifier.padding(bottom = 18.dp)) }
            Segments(Period.entries.map { it.title }, period.ordinal) { period = Period.entries[it] }
            Row(Modifier.fillMaxWidth().padding(top = 14.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) {
                T(spoken(s.seconds), 30f, true); T("المجموع", color = t.mut, modifier = Modifier.weight(1f))
                s.before?.let { val c = ((s.seconds - it) / it * 100).roundToInt(); Ic(if (c >= 0) Icons.Rounded.ArrowUpward else Icons.Rounded.ArrowDownward, 16.dp, if (c >= 0) t.gold else t.red); T("${abs(c)}%", 14f, true, if (c >= 0) t.gold else t.red) }
            }
            val bars = remember(st, period) { st.bars(period) }; val most = bars.maxOf { it.seconds }.coerceAtLeast(60.0)
            Box(Modifier.heightIn(min = 26.dp).fillMaxWidth(), Alignment.CenterStart) { bars.getOrNull(touched)?.let { T("${it.detail}: ${spoken(it.seconds)}", 13.5f, true, t.gold) } }
            Row(Modifier.fillMaxWidth().height(150.dp), Arrangement.spacedBy(if (bars.size > 14) 2.dp else 8.dp), Alignment.Bottom) {
                bars.forEachIndexed { i, b ->
                    val f by animateFloatAsState((b.seconds / most).toFloat(), tween(500), label = "barre")
                    Box(Modifier.weight(1f).fillMaxHeight().press(1f, label = "${b.detail} ${spoken(b.seconds)}") { touched = if (touched == i) -1 else i }, Alignment.BottomCenter) { Box(Modifier.fillMaxWidth().fillMaxHeight(f.coerceAtLeast(0.02f)).clip(RoundedCornerShape(5.dp)).background(if (b.now || i == touched) t.gold else if (b.seconds > 0) t.gold.copy(alpha = 0.45f) else t.line)) }
                }
            }
            Row(Modifier.fillMaxWidth().padding(top = 4.dp, bottom = 14.dp), Arrangement.spacedBy(if (bars.size > 14) 2.dp else 8.dp)) { bars.forEach { b -> Box(Modifier.weight(1f), Alignment.Center) { androidx.compose.material3.Text(b.label, color = t.mut, fontSize = (if (bars.size > 8) 10 else 11).sp, fontFamily = Ui, softWrap = false, maxLines = 1, overflow = androidx.compose.ui.text.style.TextOverflow.Visible, modifier = Modifier.wrapContentWidth(unbounded = true)) } } }
            val cards = listOf("${s.completed}" to "أحزاب كاملة", "${s.rounds}" to "ختمات", spoken(s.average) to "معدل يوم الاستماع", (period.length?.let { "${s.activeDays} من $it" } ?: "${s.activeDays}") to "أيام الاستماع",
                (s.best?.let { spoken(it.second) } ?: "0 د") to (s.best?.let { "أفضل يوم، ${Stats.short(it.first)}" } ?: "أفضل يوم"), "${s.longest}" to "أطول تتابع بالأيام")
            Column(verticalArrangement = Arrangement.spacedBy(8.dp)) { cards.chunked(2).forEach { r -> Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { r.forEach { (a, b) -> Column(Modifier.weight(1f).card().padding(14.dp, 12.dp)) { T(a, 22f, true, lines = 1); T(b, 13f, color = t.mut, lines = 1) } } } } }
            Row(Modifier.padding(top = 14.dp), Arrangement.spacedBy(6.dp), Alignment.CenterVertically) { Ic(Icons.Rounded.LocalFireDepartment, 22.dp, t.red); T("تتابعك الآن: ${st.streak}", 15f, true) }
            Title("مرات المراجعة", "${period.title}: كلما قوي اللون زادت مرات سماع الحزب كاملًا")
            val top = (s.counts.values.maxOrNull() ?: 0).coerceAtLeast(1)
            Column(Modifier.padding(top = 10.dp), Arrangement.spacedBy(4.dp)) { (1..60).chunked(10).forEach { r -> Row(horizontalArrangement = Arrangement.spacedBy(4.dp)) { r.forEach { h ->
                val n = s.counts[h] ?: 0; val k = n.toFloat() / top
                Box(Modifier.weight(1f).aspectRatio(1f).press(label = "الحزب $h، مرات السماع $n") { if (h == Engine.tour.hizb) Engine.resumeTour() else Engine.open(h, tourMode = false) }.clip(RoundedCornerShape(8.dp)).background(if (n == 0) t.surf else t.gold.copy(alpha = 0.25f + 0.75f * k)), Alignment.Center) { T("$h", 13f, true, if (k > 0.5f) t.onb else t.ink, height = 1.1f) }
            } } } }
            Title("الأقل مراجعة", "من محفوظك، ابدأ بها إن أردت تثبيتها")
        }
        items(st.weakest(Engine.tour.scope).take(5), key = { it }) { h -> val n = st.counts[h] ?: 0; HizbRow(h, if (n == 0) "لم تسمعه كاملًا بعد" else "مرات السماع: $n" + (st.last(h)?.let { "، آخرها ${Stats.short(it)}" } ?: "")) }
    }
    if (ask) Alert("تصفير كل الإحصائيات؟", "ستُحذف أوقات الاستماع وعدد المراجعات نهائيًا. ختمتك ومحفوظك ومقاطعك لن تتغير.", "تصفير", true, { ask = false }) { Engine.resetStats() }
}
@Composable private fun Title(a: String, b: String) = Column(Modifier.padding(top = 26.dp)) { T(a, 26f, font = Ruqaa); T(b, 14f, color = LocalTheme.current.mut) }
@Composable fun Menu(open: Boolean, close: () -> Unit, content: @Composable ColumnScope.() -> Unit) = DropdownMenu(open, close, containerColor = LocalTheme.current.on, content = content)
@Composable fun Choice(title: String, color: Color = LocalTheme.current.ink, run: () -> Unit) = DropdownMenuItem({ T(title, 15f, color = color) }, run)

// تعديل

@Composable private fun Texts(a: String, b: String, modifier: Modifier = Modifier) = Column(modifier) { T(a, 16f, true); T(b, 13f, color = LocalTheme.current.mut) }
@Composable private fun Toggle(a: String, b: String, on: Boolean, change: (Boolean) -> Unit) = Row(Modifier.fillMaxWidth().press(0.99f, label = a) { change(!on) }.heightIn(min = 64.dp).padding(16.dp, 8.dp), verticalAlignment = Alignment.CenterVertically) { Texts(a, b, Modifier.weight(1f)); Switch(on) }

@Composable fun EditPage() {
    val t = LocalTheme.current; val mixes = Library.selected.mixes; val mine = Library.mine
    val open = mine.count { p -> p.crossed.any { it !in p.cuts } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(start = 20.dp, end = 20.dp, bottom = 190.dp)) { item {
        Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) { T("التلاوات", 38f, font = Ruqaa); PlusBtn { Nav.open(Page.Add(null)) } }
        T("عندما تجد للآيات نفسها أكثر من تلاوة، يختار التطبيق واحدة منها عشوائيًا.", 14f, color = t.mut, modifier = Modifier.padding(bottom = 22.dp))
        T("تدخل في القرعة", 24f, font = Ruqaa, modifier = Modifier.padding(4.dp, 0.dp, 4.dp, 8.dp))
        Column(Modifier.card()) {
            Row(Modifier.fillMaxWidth().heightIn(min = 64.dp).padding(16.dp, 8.dp), verticalAlignment = Alignment.CenterVertically) { Texts("الترتيل الأساسي", Library.selected.name, Modifier.weight(1f)); T("دائمًا", 13f, color = t.mut) }
            if (mixes) { Line(16.dp); Toggle("جامع الدخيل", "${Catalog.sorted.size} تلاوة في الصلاة", Store.dakheelDraw) { set("dakheelDraw", it) } }
            Line(16.dp); Toggle("مقاطعي", "${mine.size} مقطع", Store.mineDraw) { set("mineDraw", it) }
            if (mixes) { Line(16.dp); Toggle(Catalog.HARAM, "${Catalog.haram.size} سورة", Store.haramDraw) { set("haramDraw", it) } }
        }
        Row(Modifier.padding(8.dp, 10.dp), Arrangement.spacedBy(8.dp)) { Ic(if (Library.online) Icons.Rounded.Wifi else Icons.Rounded.WifiOff, 18.dp, t.mut)
            T(if (!mixes) "تلاوات الدخيل والحرم لياسر الدوسري وحده، ولا تدخل مع ${Library.selected.name}." else if (Library.online) "متصل: كل التلاوات تدخل القرعة دون تنزيل." else "غير متصل: تدخل القرعة التلاوات الموجودة على الهاتف فقط.", 13f, color = t.mut) }
        T("المجموعات", 24f, font = Ruqaa, modifier = Modifier.padding(4.dp, 18.dp, 4.dp, 8.dp))
        Column(Modifier.card()) {
            if (mixes) {
                Shelf(Catalog.HARAM, "${Catalog.haram.count { it.media in Library.kept }} من ${Catalog.haram.size} سورة على الهاتف", "haram") { Nav.open(Page.Haram) }; Line(16.dp)
                Shelf(Catalog.dakheelName, "${Catalog.sorted.size} مصنفة · ${Catalog.unsorted.size} للتصنيف · ${Catalog.sorted.count { it.u in Library.kept }} منزّلة", "dakheel") { Nav.open(Page.Dakheel) }; Line(16.dp)
            }
            Shelf("مقاطعي", "${mine.size} مقطع" + if (open > 0) " · $open يحتاج بدايات الأحزاب" else "", "") { Nav.open(Page.Mine) }
        }
    } }
}
private fun set(k: String, on: Boolean) { Store.draw(k, on); Engine.forgetNext() }
@Composable private fun PlusBtn(run: () -> Unit) { val t = LocalTheme.current; Box(Modifier.size(46.dp).press(0.9f, label = "إضافة مقطع", onClick = run).background(t.gold, CircleShape), Alignment.Center) { Ic(Icons.Rounded.Add, 26.dp, t.onb) } }
@Composable private fun Shelf(a: String, b: String, group: String, run: () -> Unit) {
    val p = Library.progress?.takeIf { it.group == group && group.isNotEmpty() }
    Row(Modifier.fillMaxWidth().press(0.98f, onClick = run).heightIn(min = 72.dp).padding(16.dp, 10.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.weight(1f), Arrangement.spacedBy(5.dp)) { Texts(a, if (p != null) "جارٍ التنزيل ${p.done + 1} من ${p.total}" else b); if (p != null) Bar(p.all) }
        Ic(Icons.Rounded.ChevronLeft, 24.dp, LocalTheme.current.mut, Modifier.padding(start = 8.dp))
    }
}
@Composable private fun Loading(group: String) { val p = Library.progress; val t = LocalTheme.current
    if (p?.group == group) Column(Modifier.fillMaxWidth().card().padding(16.dp), Arrangement.spacedBy(8.dp)) { T("${p.done + 1} من ${p.total}" + if (p.waiting) "، بانتظار الاتصال" else "", 15f, true); Bar(p.all); T("يستمر التنزيل حتى لو خرجت من التطبيق.", 13f, color = t.mut); Quiet("إيقاف", t.red) { Library.stopDownloads() } }
}

@Composable fun HaramPage(close: () -> Unit) {
    val t = LocalTheme.current; val left = Catalog.haram.filter { it.media !in Library.kept }.map { it.media!! }
    DisposableEffect(Unit) { onDispose { Preview.close() } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp, 0.dp, 20.dp, 30.dp)) {
        item { Column(Modifier.padding(bottom = 14.dp), Arrangement.spacedBy(12.dp)) {
            Head(Catalog.HARAM, close); T(Catalog.haramDetail + "، ${Catalog.haram.size} سورة. تُسمع عبر الإنترنت، أو بعد تنزيلها دون اتصال.", 14f, color = t.mut)
            if (Library.busy("haram")) Loading("haram")
            else if (left.isNotEmpty()) WideButton("تنزيل ${if (left.size == Catalog.haram.size) "الكل" else "الباقي (${left.size})"} · ${megas(left.sumOf { Catalog.media[it]!!.size })}") { Library.download(Library.mediaBatch("haram", Catalog.HARAM, left)) }
            else T("كل السور على الهاتف", 15f, true, t.gold)
            T("السورة التي تمر من حزب إلى آخر تُقرأ كاملة، إلا إذا حددت بداية كل حزب.", 13f, color = t.mut)
        } }
        items(Catalog.haram, key = { it.id }) { PassageRow(Library.passage(it.id)!!, "haram") }
    }
}

@Composable fun PassageRow(p: Passage, group: String) {
    val t = LocalTheme.current; val c = LocalContext.current; val on = Preview.id == p.id && Preview.playing; var menu by remember { mutableStateOf(false) }; var ask by remember { mutableStateOf(false) }
    val a = Quran.hizbOf(p.from); val b = Quran.hizbOf(p.to); val kept = p.media != null && p.media in Library.kept
    Column { Row(Modifier.fillMaxWidth().heightIn(min = 68.dp).padding(vertical = 6.dp), Arrangement.spacedBy(10.dp), Alignment.CenterVertically) {
        val bg by animateColorAsState(if (on) t.gold else t.on, label = "ecoute")
        Box(Modifier.size(44.dp).press(0.9f, label = if (on) "إيقاف" else "استماع") { if (Preview.id == p.id) Preview.toggle() else { Preview.load(c, p.id, p, null); Preview.toggle() } }.background(bg, CircleShape), Alignment.Center) { Ic(if (on) Icons.Rounded.Stop else Icons.Rounded.PlayArrow, 24.dp, if (on) t.onb else t.gold) }
        Column(Modifier.weight(1f)) {
            T(p.name, 15f, true, lines = 2); T("${Quran.text(p.from, p.to)} · الحزب $a" + if (b > a) "–$b" else "", 13f, color = t.mut)
            if (p.crossed.isNotEmpty()) { val n = p.crossed.count { it in p.cuts }; val all = n == p.crossed.size
                Box(Modifier.press(0.97f) { Preview.close(); Nav.open(Page.Cuts(p.id)) }.heightIn(min = 32.dp), Alignment.CenterStart) { T(if (all) "بدايات الأحزاب محددة" else "حدّد بدايات الأحزاب ($n من ${p.crossed.size})", 13f, true, if (all) t.gold else if (p.media != null) t.mut else t.red) } }
        }
        if (p.media != null && !kept) { if (Library.fetching == Library.mediaFile(p.media).path) Box(Modifier.size(44.dp), Alignment.Center) { Spinner(20.dp, t.gold) } else IconBtn(Icons.Outlined.Download, "تنزيل ${p.name}", 22.dp, 44.dp, t.mut) { Library.download(Library.mediaBatch(group, p.name, listOf(p.media))) } }
        else Box { IconBtn(if (kept) Icons.Rounded.DownloadDone else Icons.Rounded.MoreHoriz, "خيارات المقطع", 22.dp, 44.dp, if (kept) t.gold else t.mut) { menu = true }; Menu(menu, { menu = false }) { Choice(if (kept) "حذف التنزيل" else "حذف", t.red) { menu = false; ask = true } } }
    }; Line() }
    if (ask) Alert(if (kept) "حذف التنزيل؟" else "حذف المقطع؟", if (kept) "تبقى التلاوة متاحة عبر الإنترنت." else p.name, "حذف", true, { ask = false }) { Preview.close(); if (kept) Library.deleteMedia(p.media!!) else Library.deleteMine(p) }
}

@Composable fun DakheelPage(close: () -> Unit) {
    val t = LocalTheme.current; val scope = rememberCoroutineScope(); var mode by remember { mutableIntStateOf(0) }; var open by remember { mutableStateOf(emptySet<Int>()) }; var getting by remember { mutableStateOf<String?>(null) }
    val kept = Library.kept; val left = remember(kept, Engine.tour.scope) { Catalog.touching(Engine.tour.scope).filter { it.u !in kept } }
    val local = Catalog.dakheel.filter { it.media in kept } + Library.mine.filter { it.group == Catalog.dakheelName }
    val groups = remember { Catalog.unsorted.groupBy { it.s ?: 999 }.toSortedMap() }; val known = Library.mine.mapNotNull { it.source }.toSet()
    DisposableEffect(Unit) { onDispose { Preview.close() } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp, 0.dp, 20.dp, 30.dp)) {
        item { Column(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(12.dp)) {
            Head(Catalog.dakheelName, close); T(Catalog.dakheelDetail, 13f, color = t.mut)
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { listOf(Triple("${Catalog.sorted.size}", "مصنفة", t.ink), Triple("${local.map { it.media ?: it.id }.distinct().size}", "على الهاتف", t.gold), Triple(megas(Catalog.sorted.sumOf { Catalog.media[it.u]!!.size }), "الحجم كله", t.ink)).forEach { (a, b, c) -> Column(Modifier.weight(1f).card().padding(vertical = 10.dp), horizontalAlignment = Alignment.CenterHorizontally) { T(a, 19f, true, c, lines = 1); T(b, 12f, color = t.mut) } } }
            if (Library.busy("dakheel")) Loading("dakheel")
            else if (left.isNotEmpty()) WideButton("تنزيل تلاوات محفوظي (${left.size}) · ${megas(left.sumOf { Catalog.media[it.u]!!.size })}") { Library.download(Library.mediaBatch("dakheel", Catalog.dakheelName, left.map { it.u })) }
            else T("كل تلاوات أحزاب محفوظي منزّلة", 14f, true, t.gold)
            Segments(listOf("حسب الحزب", "المنزّلة", "للتصنيف"), mode) { mode = it }
            if (mode == 1 && local.isEmpty()) T("لم تنزّل أي تلاوة بعد. تُسمع كلها عبر الإنترنت دون تنزيل.", 14f, color = t.mut)
            if (mode == 2) T("لم نعرف آياتها بدقة من عنوانها. نزّل التلاوة، واستمع إليها، ثم حدد أول آية وآخرها.", 13f, color = t.mut)
        } }
        when (mode) {
            0 -> (1..60).forEach { h -> val all = Catalog.byHizb[h]!!
                item(key = "h$h") { val miss = all.filter { it.u !in kept }; val isOpen = h in open; val mine = h in Engine.tour.scope
                    Column { Row(Modifier.fillMaxWidth().heightIn(min = 66.dp), Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
                        Row(Modifier.weight(1f).press(0.98f, all.isNotEmpty()) { open = if (isOpen) open - h else open + h }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) { StarBadge("$h", 50.dp, 18f, if (mine) t.surf else Color.Transparent, t.gold.copy(alpha = if (mine) 1f else 0.4f), 1.2f, t.ink); Column { T(Quran.range(h), 14f, lines = 1); T(if (all.isEmpty()) "لا توجد تلاوات مصنفة" else "${all.size} تلاوة، منزّل منها ${all.size - miss.size}", 13f, color = t.mut) } }
                        if (miss.isNotEmpty()) Box(Modifier.press(label = "تنزيل تلاوات الحزب $h") { Library.download(Library.mediaBatch("dakheel", "الدخيل، الحزب $h", miss.map { it.u })) }.clip(CircleShape).background(t.surf).heightIn(min = 40.dp).padding(horizontal = 12.dp), Alignment.Center) { T(megas(miss.sumOf { Catalog.media[it.u]!!.size }), 13f, true) }
                        else if (all.isNotEmpty()) Ic(Icons.Rounded.Check, 22.dp, t.gold)
                    }; Line() } }
                if (h in open) items(Catalog.dakheel.filter { it.media in all.map { r -> r.u } }, key = { "$h-${it.id}" }) { Box(Modifier.padding(start = 14.dp)) { PassageRow(Library.passage(it.id)!!, "dakheel") } }
            }
            1 -> items(local.sortedBy { it.from }, key = { it.id }) { PassageRow(Library.passage(it.id) ?: it, "dakheel") }
            else -> groups.forEach { (s, list) ->
                item(key = "s$s") { Column { Row(Modifier.fillMaxWidth().press(0.98f) { open = if (s + 100 in open) open - (s + 100) else open + (s + 100) }.heightIn(min = 54.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { T(if (s == 999) "سورة غير مذكورة" else "$s. ${Quran.surahs[s - 1].ar}", 16f, true, modifier = Modifier.weight(1f)); T("${list.size}", 14f, color = t.mut); Ic(if (s + 100 in open) Icons.Rounded.KeyboardArrowUp else Icons.Rounded.KeyboardArrowDown, 22.dp, t.mut) }; Line() } }
                if (s + 100 in open) items(list, key = { it.u }) { r -> Column(Modifier.padding(start = 12.dp)) { Row(Modifier.fillMaxWidth().heightIn(min = 60.dp).padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T(r.t, 14f); T("${r.y}هـ", 12f, color = t.mut) }
                    if (r.u in known) Ic(Icons.Rounded.Check, 22.dp, t.gold) else if (getting == r.u) Box(Modifier.size(44.dp), Alignment.Center) { Spinner(20.dp, t.gold) }
                    else IconBtn(Icons.Outlined.Download, "تنزيل وتحديد الآيات", 22.dp, 44.dp) { if (getting == null) { getting = r.u; scope.launch { try { val f = Library.fetchUnsorted(r); Nav.open(Page.Add(Preset(f, (r.s?.let { Quran.surahs[it - 1].ar + "، " } ?: "") + "${r.y}هـ", r.s, r.u))) } catch (e: CancellationException) { throw e } catch (e: Exception) { Library.message = "تعذر تنزيل التلاوة. تحقق من الاتصال." } finally { getting = null } } } } }; Line() } }
            }
        }
    }
}

@Composable fun MinePage(close: () -> Unit) {
    val t = LocalTheme.current; val mine = Library.mine
    DisposableEffect(Unit) { onDispose { Preview.close() } }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp, 0.dp, 20.dp, 30.dp)) {
        item { Column(Modifier.padding(bottom = 10.dp), Arrangement.spacedBy(12.dp)) { Head("مقاطعي", close); T("ملفات MP3 تضيفها بنفسك، وتدخل القرعة مع الترتيل الأساسي.", 14f, color = t.mut); WideButton("إضافة مقطع") { Nav.open(Page.Add(null)) }
            if (mine.any { it.crossed.isNotEmpty() }) T("المقطع الذي يمر من حزب إلى آخر يحتاج بداية كل حزب، ليُقطع في المكان الصحيح.", 13f, color = t.mut) } }
        items(mine.sortedBy { it.from }, key = { it.id }) { PassageRow(it, "") }
    }
}

// Ajouter un morceau

class Preset(val file: File, val name: String, val surah: Int?, val source: String)

@Composable fun Field(value: String, hint: String, modifier: Modifier = Modifier, done: () -> Unit = {}, change: (String) -> Unit) {
    val t = LocalTheme.current; val s = RoundedCornerShape(14.dp); val focus = LocalFocusManager.current
    BasicTextField(value, change, modifier.fillMaxWidth().clip(s).background(t.surf).border(1.dp, t.off, s).padding(14.dp, 13.dp), textStyle = TextStyle(t.ink, 15.sp, fontFamily = Ui), singleLine = true, cursorBrush = SolidColor(t.gold),
        keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done), keyboardActions = KeyboardActions(onDone = { focus.clearFocus(); done() }), decorationBox = { f -> Box { if (value.isEmpty()) T(hint, color = t.mut); f() } })
}

@Composable fun AddPage(preset: Preset?, close: () -> Unit) {
    val t = LocalTheme.current; val c = LocalContext.current; val scope = rememberCoroutineScope()
    var uri by remember { mutableStateOf<Uri?>(null) }; var name by remember { mutableStateOf(preset?.name ?: "") }; var saving by remember { mutableStateOf(false) }; var fail by remember { mutableStateOf<String?>(null) }
    val here = Quran.place(Quran.bounds(Engine.tour.hizb).first)
    var s1 by remember { mutableIntStateOf(preset?.surah ?: here.first) }; var a1 by remember { mutableIntStateOf(if (preset?.surah != null) 1 else here.second) }
    var s2 by remember { mutableIntStateOf(s1) }; var a2 by remember { mutableIntStateOf(if (preset?.surah != null) Quran.ayahCounts[s1 - 1] else minOf(here.second + 9, Quran.ayahCounts[here.first - 1])) }
    var pick by remember { mutableIntStateOf(-1) }
    val chooser = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { u -> if (u != null) { uri = u; fail = null; if (name.isEmpty()) name = Library.fileName(u).substringBeforeLast('.') } }
    val from = Quran.verse(s1, a1); val to = Quran.verse(s2, a2)
    LaunchedEffect(preset) { if (preset != null) Preview.load(c, "classer", null, preset.file) }
    DisposableEffect(Unit) { onDispose { if (Preview.id == "classer") Preview.close() } }
    if (pick >= 0) { androidx.activity.compose.BackHandler { pick = -1 }
        val end = pick / 2; val ayah = pick % 2 == 1; val su = if (end == 0) s1 else s2; val cur = if (ayah) (if (end == 0) a1 else a2) else su
        Column(Modifier.fillMaxSize().padding(horizontal = 20.dp)) { Head(if (ayah) "آية ${Quran.surahs[su - 1].ar}" else "السورة") { pick = -1 }
            if (ayah) LazyVerticalGrid(GridCells.Fixed(5), state = rememberLazyGridState((cur - 11).coerceAtLeast(0)), verticalArrangement = Arrangement.spacedBy(8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) { items(Quran.ayahCounts[su - 1]) { i -> val n = i + 1
                Box(Modifier.press { if (end == 0) a1 = n else a2 = n; pick = -1 }.clip(RoundedCornerShape(12.dp)).background(if (n == cur) t.gold else t.surf).heightIn(min = 50.dp), Alignment.Center) { T("$n", 17f, n == cur, if (n == cur) t.onb else t.ink) } } }
            else LazyColumn(state = rememberLazyListState((cur - 4).coerceAtLeast(0))) { items(Quran.surahs) { s -> Column { Row(Modifier.fillMaxWidth().press(0.98f) { if (end == 0) { s1 = s.id; a1 = 1; s2 = s.id } else s2 = s.id; a2 = Quran.ayahCounts[s.id - 1]; pick = -1 }.heightIn(min = 54.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) { T("${s.id}", color = t.mut, modifier = Modifier.width(36.dp)); T(s.ar, 18f, s.id == cur, modifier = Modifier.weight(1f)); if (s.id == cur) Ic(Icons.Rounded.Check, 22.dp, t.gold) }; Line() } } }
        }
        return
    }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), Arrangement.spacedBy(16.dp)) {
        Head(if (preset == null) "إضافة مقطع" else "تحديد الآيات", close)
        if (preset == null) { val s = RoundedCornerShape(18.dp); Box(Modifier.fillMaxWidth().press(0.98f) { runCatching { chooser.launch(arrayOf("audio/*")) }.onFailure { fail = "لا يوجد تطبيق لاختيار الملفات." } }.clip(s).border(2.dp, if (uri == null) t.off else t.gold, s).heightIn(min = 84.dp).padding(12.dp), Alignment.Center) { T(uri?.let { Library.fileName(it) } ?: "اختر ملف MP3", align = TextAlign.Center) } }
        else Column(Modifier.card().padding(14.dp), Arrangement.spacedBy(6.dp)) { T(preset.name, 15f, true); T("استمع إلى التلاوة ثم اختر أول آية وآخر آية، دون الفاتحة.", 13f, color = t.mut); PreviewBar(0.0) }
        Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { T("اسم المقطع", color = t.mut); Field(name, "مثال: تراويح 1445") { name = it } }
        listOf(Triple("من", s1, a1), Triple("إلى", s2, a2)).forEachIndexed { i, (l, s, a) -> Column(verticalArrangement = Arrangement.spacedBy(6.dp)) { T(l, color = t.mut); Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) { Picker("$s  ${Quran.surahs[s - 1].ar}", "السورة $l", Modifier.weight(1f)) { pick = i * 2 }; Picker("$a", "الآية $l", Modifier.width(110.dp)) { pick = i * 2 + 1 } } } }
        T(fail ?: if (to < from) "نهاية المقطع قبل بدايته." else "${Quran.text(from, to)}. عدد الآيات: ${to - from + 1}." + if (Quran.hizbOf(to) > Quran.hizbOf(from)) " يمر هذا المقطع بأكثر من حزب، وسنسألك بعد الحفظ متى يبدأ كل حزب." else "", 14f, color = if (fail != null || to < from) t.red else t.mut)
        WideButton(if (saving) "جارٍ الحفظ" else "حفظ المقطع", enabled = !saving && to >= from && (uri != null || preset != null)) {
            saving = true; fail = null; Preview.close()
            scope.launch { try { val p = Library.addMine(uri, preset?.file, name.trim().ifEmpty { "مقطع" }, from, to, if (preset != null) Catalog.dakheelName else null, preset?.source); close(); if (p.crossed.isNotEmpty()) Nav.open(Page.Cuts(p.id)) }
                catch (e: CancellationException) { throw e } catch (e: Exception) { fail = if (e is AppError) e.message else "تعذر حفظ الملف." } finally { saving = false } }
        }
    }
}
@Composable private fun Picker(text: String, label: String, modifier: Modifier, run: () -> Unit) { val t = LocalTheme.current; val s = RoundedCornerShape(14.dp); Row(modifier.press(0.98f, label = label, onClick = run).clip(s).background(t.surf).border(1.dp, t.off, s).heightIn(min = 50.dp).padding(horizontal = 14.dp), verticalAlignment = Alignment.CenterVertically) { T(text, modifier = Modifier.weight(1f), lines = 1); Ic(Icons.Rounded.KeyboardArrowDown, 20.dp, t.mut) } }
@Composable private fun PreviewBar(from: Double) = CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) { val t = LocalTheme.current
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) { IconBtn(if (Preview.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (Preview.playing) "إيقاف مؤقت" else "استماع", 28.dp) { Preview.toggle() }; Box(Modifier.weight(1f)) { Track(Preview.time, Preview.length, "الموضع في المقطع", { Preview.seek(it) }) {} }; T(clock(Preview.time), 13f, color = t.mut) } }

// Débuts de hizb dans un enregistrement

@Composable fun CutsPage(id: String, close: () -> Unit) {
    val t = LocalTheme.current; val p = Library.passage(id) ?: run { LaunchedEffect(Unit) { close() }; return }
    LazyColumn(Modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp, 0.dp, 20.dp, 30.dp)) {
        item { Column(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(10.dp)) { Head("متى يبدأ كل حزب؟", close); T("«${p.name}» يمر بأكثر من حزب. حدد لحظة بداية كل حزب ليُستعمل في كل واحد منها."); T("اختياري: الحزب الذي لا تحدد بدايته يبقى متصلًا بما قبله.", color = t.mut) } }
        items(p.crossed, key = { it }) { h -> val x = p.cuts[h]
            Column { Row(Modifier.fillMaxWidth().press(0.98f, label = "بداية الحزب $h") { Nav.open(Page.Instant(id, h)) }.heightIn(min = 72.dp), verticalAlignment = Alignment.CenterVertically) { Column(Modifier.weight(1f)) { T("الحزب $h", 18f, true); T(Quran.hizb(h).open, 18f, color = t.mut, font = Hafs, lines = 1, height = 1.7f) }
                Box(Modifier.clip(CircleShape).background(if (x == null) t.surf else t.gold).heightIn(min = 44.dp).padding(horizontal = 16.dp), Alignment.Center) { T(x?.let(::clock) ?: "تحديد", 16f, true, if (x == null) t.ink else t.onb) } }; Line() } }
        item { WideButton("تم", Modifier.padding(top = 18.dp), onClick = close) }
    }
}
@Composable fun InstantPage(id: String, h: Int, close: () -> Unit) {
    val t = LocalTheme.current; val c = LocalContext.current; val scope = rememberCoroutineScope(); val p = Library.passage(id) ?: return
    var text by remember { mutableStateOf("") }; var saving by remember { mutableStateOf(false) }; var fail by remember { mutableStateOf<String?>(null) }
    val guess = remember { p.cuts[h] ?: (p.start + (p.end - p.start) * Catalog.share(Quran.bounds(h).first, p.from, p.to)) }; val known = remember { h in p.cuts }
    LaunchedEffect(Unit) { if (Engine.playing) Engine.pause(); Preview.load(c, "debut", p, null, guess) }
    DisposableEffect(Unit) { onDispose { Preview.close() } }
    fun go() { val x = seconds(text); if (x == null) fail = "اكتب اللحظة هكذا: 1:05:30 أو 65:30" else { fail = null; Preview.seek(x) } }
    fun save(x: Double?) { saving = true; fail = null; Preview.pause(); scope.launch { try { Library.setCut(id, h, x); close() } catch (e: CancellationException) { throw e } catch (e: Exception) { fail = e.message } finally { saving = false } } }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), Arrangement.spacedBy(12.dp), Alignment.CenterHorizontally) {
        Head("بداية الحزب $h", close); T(Quran.hizb(h).open, 25f, color = t.gold, font = Hafs, align = TextAlign.Center, height = 1.8f)
        val (s, a) = Quran.place(Quran.bounds(h).first); T("${Quran.surahs[s - 1].ar}، الآية $a", color = t.mut); T(clock(Preview.time), 46f, true, height = 1.2f)
        T(if (known) "قف قبل أول كلمة من الحزب مباشرة." else "هذا تقدير فقط. استمع وصحّح حتى تصل إلى أول كلمة.", color = t.mut, align = TextAlign.Center)
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) { Track(Preview.time, p.end, "الموضع في المقطع", { Preview.seek(it) }) {}
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceEvenly, Alignment.CenterVertically) { listOf(-10, -1, 0, 1, 10).forEach { d -> if (d == 0) Box(Modifier.size(70.dp).press(0.92f, label = if (Preview.playing) "إيقاف مؤقت" else "تشغيل") { Preview.toggle() }.background(t.button, CircleShape), Alignment.Center) { Ic(if (Preview.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, 36.dp, t.onb) }
                else Box(Modifier.size(56.dp).press(0.9f) { Preview.seek(Preview.time + d) }, Alignment.Center) { T(if (d > 0) "+$d" else "−${-d}", 18f, true) } } } }
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) { Field(text, "أو اكتب اللحظة، مثال 1:05:30", Modifier.weight(1f), ::go) { text = it }; Quiet("انتقال") { go() } }
        fail?.let { T(it, color = t.red, align = TextAlign.Center) }
        WideButton("الحزب $h يبدأ هنا", enabled = !saving) { save(Preview.time) }
        if (known) Quiet("إزالة هذه اللحظة", t.red) { save(null) }
    }
}

// القارئ والمظهر

@Composable fun RecitersPage(close: () -> Unit) {
    val t = LocalTheme.current; var ask by remember { mutableStateOf<Reciter?>(null) }; val kept = Library.hizbs
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), Arrangement.spacedBy(14.dp)) {
        Head("القارئ", close); T("يبقى موضعك في الختمة كما هو عند تغيير القارئ، وتتابع من الآية نفسها.", 14f, color = t.mut)
        Catalog.reciters.forEach { r -> val size = remember(kept, r, Library.selected) { Library.size(r) }
            Option(r.name, r.detail, r.id == Library.selected.id) { Library.select(r); close() }
            if (size > 0) Row(Modifier.fillMaxWidth().padding(horizontal = 8.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) { T("على الهاتف: ${megas(size)}", 13f, color = t.mut); Quiet("حذف التنزيلات", t.red) { ask = r } } }
    }
    ask?.let { r -> Alert("حذف الملفات المنزّلة؟", "تبقى تلاوة ${r.name} متاحة عبر الإنترنت، وختمتك محفوظة.", "حذف", true, { ask = null }) { Library.deleteAudio(r) } }
}

@Composable fun ThemesPage(close: () -> Unit) {
    val t = LocalTheme.current; val c = LocalContext.current; var icon by remember { mutableIntStateOf(Store.p.getInt("icon", 0)) }
    Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp).padding(bottom = 24.dp), Arrangement.spacedBy(12.dp)) {
        Head("المظهر", close)
        Theme.all.indices.chunked(4).forEach { r -> Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) { r.forEach { i -> val x = Theme.all[i]; val on = i == Store.theme; val s = RoundedCornerShape(14.dp)
            Column(Modifier.weight(1f).press(label = x.name) { Store.chooseTheme(i); Engine.onChange?.invoke() }, Arrangement.spacedBy(5.dp), Alignment.CenterHorizontally) {
                Canvas(Modifier.fillMaxWidth().height(108.dp).clip(s).border(if (on) 3.dp else 1.dp, if (on) t.red else t.line, s)) {
                    drawRect(Brush.verticalGradient(listOf(x.hi, x.bg))); val w = 52.dp.toPx(); val h = 61.dp.toPx(); val ox = (size.width - w) / 2; val oy = 14.dp.toPx()
                    drawPath(Art.arch(w, h, ox, oy).asComposePath(), x.bg); drawPath(Art.arch(w, h, ox, oy, closed = false).asComposePath(), x.gold, style = Stroke(1.5.dp.toPx()))
                    drawLine(x.gold, center.copy(x = center.x - 12.dp.toPx(), y = 38.dp.toPx()), center.copy(x = center.x + 12.dp.toPx(), y = 38.dp.toPx()), 5.dp.toPx(), StrokeCap.Round)
                    drawLine(x.ink, center.copy(x = center.x - 10.dp.toPx(), y = 47.dp.toPx()), center.copy(x = center.x + 10.dp.toPx(), y = 47.dp.toPx()), 3.dp.toPx(), StrokeCap.Round)
                    val p = Art.star(size.width / 2, 75.dp.toPx(), 16.dp.toPx()).asComposePath(); drawPath(p, x.bg); drawPath(p, x.red, style = Stroke(1.8.dp.toPx())); drawCircle(x.b2, 9.dp.toPx(), center.copy(y = 75.dp.toPx()))
                }
                T(x.name, 12f, on, align = TextAlign.Center, lines = 2) } }
            repeat(4 - r.size) { Spacer(Modifier.weight(1f)) } } }
        T("أيقونة التطبيق", 24f, font = Ruqaa, modifier = Modifier.padding(top = 10.dp)); T("قد يعيد الهاتف ترتيب مكان الأيقونة بعد تغييرها.", 13f, color = t.mut)
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(vertical = 6.dp), Arrangement.spacedBy(12.dp)) { ICONS.forEachIndexed { i, r -> val s = RoundedCornerShape(16.dp)
            Image(painterResource(r), null, Modifier.size(66.dp).press(label = "أيقونة ${Theme.all[i].name}") { if (i != icon) { icon = i; setIcon(c, i) } }.clip(s).border(3.dp, if (i == icon) t.red else Color.Transparent, s).graphicsLayer { scaleX = 1.3f; scaleY = 1.3f }) } }
    }
}
private val ICONS = listOf(R.drawable.icon_0, R.drawable.icon_1, R.drawable.icon_2, R.drawable.icon_3, R.drawable.icon_4, R.drawable.icon_5, R.drawable.icon_6)
private fun setIcon(c: Context, i: Int) {
    Store.p.edit().putInt("icon", i).apply(); val pm = c.packageManager
    fun state(k: Int, on: Boolean) = pm.setComponentEnabledSetting(ComponentName(c, "ch.byzoukine.hizb.Icon$k"), if (on) PackageManager.COMPONENT_ENABLED_STATE_ENABLED else PackageManager.COMPONENT_ENABLED_STATE_DISABLED, PackageManager.DONT_KILL_APP)
    state(i, true); (0..6).filter { it != i }.forEach { state(it, false) }
}
