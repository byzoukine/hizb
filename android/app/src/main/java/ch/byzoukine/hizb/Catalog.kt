package ch.byzoukine.hizb

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.*

/** Portion d'un fichier : adresse ou chemin, et octets [from, to[. */
data class Slice(val src: String, val from: Long, val to: Long) { val size get() = to - from }

@Serializable data class RecPart(val s: Int, val from: Long, val to: Long, val size: Long, /** Octets par seconde. */ val rate: Double = 16000.0) {
    val bytes get() = to - from
    val length get() = bytes / rate
}
@Serializable data class RecCut(val parts: List<RecPart>, val marks: List<Double>, val length: Double) {
    val bytes get() = parts.sumOf { it.bytes }
}
@Serializable data class RecData(val base: String, val level: Double = -20.0, val hizbs: List<RecCut>, /** Sourates prises ailleurs. */ val other: Map<Int, String> = emptyMap())

/** Récitation continue d'un cheikh : pour chaque hizb, les octets exacts à prendre et le début de chaque verset. */
class Reciter(val id: String, val name: String, val detail: String, val data: RecData, val mixes: Boolean) {
    fun url(s: Int) = data.other[s] ?: (data.base + s.toString().padStart(3, '0') + ".mp3")
    fun cut(h: Int) = data.hizbs[h - 1]
    /** Vrai si ce verset ouvre une sourate enregistrée avec un autre débit : on change alors de source. */
    fun breaks(h: Int, verse: Int): Boolean {
        val p = cut(h).parts; val (s, a) = Quran.place(verse); if (a != 1) return false
        val i = p.indexOfFirst { it.s == s }; return i > 0 && kotlin.math.abs(p[i].rate - p[i - 1].rate) > 1
    }

    /** Octets des versets from..to du hizb, dans les fichiers en ligne ou dans le fichier téléchargé. */
    fun slices(h: Int, from: Int, to: Int, local: String?): List<Slice> {
        val c = cut(h); val a = byteAt(h, from); val b = byteAt(h, to + 1)
        if (local != null) return listOf(Slice(local, a, b))
        val out = ArrayList<Slice>(); var at = 0L
        for (p in c.parts) {
            val n = p.bytes; val x = maxOf(a, at); val y = minOf(b, at + n)
            if (x < y) out += Slice(url(p.s), p.from + x - at, p.from + y - at)
            at += n
        }
        return out
    }
    fun length(h: Int, from: Int, to: Int): Double {
        val c = cut(h); val low = Quran.bounds(h).first; val end = to - low + 1
        return (if (end >= c.marks.size) c.length else c.marks[end]) - c.marks[from - low]
    }
    private fun byteAt(h: Int, verse: Int): Long {
        val c = cut(h); val r = Quran.bounds(h); if (verse > r.last) return c.bytes
        val t = c.marks[verse - r.first]; val s = Quran.place(verse).first; var at = 0L; var time = 0.0
        for (p in c.parts) { if (p.s == s) return at + ((t - time).coerceAtLeast(0.0) * p.rate).toLong().coerceAtMost(p.bytes); at += p.bytes; time += p.length }
        return c.bytes
    }
}

/** Mesure d'un fichier en ligne : octets du son, débit, voix, volume. */
@Serializable data class Media(val size: Long = 0, val a: Long = 0, val b: Long = 0,
    /** Octets par seconde si le débit est constant ; sinon 0. */ val rate: Double = 0.0,
    val start: Double = 0.0, val end: Double = 0.0, val level: Double = -20.0,
    /** Débit variable : position d'une trame toutes les 5 secondes environ, et son instant. */
    val toc: List<Long> = emptyList(), val times: List<Double> = emptyList(), val dur: Double = 0.0)

data class Run(val from: Int, val to: Int, val start: Double, val end: Double, val cuts: Map<Int, Double>)
class Recording(val u: String, val t: String, val y: Int, val sz: Long, val s: Int?, val runs: List<Run>) {
    val hizbs: Set<Int> = runs.flatMap { (Quran.hizbOf(it.from)..Quran.hizbOf(it.to)).toList() }.toSet()
}

object Catalog {
    const val HARAM = "مصحف الحرم المكي"
    lateinit var reciters: List<Reciter> private set
    lateinit var media: Map<String, Media> private set
    lateinit var haramBase: String private set
    lateinit var haramFiles: Map<Int, String> private set
    lateinit var haramDetail: String private set
    lateinit var dakheelName: String private set
    lateinit var dakheelDetail: String private set
    lateinit var dakheelBase: String private set
    lateinit var recordings: List<Recording> private set
    val sorted by lazy { recordings.filter { it.runs.isNotEmpty() } }
    val unsorted by lazy { recordings.filter { it.runs.isEmpty() } }
    lateinit var byHizb: Map<Int, List<Recording>> private set
    /** Passages des collections, écoutables sans rien télécharger. */
    lateinit var haram: List<Passage> private set
    lateinit var dakheel: List<Passage> private set
    lateinit var byId: Map<String, Passage> private set

    fun load(c: Context) {
        fun rec(name: String): RecData = json.decodeFromString(Quran.asset(c, name))
        reciters = listOf(
            Reciter("dossari", "ياسر الدوسري", "المصحف المرتل، مع تلاوات جامع الدخيل والحرم المكي", rec("dossari.json"), true),
            Reciter("qatami", "ناصر القطامي", "المصحف المرتل، رواية حفص عن عاصم", rec("qatami.json"), false))
        media = json.decodeFromString(Quran.asset(c, "media.json"))
        val h = json.parseToJsonElement(Quran.asset(c, "haram.json")).jsonObject
        haramBase = h["base"]!!.jsonPrimitive.content
        haramDetail = h["detail"]!!.jsonPrimitive.content
        haramFiles = h["surahs"]!!.jsonArray.associate { it.jsonObject["s"]!!.jsonPrimitive.int to it.jsonObject["file"]!!.jsonPrimitive.content }
        haram = haramFiles.keys.sorted().mapNotNull { s ->
            val m = media["h:$s"] ?: return@mapNotNull null
            Passage("h:$s", Quran.surahs[s - 1].ar, Quran.verse(s, 1), Quran.verse(s, Quran.ayahCounts[s - 1]), m.start, m.end, m.level,
                group = HARAM, media = "h:$s")
        }
        val d = json.parseToJsonElement(Quran.asset(c, "dakheel.json")).jsonObject
        dakheelName = d["name"]!!.jsonPrimitive.content
        dakheelDetail = d["detail"]!!.jsonPrimitive.content
        dakheelBase = d["base"]!!.jsonPrimitive.content
        recordings = d["items"]!!.jsonArray.map { e ->
            val o = e.jsonObject
            Recording(o["u"]!!.jsonPrimitive.content, o["t"]!!.jsonPrimitive.content, o["y"]!!.jsonPrimitive.int,
                o["sz"]?.jsonPrimitive?.longOrNull ?: 0, o["s"]?.jsonPrimitive?.intOrNull,
                (o["r"] as? JsonArray).orEmpty().map { r ->
                    val a = r.jsonArray
                    Run(a[0].jsonPrimitive.int, a[1].jsonPrimitive.int, a[2].jsonPrimitive.double, a[3].jsonPrimitive.double,
                        (a.getOrNull(4) as? JsonObject).orEmpty().map { (k, v) -> k.toInt() to v.jsonPrimitive.double }.toMap())
                })
        }.filter { it.runs.isEmpty() || media[it.u] != null }
        byHizb = (1..60).associateWith { n -> sorted.filter { n in it.hizbs } }
        dakheel = sorted.flatMap { item ->
            val m = media[item.u]!!
            item.runs.mapIndexed { k, r ->
                val (s1, a1) = Quran.place(r.from); val (s2, a2) = Quran.place(r.to)
                Passage("dk:${item.u}:$k", Quran.surahs[s1 - 1].ar + " $a1–" + (if (s2 == s1) "" else Quran.surahs[s2 - 1].ar + " ") + "$a2، ${item.y}هـ",
                    r.from, r.to, if (r.start < 0) m.start else r.start, if (r.end < 0) m.end else minOf(r.end, m.end + 1), m.level,
                    cuts = r.cuts, group = dakheelName, media = item.u)
            }
        }.filter { it.start < it.end - 1 }
        byId = (haram + dakheel).associateBy { it.id }
    }

    fun url(key: String) = if (key.startsWith("h:")) haramBase + haramFiles[key.drop(2).toInt()] else "$dakheelBase$key.mp3"
    fun touching(hizbs: Set<Int>) = sorted.filter { r -> r.hizbs.any { it in hizbs } }

    /** Début de chaque verset si tout le Coran se suivait. Sert à estimer une place dans un autre enregistrement. */
    private val line: DoubleArray by lazy {
        val out = ArrayList<Double>(); var at = 0.0
        for (h in reciters[0].data.hizbs) { h.marks.forEach { out += at + it }; at += h.length }
        out += at
        out.toDoubleArray()
    }
    fun share(verse: Int, from: Int, to: Int) = (line[verse - 1] - line[from - 1]) / (line[to] - line[from - 1])
    fun verseAt(share: Double, from: Int, to: Int): Int {
        val t = line[from - 1] + share * (line[to] - line[from - 1])
        return (to downTo from).firstOrNull { line[it - 1] <= t } ?: from
    }
}

/** Un enregistrement pour un passage précis : d'une collection en ligne (media), ou un fichier de l'utilisateur (file). */
@Serializable data class Passage(
    val id: String, val name: String, val from: Int, val to: Int,
    /** Début et fin de la voix dans le fichier. */
    val start: Double, val end: Double, val level: Double,
    /** Instant où commence chaque hizb traversé, s'il est connu. */
    val cuts: Map<Int, Double> = emptyMap(),
    val group: String? = null, val media: String? = null, val file: String? = null,
    /** Enregistrement de la collection d'où vient un fichier classé par l'utilisateur. */
    val source: String? = null,
) {
    val crossed: List<Int> get() = ((Quran.hizbOf(from) + 1)..Quran.hizbOf(to)).toList()
    /** Parties utilisables séparément, coupées aux débuts de hizb connus. */
    val segments: List<IntRange> get() {
        val starts = listOf(from) + crossed.filter { cuts[it] != null }.map { Quran.bounds(it).first }
        return starts.indices.map { starts[it]..(if (it + 1 < starts.size) starts[it + 1] - 1 else to) }
    }
    private fun instant(verse: Int): Double? = when (verse) {
        from -> start
        to + 1 -> end
        else -> if (verse > 6236) null else Quran.hizbOf(verse).let { if (Quran.bounds(it).first == verse) cuts[it] else null }
    }
    fun slice(first: Int, last: Int): Pair<Double, Double>? {
        val a = instant(first) ?: return null; val b = instant(last + 1) ?: return null
        return if (a < b) a to b else null
    }
}
