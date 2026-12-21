package ch.byzoukine.hizb

import android.content.Context
import android.content.Intent
import android.util.Log
import androidx.test.core.app.ApplicationProvider
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.*
import org.junit.After
import org.junit.Assert.*
import org.junit.FixMethodOrder
import org.junit.Test
import org.junit.runner.RunWith
import org.junit.runners.MethodSorters
import java.io.File
import kotlin.math.abs

@RunWith(AndroidJUnit4::class)
@FixMethodOrder(MethodSorters.NAME_ASCENDING)
class Essais {
    private val inst = InstrumentationRegistry.getInstrumentation()
    private val d = UiDevice.getInstance(inst)
    private val c = ApplicationProvider.getApplicationContext<Context>()
    private fun <T> ui(f: () -> T): T { var r: Result<T>? = null; inst.runOnMainSync { r = runCatching(f) }; return r!!.getOrThrow() }
    private fun shot(n: String) { Thread.sleep(700); val dir = File(c.getExternalFilesDir(null), "captures").apply { mkdirs() }; d.takeScreenshot(File(dir, "$n.png"), 0.45f, 80) }
    private fun until(what: String, s: Int = 30, f: () -> Boolean) { val t = System.currentTimeMillis() + s * 1000L; while (System.currentTimeMillis() < t) { if (ui(f)) return; Thread.sleep(200) }
        fail("$what — hizb=${ui { Engine.hizb }} t=${ui { Engine.time }} joue=${ui { Engine.playing }} attente=${ui { Engine.buffering }} message=${ui { Library.message }}") }
    private fun say(s: String) { Log.i("Essai", s); inst.sendStatus(0, android.os.Bundle().apply { putString("stream", "\nRAPPORT $s") }) }
    private fun launch() { c.startActivity(Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); d.wait(Until.hasObject(By.pkg(c.packageName)), 10_000); Thread.sleep(1500) }
    private fun tap(s: BySelector, what: String) { val o = d.wait(Until.findObject(s), 8000) ?: run { shot("echec-$what"); fail("introuvable : $what"); return }; o.click(); Thread.sleep(500) }
    private fun net(on: Boolean) { val v = if (on) "enable" else "disable"; d.executeShellCommand("svc wifi $v"); d.executeShellCommand("svc data $v"); until("réseau $v", 40) { Library.online == on }; if (on) Thread.sleep(2500) }
    private fun use(r: String, scope: Set<Int>) = ui { Library.message = null; Library.select(Catalog.reciters.first { it.id == r }); Engine.stop(); Engine.setUp(scope); if (!Store.onboarded) Store.finishOnboarding() }
    private fun moving(what: String, s: Int = 40) { until("$what : démarrage", s) { Engine.playing && !Engine.buffering && Engine.time > 0 }; val a = ui { Engine.time }; Thread.sleep(3000); val b = ui { Engine.time }; assertTrue("$what : n'avance pas ($a → $b)", b - a in 2.0..4.5) }

    @After fun fin() { if (!ui { Library.online }) net(true) }

    @Test fun a1_donnees() {
        for (r in Catalog.reciters) for (h in 1..60) { val b = Quran.bounds(h); val cut = r.cut(h)
            assertEquals("${r.id} $h repères", b.count(), cut.marks.size)
            assertTrue("${r.id} $h ordre", cut.marks.zipWithNext().all { it.first < it.second } && cut.marks.last() < cut.length)
            assertEquals("${r.id} $h durée", cut.length, cut.parts.sumOf { it.length }, 0.6)
            assertEquals(cut.bytes, r.slices(h, b.first, b.last, null).sumOf { it.size })
            var sum = 0L; for (v in b) sum += r.slices(h, v, v, null).sumOf { it.size }; assertEquals("${r.id} $h octets", cut.bytes, sum) }
        for (p in Catalog.haram + Catalog.dakheel) { val m = Catalog.media[p.media!!]!!; assertTrue("${p.id} bornes ${p.start} ${p.end}", p.start >= 0 && p.end > p.start + 1 && p.end <= m.dur + 1.5)
            for (s in p.segments) assertNotNull("${p.id} $s", p.slice(s.first, s.last)); if (m.rate > 0) assertTrue(Library.slice(p, p.start, p.end).size > 1000) }
        say("données : ${Catalog.haram.size} sourates du Haram, ${Catalog.sorted.size} tilawat classées, ${Catalog.unsorted.size} à classer")
    }
    @Test fun a2_tirage() {
        use("dossari", (1..60).toSet()); var mixed = 0; var tirages = 0; val seen = HashSet<String>()
        for (h in 1..60) repeat(25) { val p = ui { Engine.makePlan(h, tourMode = true) }; tirages++; var v = Quran.bounds(h).first
            for (x in p) { assertEquals("hizb $h", v, x.from); v = x.to + 1; x.passage?.let { seen += it.take(2) } }; assertTrue(v > Quran.bounds(h).last); if (p.any { it.passage != null }) mixed++ }
        assertTrue(mixed > 200); assertTrue("dk" in seen && "h:" in seen)
        use("dossari", setOf(1, 40)); repeat(60) { for (h in listOf(1, 40)) assertTrue("sort du محفوظ", ui { Engine.makePlan(h, tourMode = true) }.last().to <= Quran.bounds(h).last) }
        ui { Store.draw("dakheelDraw", false); Store.draw("haramDraw", false) }; for (h in 1..60) assertTrue(ui { Engine.makePlan(h) }.all { it.passage == null }); ui { Store.draw("dakheelDraw", true); Store.draw("haramDraw", true) }
        use("qatami", (1..60).toSet()); for (h in 1..60) repeat(5) { assertTrue("qatami mélangé", ui { Engine.makePlan(h) }.all { it.passage == null }) }
        say("tirage : $mixed hizbs sur $tirages contiennent un enregistrement")
    }
    @Test fun b1_premiere_ouverture() {
        ui { Engine.stop(); Store.p.edit().clear().commit(); Store.load(c); Engine.load(c) }
        launch(); shot("01-mahfoudi")
        d.findObject(UiSelector().text("التالي")).let { it.click(); Thread.sleep(400); assertNotNull("il faut choisir un hizb", d.findObject(By.textContains("ما الذي تحفظه"))) }
        for (i in 1..3) tap(By.desc("الحزب $i"), "hizb$i"); shot("02-choisi"); tap(By.text("التالي"), "suivant"); shot("03-qari")
        tap(By.text("ناصر القطامي"), "qatami"); shot("04-qatami"); tap(By.text("التالي"), "suivant2"); shot("05-ecoute"); tap(By.text("ابدأ"), "commencer"); Thread.sleep(1500); shot("06-accueil")
        assertEquals(setOf(1, 2, 3), ui { Engine.tour.scope }); assertEquals("qatami", ui { Library.selected.id }); assertTrue(ui { Store.onboarded })
        d.pressHome(); launch(); assertNull("la page de bienvenue revient", d.findObject(By.textContains("ما الذي تحفظه")))
        tap(By.desc("ابدأ الحزب 1"), "lecture"); moving("qatami en ligne"); shot("07-lecteur"); say("première ouverture : bon")
    }
    @Test fun b2_enchainement_en_ligne() {
        use("qatami", setOf(1, 58, 60)); ui { Engine.resumeTour() }; moving("hizb 1")
        ui { Engine.seek(Engine.duration - 12) }; until("passage au hizb 58", 40) { Engine.hizb == 58 }; moving("hizb 58")
        assertTrue(ui { 1 in Engine.tour.done && Engine.tour.hizb == 58 && Engine.stats.counts[1] != null })
        // Débuts de sourates à débits différents dans le même hizb.
        for (v in Quran.bounds(58).filter { Quran.place(it).second == 1 }.drop(1)) { val at = ui { val s = Engine.spans.first { v in it.piece.from..it.piece.to }; s.start + Library.selected.length(58, s.piece.from, v) - Library.selected.length(58, v, v) }; ui { Engine.seek(at - 3) }; until("sourate ${Quran.surahOf(v).ar}", 25) { Engine.time > at + 2 && Engine.verseAt(Engine.time) >= v } }
        ui { Engine.seek(Engine.duration - 6) }; until("passage au hizb 60", 40) { Engine.hizb == 60 }; moving("hizb 60")
        ui { Engine.seek(Engine.duration - 6) }; until("nouvelle khatma", 40) { Engine.hizb == 1 && Engine.tour.rounds == 1 }; moving("reprise au hizb 1"); say("enchaînement en ligne : bon")
    }
    @Test fun b3_enregistrements() {
        use("dossari", (1..60).toSet())
        fun type(p: Passage) = Catalog.media[p.media]!!.let { if (it.rate > 0) "cbr${(it.rate / 125).toInt()}" else if (it.toc.isEmpty()) "m4a" else "vbr" }
        val all = (Catalog.haram.filter { it.crossed.isEmpty() } + Catalog.dakheel.filter { it.crossed.isEmpty() }).groupBy { it.id.take(2) + type(it) }
        var bad = 0; var n = 0
        for ((k, list) in all) for (p in listOf(list.first(), list[list.size / 2]).distinct()) {
            val h = Quran.hizbOf(p.from); val last = Quran.bounds(h).last
            val plan = listOf(Piece(p.id, p.from, p.to)) + (if (p.to < last) listOf(Piece(null, p.to + 1, last)) else emptyList())
            ui { Library.message = null; Engine.open(h, plan = plan, tourMode = false) }; val len = p.end - p.start; n++
            try {
                until("$k ${p.id} démarrage", 40) { Engine.playing && !Engine.buffering && Engine.time > 0.5 }
                assertEquals("remplacé par la récitation", p.id, ui { Engine.spans[0].piece.passage })
                // Saut au milieu, puis près de la fin : le morceau doit finir à l'instant prévu.
                ui { Engine.seek(len / 2) }; until("$k ${p.id} milieu", 40) { !Engine.buffering && Engine.time > len / 2 + 0.6 }
                if (p.to < last) {
                    ui { Engine.seek(len - 5) }; until("$k ${p.id} fin", 40) { !Engine.buffering && Engine.time > len - 4.5 }
                    val left = len - ui { Engine.livePosition() / 1000.0 }; val t = System.currentTimeMillis(); until("$k ${p.id} suite", 20) { Engine.exo.currentMediaItemIndex == 1 }
                    val gap = (System.currentTimeMillis() - t) / 1000.0 - left; say("$k ${p.id} : fin à ${"%.2f".format(java.util.Locale.US, gap)} s près"); if (abs(gap) > 1.5) bad++
                } else say("$k ${p.id} : lecture et saut bons")
            } catch (e: Throwable) { bad++; say("ECHEC $k ${p.id} ${e.message}") }
        }
        assertEquals("$bad échecs sur $n", 0, bad)
    }
    @Test fun c1_telechargement_et_hors_ligne() {
        use("qatami", setOf(57, 60)); ui { Library.download(Library.hizbBatch(listOf(57), "essai")) }
        Thread.sleep(1200); d.executeShellCommand("cmd statusbar expand-notifications"); Thread.sleep(1500); shot("08-notif-telechargement"); d.executeShellCommand("cmd statusbar collapse")
        until("téléchargement", 240) { 57 in Library.hizbs && Library.progress == null }
        assertEquals(ui { Library.selected.cut(57).bytes }, Library.hizbFile(Library.selected, 57).length())
        net(false); try {
            assertTrue(ui { Engine.resumeTour() }); moving("hors ligne"); ui { Engine.seek(Engine.duration / 2) }; moving("saut hors ligne")
            ui { Library.message = null; Engine.open(60, tourMode = false) }; assertNotNull("message hors ligne", ui { Library.message }); assertEquals("la lecture en cours continue", 57, ui { Engine.hizb }); launch(); shot("09-hors-ligne")
            // Fin du hizb sans connexion : le suivant n'est pas là, tout s'arrête proprement.
            ui { Library.message = null; Engine.seek(Engine.duration - 5) }; until("arrêt propre", 30) { Engine.hizb == null && !Engine.playing }; assertEquals(60, ui { Engine.tour.hizb })
        } finally { net(true) }
        ui { Library.message = null }; assertTrue(ui { Engine.resumeTour() }); moving("retour en ligne"); say("téléchargement et hors ligne : bon")
    }
    @Test fun c2_coupure_pendant_la_lecture() {
        use("dossari", setOf(30)); ui { Store.draw("dakheelDraw", false); Store.draw("haramDraw", false); Engine.resumeTour() }; moving("avant coupure")
        net(false); ui { Engine.seek(Engine.duration * 0.8) }; val at = ui { Engine.time }; Thread.sleep(25_000)
        say("coupure : attente=${ui { Engine.buffering }} message=${ui { Library.message }}"); net(true)
        until("reprise seule après la coupure", 90) { Engine.playing && !Engine.buffering && Engine.time > at + 2 }; assertTrue("place perdue", ui { Engine.time } < at + 60)
        ui { Library.message = null; Store.draw("dakheelDraw", true); Store.draw("haramDraw", true) }; say("reprise après coupure : bonne")
    }
    @Test fun c3_reprise_de_telechargement() {
        use("dossari", setOf(12)); ui { Library.download(Library.hizbBatch(listOf(12), "essai")) }; val file = File(Library.hizbFile(Library.selected, 12).path + ".part"); val lim = System.currentTimeMillis() + 60_000; while (file.length() < 200_000 && System.currentTimeMillis() < lim) Thread.sleep(5)
        ui { Library.stopDownloads() }; Thread.sleep(800); val part = File(Library.hizbFile(Library.selected, 12).path + ".part").length(); assertTrue("rien gardé", part > 0)
        ui { Library.download(Library.hizbBatch(listOf(12), "essai")) }; until("fin", 240) { 12 in Library.hizbs }; assertEquals(ui { Library.selected.cut(12).bytes }, Library.hizbFile(Library.selected, 12).length())
        ui { Engine.open(12, plan = listOf(Piece(null, Quran.bounds(12).first, Quran.bounds(12).last)), tourMode = true) }; moving("fichier repris"); say("reprise de téléchargement : bonne")
    }
    @Test fun d1_ecran_eteint_et_commandes() {
        use("dossari", setOf(20, 21)); launch(); ui { Store.draw("dakheelDraw", false); Store.draw("haramDraw", false); Engine.resumeTour() }; moving("avant extinction")
        d.executeShellCommand("cmd statusbar expand-notifications"); Thread.sleep(2500); shot("10-notification"); assertTrue("notification de lecture absente", "ch.byzoukine.hizb" in d.executeShellCommand("dumpsys notification --noredact")); val s = d.executeShellCommand("dumpsys media_session"); say(s.lines().filter { "ch.byzoukine" in it || "metadata" in it || "state=PlaybackState" in it }.take(6).joinToString(" | ")); d.executeShellCommand("cmd statusbar collapse")
        assertTrue("session absente", "ch.byzoukine.hizb" in s); d.pressHome(); d.sleep(); val a = ui { Engine.time }; Thread.sleep(40_000); val b = ui { Engine.time }; assertTrue("écran éteint : $a → $b", b - a in 36.0..46.0)
        ui { Engine.seek(Engine.duration - 6) }; until("hizb suivant écran éteint", 40) { Engine.hizb == 21 }; moving("écran éteint, hizb 21")
        d.wakeUp(); Thread.sleep(1500); shot("11-verrouillage"); d.executeShellCommand("wm dismiss-keyguard")
        d.executeShellCommand("input keyevent KEYCODE_MEDIA_PAUSE"); until("pause des écouteurs", 10) { !Engine.playing }; d.executeShellCommand("input keyevent KEYCODE_MEDIA_PLAY"); until("lecture des écouteurs", 15) { Engine.playing }
        ui { Engine.pause() }; Thread.sleep(500); c.sendBroadcast(Intent(c, ToggleReceiver::class.java)); until("widget : lecture", 15) { Engine.playing }; c.sendBroadcast(Intent(c, ToggleReceiver::class.java)); until("widget : pause", 10) { !Engine.playing }
        ui { Store.draw("dakheelDraw", true); Store.draw("haramDraw", true) }; say("écran éteint, écouteurs, widget : bon")
    }
    @Test fun d2_mes_morceaux() {
        use("qatami", setOf(60)); net(true); val f = File(c.cacheDir, "essai.mp3"); val m = Catalog.haram.first { it.name == Quran.surahs[111].ar }
        java.net.URL(Catalog.url(m.media!!)).openStream().use { i -> f.outputStream().use { i.copyTo(it) } }
        val p = kotlinx.coroutines.runBlocking { Library.addMine(android.net.Uri.fromFile(f), null, "الإخلاص", Quran.verse(112, 1), Quran.verse(112, 4)) }
        say("mesure sur le téléphone ${p.start} ${p.end} ${p.level} ; mesure d'avance ${m.start} ${m.end} ${m.level}"); assertEquals(m.end, p.end, 0.4); assertEquals(m.level, p.level, 1.5)
        var got = false; repeat(40) { if (ui { Engine.makePlan(60) }.any { it.passage == p.id }) got = true }; assertTrue("jamais tiré", got)
        val b = Quran.bounds(60); ui { Engine.open(60, plan = listOf(Piece(null, b.first, p.from - 1), Piece(p.id, p.from, p.to), Piece(null, p.to + 1, b.last)), tourMode = true) }; moving("avec morceau")
        val s = ui { Engine.spans[1] }; ui { Engine.seek(s.start - 4) }; until("entre dans le morceau", 30) { Engine.currentPassage?.id == p.id }; until("en sort", 40) { Engine.time > s.start + s.length + 1 && Engine.currentPassage == null }
        ui { Engine.stop(); Library.deleteMine(p) }; assertFalse(Library.mineFile(p).exists()); say("مقاطعي : bon")
    }
    @Test fun e1_pages() {
        use("dossari", (1..60).toSet() - setOf(7, 9)); launch()
        ui { Engine.stop(); Nav.stack.clear() }; Thread.sleep(600); shot("20-accueil"); d.swipe(500, 1700, 500, 600, 20); shot("21-liste")
        tap(By.desc("الإحصائيات"), "stats"); shot("22-stats"); tap(By.desc("محفوظي"), "scope"); shot("23-mahfoudi"); tap(By.desc("تعديل"), "edit"); shot("24-tadil")
        for ((n, p) in listOf("25-haram" to Page.Haram, "26-dakheel" to Page.Dakheel, "27-maqati" to Page.Mine, "28-ajout" to Page.Add(null), "29-qari" to Page.Reciters, "30-themes" to Page.Themes, "31-debuts" to Page.Cuts("h:2"), "32-instant" to Page.Instant("h:2", 3))) { ui { Nav.open(p) }; Thread.sleep(900); shot(n); d.pressBack(); Thread.sleep(500); assertTrue("retour $n", ui { Nav.stack.isEmpty() }) }
        ui { Nav.open(Page.Dakheel) }; Thread.sleep(800); tap(By.text("للتصنيف"), "classer"); shot("33-classer"); ui { Nav.stack.clear() }
        for (i in 1..6) { ui { Store.chooseTheme(i) }; tap(By.desc("الختمة"), "accueil"); shot("4$i-theme"); if (i == 3) { ui { Engine.open(41, tourMode = true) }; moving("lecteur clair"); shot("40-lecteur-clair"); ui { Engine.stop() } } }
        ui { Store.chooseTheme(0) }
        for (n in listOf(0, 1)) { val b = ui { Art.widget(400, 400, 2.5f, HizbWidget.State(23 + n * 35, if (n == 0) "المؤمنون" else "الأحقاف", 12, 60, n == 1, n * 3)) }; File(c.getExternalFilesDir(null), "captures/50-widget$n.png").outputStream().use { b.compress(android.graphics.Bitmap.CompressFormat.PNG, 90, it) } }
    }
}
