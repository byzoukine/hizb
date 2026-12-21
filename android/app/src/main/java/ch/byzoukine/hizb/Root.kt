package ch.byzoukine.hizb

import androidx.activity.compose.BackHandler
import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.*
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.lazy.*
import androidx.compose.foundation.lazy.grid.*
import androidx.compose.foundation.shape.*
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.outlined.*
import androidx.compose.material.icons.rounded.*
import androidx.compose.runtime.*
import androidx.compose.ui.*
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.*

enum class Tab(val title: String) { KHATMA("الختمة"), STATS("الإحصائيات"), SCOPE("محفوظي"), EDIT("تعديل") }

/** Les pages qui s'ouvrent par-dessus l'app, la dernière au-dessus. */
sealed interface Page {
    data object Player : Page; data object Reciters : Page; data object Themes : Page
    data object Haram : Page; data object Dakheel : Page; data object Mine : Page
    class Add(val preset: Preset?) : Page
    class Cuts(val id: String) : Page; class Instant(val id: String, val hizb: Int) : Page
}
object Nav {
    val stack = mutableStateListOf<Page>()
    fun open(p: Page) { if (stack.lastOrNull() != p) stack += p }
    fun back() { stack.removeLastOrNull() }
}

@Composable fun Root() {
    Box(Modifier.fillMaxSize()) {
        Backdrop()
        AnimatedContent(Store.onboarded, transitionSpec = { fadeIn(tween(500)) togetherWith fadeOut(tween(300)) }, label = "accueil") { ready -> if (ready) Home() else Welcome() }
        Library.message?.let { Alert(it, "", "حسنًا", false, { Library.message = null }) }
    }
}

@Composable private fun Home() {
    var tab by rememberSaveableTab(); val t = LocalTheme.current; val list = rememberLazyListState()
    BackHandler(tab != Tab.KHATMA) { tab = Tab.KHATMA }
    // Une seule fois : sans cette autorisation, la progression des téléchargements ne s'affiche pas.
    val ask = androidx.activity.compose.rememberLauncherForActivityResult(androidx.activity.result.contract.ActivityResultContracts.RequestPermission()) {}
    val c = androidx.compose.ui.platform.LocalContext.current
    LaunchedEffect(Unit) { if (android.os.Build.VERSION.SDK_INT >= 33 && !Store.p.getBoolean("asked", false)) { Store.p.edit().putBoolean("asked", true).apply()
        if (c.checkSelfPermission("android.permission.POST_NOTIFICATIONS") != android.content.pm.PackageManager.PERMISSION_GRANTED) ask.launch("android.permission.POST_NOTIFICATIONS") } }
    val h = Engine.hizb; var before by remember { mutableStateOf(h) }
    LaunchedEffect(h) { if (before == null && h != null) Nav.open(Page.Player); if (h == null) Nav.stack.remove(Page.Player); before = h }
    Box(Modifier.fillMaxSize()) {
        AnimatedContent(tab, Modifier.fillMaxSize().statusBarsPadding(), transitionSpec = {
            val d = if (targetState.ordinal > initialState.ordinal) -60 else 60
            (fadeIn(tween(260)) + slideInHorizontally(tween(320)) { d }) togetherWith fadeOut(tween(140))
        }, label = "onglet") {
            when (it) { Tab.KHATMA -> Khatma(list); Tab.STATS -> StatsPage(); Tab.SCOPE -> ScopePage(); Tab.EDIT -> EditPage() }
        }
        Column(Modifier.align(Alignment.BottomCenter).fillMaxWidth().background(Brush.verticalGradient(0f to t.bg.copy(alpha = 0f), 0.5f to t.bg)).navigationBarsPadding().padding(top = 24.dp, bottom = 8.dp), Arrangement.spacedBy(10.dp), Alignment.CenterHorizontally) {
            AnimatedVisibility(h != null, enter = fadeIn() + expandVertically(), exit = fadeOut() + shrinkVertically()) { MiniPlayer() }
            Row(Modifier.shadow(12.dp, CircleShape).background(t.surf, CircleShape).padding(5.dp), Arrangement.spacedBy(4.dp)) {
                Tab.entries.forEach { x ->
                    val on = x == tab; val c by animateColorAsState(if (on) t.on else Color.Transparent, label = "menu")
                    val v = when (x) { Tab.KHATMA -> if (on) Icons.Rounded.Home else Icons.Outlined.Home; Tab.STATS -> Icons.Rounded.BarChart; Tab.SCOPE -> if (on) Icons.Rounded.Bookmark else Icons.Outlined.BookmarkBorder; Tab.EDIT -> if (on) Icons.Rounded.Edit else Icons.Outlined.Edit }
                    Box(Modifier.press(0.9f, label = x.title) { tab = x }.clip(CircleShape).background(c).size(68.dp, 50.dp), Alignment.Center) { Ic(v, 25.dp, if (on) t.ink else t.mut) }
                }
            }
        }
        Nav.stack.forEachIndexed { i, p -> key(p) { Sheet(p, i == Nav.stack.lastIndex) } }
    }
}
@Composable private fun rememberSaveableTab() = androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(Tab.KHATMA) }

@Composable private fun Sheet(p: Page, top: Boolean) {
    val t = LocalTheme.current; val shown = remember { Animatable(1f) }; val scope = rememberCoroutineScope()
    LaunchedEffect(Unit) { shown.animateTo(0f, tween(320, easing = FastOutSlowInEasing)) }
    var drag by remember { mutableFloatStateOf(0f) }
    BackHandler(top) { Nav.stack.remove(p) }
    Box(Modifier.fillMaxSize().graphicsLayer { translationY = size.height * shown.value + drag }.background(t.bg)
        .pointerInput(Unit) { detectTapGestures { } }
        .then(if (p == Page.Player) Modifier.background(Brush.verticalGradient(0f to t.hi, 0.62f to t.bg)).pointerInput(Unit) {
            detectVerticalDragGestures(onDragEnd = { if (drag > 260) Nav.stack.remove(p) else drag = 0f }, onDragCancel = { drag = 0f }) { _, d -> drag = (drag + d).coerceAtLeast(0f) }
        } else Modifier).systemBarsPadding().imePadding()) {
        val close = { Nav.stack.remove(p); Unit }
        when (p) {
            Page.Player -> PlayerPage(close); Page.Reciters -> RecitersPage(close); Page.Themes -> ThemesPage(close)
            Page.Haram -> HaramPage(close); Page.Dakheel -> DakheelPage(close); Page.Mine -> MinePage(close)
            is Page.Add -> AddPage(p.preset, close); is Page.Cuts -> CutsPage(p.id, close); is Page.Instant -> InstantPage(p.id, p.hizb, close)
        }
    }
}

@Composable private fun MiniPlayer() {
    val t = LocalTheme.current; val n = Engine.hizb ?: return; val s = Engine.surah
    Row(Modifier.padding(horizontal = 14.dp).fillMaxWidth().clip(RoundedCornerShape(22.dp)).background(t.surf).padding(start = 16.dp, end = 6.dp, top = 5.dp, bottom = 5.dp), verticalAlignment = Alignment.CenterVertically) {
        Row(Modifier.weight(1f).press(0.98f, label = "فتح المشغل") { Nav.open(Page.Player) }, Arrangement.spacedBy(12.dp), Alignment.CenterVertically) {
            T(s.cal, 34f, color = t.gold, font = SurahNames, height = 1.3f, lines = 1)
            Column { T("الحزب $n، ${s.ar}", 15f, true, lines = 1); T("${if (Engine.inTour) "الختمة" else "استماع حر"}، ${clock(Engine.time)}", 13f, color = t.mut) }
        }
        Box(Modifier.size(48.dp).press(0.88f, label = if (Engine.playing) "إيقاف مؤقت" else "تشغيل") { Engine.toggle() }, Alignment.Center) {
            if (Engine.buffering) Spinner(22.dp, t.gold) else Ic(if (Engine.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, 30.dp)
        }
    }
}

@Composable private fun Khatma(state: LazyListState) {
    val t = LocalTheme.current; val tour = Engine.tour
    LazyColumn(Modifier.fillMaxSize(), state, PaddingValues(start = 20.dp, end = 20.dp, bottom = 190.dp)) {
        item {
            Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                Spacer(Modifier.size(48.dp))
                Row(Modifier.press(label = "تغيير القارئ") { Nav.open(Page.Reciters) }.heightIn(min = 48.dp), Arrangement.spacedBy(4.dp), Alignment.CenterVertically) { T(Library.selected.name, 15f, color = t.mut); Ic(Icons.Rounded.KeyboardArrowDown, 20.dp, t.mut) }
                IconBtn(Icons.Outlined.Palette, "المظهر") { Nav.open(Page.Themes) }
            }
            Hero(tour)
            Row(Modifier.fillMaxWidth().padding(top = 22.dp), Arrangement.SpaceBetween, Alignment.CenterVertically) { T("الأحزاب", 28f, font = Ruqaa); DownloadMine(tour) }
        }
        items(60, key = { it }) { HizbRow(it + 1) }
    }
}
@Composable private fun DownloadMine(tour: Tour) {
    val g = "rec:" + Library.selected.id; val p = Library.progress; val left = tour.scope.filter { it !in Library.hizbs }
    if (p != null && p.group == g) Quiet(if (p.waiting) "بانتظار الاتصال، إيقاف" else "إيقاف (${p.done + 1}/${p.total})") { Library.stopDownloads() }
    else if (left.isNotEmpty() && !Library.busy(g)) { val b = remember(left, g) { Library.hizbBatch(left, Library.selected.name).size }; Quiet("تنزيل محفوظي · ${megas(b)}") { Library.download(Library.hizbBatch(left, Library.selected.name)) } }
}

@Composable private fun Hero(tour: Tour) {
    val t = LocalTheme.current; val n = tour.hizb; val s = Engine.tourSurah; val on = Engine.playing && Engine.inTour
    Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
        ArchScene(Modifier.fillMaxWidth().height(396.dp), tour) { w ->
            AnimatedContent(n * 1000 + s.id, transitionSpec = { (fadeIn(tween(420)) + slideInVertically { 30 }) togetherWith fadeOut(tween(200)) }, label = "titre") { k ->
                val hz = k / 1000; val su = Quran.surahs[k % 1000 - 1]
                Column(Modifier.width(w * 0.68f), horizontalAlignment = Alignment.CenterHorizontally) {
                    T("الحزب $hz", 24f, true, height = 1.3f)
                    Fit(su.cal, w.value * 0.215f, t.gold, SurahNames, height = 1.35f)
                    Fit(if (su.id == Quran.firstSurah(hz).id) Quran.hizb(hz).open else su.open, w.value * 0.076f, t.ink, Hafs, lines = 2, height = 1.75f)
                    Spacer(Modifier.height(w * 0.12f))
                }
            }
        }
        Box(Modifier.up(72.dp)) { Medal(148.dp, if (on) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (on) "إيقاف مؤقت" else Engine.resumeTitle, on, on && Engine.buffering) { if (on) Engine.pause() else Engine.resumeTour() } }
        Column(horizontalAlignment = Alignment.CenterHorizontally) {
            T(if (on) "جارٍ الاستماع" else Engine.resumeTitle, 17f, true)
            T("أتممت ${tour.doneCount} من ${tour.scope.size}، الختمة ${tour.rounds + 1}", 15f, color = t.mut)
            if (!Library.online) T("غير متصل: يعمل ما هو منزّل فقط", 13f, true, t.red)
        }
    }
}

@Composable fun HizbRow(h: Int, note: String? = null) {
    val t = LocalTheme.current; val tour = Engine.tour; val current = h == tour.hizb; val done = h in tour.done; val mod = Modifier.fillMaxWidth().alpha(if (note == null && !current && h !in tour.scope) 0.5f else 1f)
    Column(mod) {
        Row((if (current) Modifier.clip(RoundedCornerShape(20.dp)).background(Brush.horizontalGradient(listOf(t.surf, t.on))) else Modifier).fillMaxWidth().heightIn(min = 96.dp).padding(vertical = 8.dp, horizontal = if (current) 8.dp else 0.dp), verticalAlignment = Alignment.CenterVertically) {
            Row(Modifier.weight(1f).press(0.98f, label = "الحزب $h") { if (current) Engine.resumeTour() else Engine.open(h, tourMode = false) }, Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
                StarBadge("$h", 74.dp, 28f, if (current) t.gold else t.surf, if (current || done) t.gold else t.off, if (done) 2f else 1.2f, if (current) t.onb else if (done) t.gold else t.ink)
                Column(Modifier.weight(1f)) { T(Quran.hizb(h).open, 20f, font = Hafs, height = 1.7f, lines = 3); T(note ?: Quran.range(h), 13f, color = if (current) t.gold else t.mut) }
            }
            Box(Modifier.size(48.dp), Alignment.Center) {
                val g = "rec:" + Library.selected.id
                if (h in Library.hizbs) Ic(Icons.Rounded.DownloadDone, 22.dp, t.gold)
                else if (Library.fetching == Library.hizbFile(Library.selected, h).path) Spinner(22.dp, t.gold)
                else IconBtn(Icons.Outlined.Download, "تنزيل الحزب $h", 22.dp, color = t.mut) { Library.download(Library.hizbBatch(listOf(h), "الحزب $h")) }
            }
        }
        if (!current) Line()
    }
}

// Lecteur

@Composable private fun PlayerPage(close: () -> Unit) {
    val t = LocalTheme.current; val n = Engine.hizb ?: Engine.tour.hizb; var drag by remember { mutableStateOf<Double?>(null) }
    val s = Engine.surahAt(drag ?: Engine.time); val open = if (s.id == Quran.firstSurah(n).id) Quran.hizb(n).open else s.open
    Column(Modifier.fillMaxSize().padding(horizontal = 22.dp).padding(bottom = 12.dp), Arrangement.spacedBy(6.dp), Alignment.CenterHorizontally) {
        Box(Modifier.fillMaxWidth()) { IconBtn(Icons.Rounded.KeyboardArrowDown, "إغلاق", 30.dp, onClick = close); T(if (Engine.inTour) "الختمة" else "استماع حر", 15f, color = t.mut, modifier = Modifier.align(Alignment.Center)) }
        ArchScene(Modifier.fillMaxWidth().weight(1f)) { w ->
            AnimatedContent(n * 1000 + s.id, transitionSpec = { (fadeIn(tween(420)) + slideInVertically { 30 }) togetherWith fadeOut(tween(200)) }, label = "sourate") { k ->
                Column(Modifier.width(w * 0.72f).padding(top = w * 0.1f), horizontalAlignment = Alignment.CenterHorizontally) {
                    Fit(Quran.surahs[k % 1000 - 1].cal + Quran.data.icon, w.value * 0.25f, t.gold, SurahNames, height = 1.35f)
                    Fit(if (k == n * 1000 + s.id) open else "", w.value * (if (open.length > 52) 0.08f else 0.095f), t.ink, Hafs, lines = 3, height = 1.75f)
                }
            }
        }
        T("الحزب $n", 27f, font = Ruqaa)
        val p = Engine.currentPassage
        if (p != null) T(when (p.group) { Catalog.HARAM -> "من الحرم المكي: "; Catalog.dakheelName -> "من جامع الدخيل: "; else -> "مقطعك: " } + p.name.removeSuffix(" (الدخيل)"), 14.5f, color = t.red, lines = 1) else T(Quran.range(n), 14.5f, color = t.mut, lines = 1)
        CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
            Column(Modifier.fillMaxWidth()) {
                Canvas(Modifier.fillMaxWidth().height(5.dp)) {
                    val d = Engine.duration.coerceAtLeast(1.0)
                    for (x in Engine.spans) if (x.piece.passage != null) drawRoundRect(t.red, Offset((size.width * x.start / d).toFloat(), 0f), geometrySize((size.width * x.length / d).toFloat().coerceAtLeast(5.dp.toPx()), size.height), androidx.compose.ui.geometry.CornerRadius(size.height))
                }
                Track(drag ?: Engine.time, Engine.duration, "الموضع في الحزب", { drag = it }) { drag?.let(Engine::seek); drag = null }
                Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween) { T(clock(drag ?: Engine.time), 13f, color = t.mut); T(clock(Engine.duration), 13f, color = t.mut) }
                Row(Modifier.fillMaxWidth(), Arrangement.SpaceBetween, Alignment.CenterVertically) {
                    IconBtn(Icons.Rounded.SkipPrevious, "الحزب السابق", 32.dp) { Engine.step(-1) }
                    Skip("رجوع 15 ثانية", false) { Engine.skip(-15.0) }
                    Medal(136.dp, if (Engine.playing) Icons.Rounded.Pause else Icons.Rounded.PlayArrow, if (Engine.playing) "إيقاف مؤقت" else "تشغيل", Engine.playing, Engine.buffering) { Engine.toggle() }
                    Skip("تقديم 15 ثانية", true) { Engine.skip(15.0) }
                    IconBtn(Icons.Rounded.SkipNext, "الحزب التالي", 32.dp) { Engine.step(1) }
                }
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Chip("تكرار الحزب", Icons.Rounded.Repeat, Engine.repeats) { Engine.toggleRepeat() }
            if (!Engine.inTour) Chip("الختمة من هنا", null, false) { Engine.continueTourHere() }
        }
    }
}
private fun geometrySize(w: Float, h: Float) = androidx.compose.ui.geometry.Size(w, h)
@Composable private fun Skip(label: String, ahead: Boolean, run: () -> Unit) = Box(Modifier.size(48.dp).press(0.88f, label = label, onClick = run), Alignment.Center) {
    Ic(Icons.Rounded.Replay, 36.dp, modifier = Modifier.graphicsLayer { if (ahead) scaleX = -1f }); T("15", 10f, true, modifier = Modifier.padding(top = 4.dp), height = 1f)
}
@Composable private fun Chip(title: String, icon: androidx.compose.ui.graphics.vector.ImageVector?, on: Boolean, run: () -> Unit) {
    val t = LocalTheme.current; val c by animateColorAsState(if (on) t.gold else t.surf, label = "puce")
    Row(Modifier.press(onClick = run).clip(CircleShape).background(c).heightIn(min = 46.dp).padding(horizontal = 20.dp), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { if (icon != null) Ic(icon, 20.dp, if (on) t.bg else t.ink); T(title, 15f, on, if (on) t.bg else t.ink) }
}

// محفوظي

@Composable fun ScopeGrid(chosen: Set<Int>, modifier: Modifier = Modifier, bottom: Dp = 190.dp, header: @Composable () -> Unit, change: (Set<Int>) -> Unit) {
    val t = LocalTheme.current
    LazyVerticalGrid(GridCells.Fixed(5), modifier.fillMaxSize(), contentPadding = PaddingValues(20.dp, 0.dp, 20.dp, bottom), verticalArrangement = Arrangement.spacedBy(6.dp), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
        item(span = { GridItemSpan(5) }) { Column(Modifier.padding(bottom = 8.dp), Arrangement.spacedBy(12.dp)) { header()
            Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(8.dp), Alignment.CenterVertically) { Pill("الكل") { change((1..60).toSet()) }; Pill("مسح") { change(emptySet()) }; Spacer(Modifier.weight(1f)); T("${chosen.size} من 60", 15f, true, t.gold) } } }
        items(60) { i ->
            val h = i + 1; val on = h in chosen; val c by animateColorAsState(if (on) t.gold else Color.Transparent, tween(200), label = "hizb"); val ink = if (on) (if (t.light) Color.White else t.onb) else t.mut; val sh = RoundedCornerShape(12.dp)
            Column(Modifier.press(0.94f, label = "الحزب $h") { change(if (on) chosen - h else chosen + h) }.clip(sh).background(c).border(1.dp, if (on) t.gold else t.line, sh).heightIn(min = 62.dp).padding(2.dp), Arrangement.Center, Alignment.CenterHorizontally) { T("$h", 18f, true, ink, height = 1.2f); T(Quran.firstSurah(h).ar, 11.5f, color = ink, lines = 1, height = 1.3f) }
        }
    }
}
@Composable private fun ScopePage() {
    val t = LocalTheme.current; var chosen by remember { mutableStateOf(Engine.tour.scope) }
    ScopeGrid(chosen, header = { T("محفوظي", 38f, font = Ruqaa); T("اختر الأحزاب التي تدخل في ختمتك. الباقي يبقى متاحًا للاستماع الحر.", color = t.mut)
        if (chosen.isEmpty()) T("اختر حزبًا واحدًا على الأقل.", 14f, true, t.red) }) { chosen = it; Engine.setScope(it) }
}

// Première ouverture

@Composable private fun Welcome() {
    val t = LocalTheme.current; var step by androidx.compose.runtime.saveable.rememberSaveable { mutableIntStateOf(0) }
    var saved by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(intArrayOf()) }; val chosen = saved.toSet(); var reciter by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf("") }; var keep by androidx.compose.runtime.saveable.rememberSaveable { mutableStateOf(false) }
    BackHandler(step > 0) { step-- }
    Column(Modifier.fillMaxSize().systemBarsPadding()) {
        Row(Modifier.fillMaxWidth().padding(20.dp, 14.dp), Arrangement.spacedBy(6.dp)) { repeat(3) { i -> val c by animateColorAsState(if (i <= step) t.gold else t.line, label = "etape"); Box(Modifier.weight(1f).height(4.dp).clip(CircleShape).background(c)) } }
        AnimatedContent(step, Modifier.weight(1f), transitionSpec = { val d = if (targetState > initialState) -80 else 80; (fadeIn(tween(300)) + slideInHorizontally { d }) togetherWith fadeOut(tween(150)) }, label = "etapes") { s ->
            when (s) {
                0 -> ScopeGrid(chosen, bottom = 20.dp, header = { T("ما الذي تحفظه؟", 36f, font = Ruqaa); T("اختر الأحزاب التي تريد مراجعتها. يمكنك تغييرها في أي وقت من «محفوظي».", color = t.mut) }) { saved = it.toIntArray() }
                1 -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp), Arrangement.spacedBy(14.dp)) {
                    T("بصوت من تستمع؟", 36f, font = Ruqaa); T("يمكنك تغيير القارئ لاحقًا من أعلى الشاشة الرئيسية.", color = t.mut)
                    Catalog.reciters.forEach { r -> Option(r.name, r.detail, reciter == r.id) { reciter = r.id } }
                }
                else -> Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()).padding(horizontal = 20.dp), Arrangement.spacedBy(14.dp)) {
                    val r = Catalog.reciters.firstOrNull { it.id == reciter } ?: Catalog.reciters[0]
                    T("كيف تستمع؟", 36f, font = Ruqaa); T("يمكنك الجمع بينهما: ما تنزّله يعمل دون اتصال، والباقي يُسمع عبر الإنترنت.", color = t.mut)
                    Option("عبر الإنترنت", "تبدأ الآن دون تنزيل أي شيء. يلزم اتصال أثناء الاستماع.", !keep) { keep = false }
                    Option("تنزيل محفوظي", "عدد الأحزاب: ${chosen.size}، ${megas(chosen.sumOf { r.cut(it).bytes })}. يعمل بعدها دون اتصال.", keep) { keep = true }
                }
            }
        }
        val ok = when (step) { 0 -> chosen.isNotEmpty(); 1 -> reciter.isNotEmpty(); else -> true }
        WideButton(if (step < 2) "التالي" else "ابدأ", Modifier.padding(20.dp, 12.dp), ok) {
            if (step < 2) step++ else {
                Library.select(Catalog.reciters.first { it.id == reciter }); Engine.setUp(chosen)
                Store.finishOnboarding(); if (keep) Library.download(Library.hizbBatch(chosen, Library.selected.name))
            }
        }
    }
}
@Composable fun Option(title: String, text: String, on: Boolean, run: () -> Unit) {
    val t = LocalTheme.current; val c by animateColorAsState(if (on) t.gold else t.line, label = "choix"); val s = RoundedCornerShape(18.dp)
    Row(Modifier.fillMaxWidth().press(0.98f, onClick = run).clip(s).background(t.surf).border(if (on) 2.dp else 1.dp, c, s).padding(18.dp), Arrangement.spacedBy(14.dp), Alignment.CenterVertically) {
        Column(Modifier.weight(1f)) { T(title, 19f, true); T(text, 14f, color = t.mut) }
        Ic(if (on) Icons.Rounded.CheckCircle else Icons.Outlined.Circle, 26.dp, if (on) t.gold else t.off)
    }
}
