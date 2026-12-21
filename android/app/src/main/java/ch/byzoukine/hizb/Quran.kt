package ch.byzoukine.hizb

import android.content.Context
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

val json = Json { ignoreUnknownKeys = true; encodeDefaults = true; coerceInputValues = true }

@Serializable data class Surah(val id: Int, val ar: String, val cal: String, val open: String)
@Serializable data class HizbPart(val s: Int, val a: Int, val b: Int)
@Serializable data class HizbInfo(val id: Int, val parts: List<HizbPart>, val open: String)
@Serializable data class QuranData(val surahs: List<Surah>, val icon: String, val hizbs: List<HizbInfo>)

/** Découpage des 60 hizbs, numérotation Hafs (6236 versets, comptés de 1 à 6236). */
object Quran {
    lateinit var data: QuranData private set
    val surahs get() = data.surahs
    lateinit var ayahCounts: IntArray private set
    private lateinit var offsets: IntArray
    private lateinit var bounds: List<IntRange>

    fun load(c: Context) {
        data = json.decodeFromString(asset(c, "quran.json"))
        ayahCounts = IntArray(114)
        for (h in data.hizbs) for (p in h.parts) ayahCounts[p.s - 1] = maxOf(ayahCounts[p.s - 1], p.b)
        offsets = IntArray(114)
        for (i in 1 until 114) offsets[i] = offsets[i - 1] + ayahCounts[i - 1]
        bounds = data.hizbs.map { h -> verse(h.parts.first().s, h.parts.first().a)..verse(h.parts.last().s, h.parts.last().b) }
    }

    fun asset(c: Context, name: String) = c.assets.open(name).bufferedReader().use { it.readText() }

    fun hizb(n: Int) = data.hizbs[n - 1]
    fun firstSurah(n: Int) = surahs[hizb(n).parts[0].s - 1]
    fun verse(surah: Int, ayah: Int) = offsets[surah - 1] + ayah
    fun place(verse: Int): Pair<Int, Int> {
        val i = offsets.indexOfLast { it < verse }.coerceAtLeast(0)
        return (i + 1) to (verse - offsets[i])
    }
    fun surahOf(verse: Int) = surahs[place(verse).first - 1]
    fun bounds(h: Int) = bounds[h - 1]
    fun hizbOf(verse: Int): Int = bounds.indexOfFirst { verse in it }.let { if (it < 0) 60 else it + 1 }

    fun range(n: Int): String {
        val p = hizb(n).parts; val f = p.first(); val l = p.last()
        val a = surahs[f.s - 1].ar; val b = surahs[l.s - 1].ar
        return if (p.size == 1) "$a، من ${f.a} إلى ${l.b}" else "من $a ${f.a} إلى $b ${l.b}"
    }
    fun text(from: Int, to: Int): String {
        val (s1, a1) = place(from); val (s2, a2) = place(to)
        if (s1 != s2) return "من ${surahs[s1 - 1].ar} $a1 إلى ${surahs[s2 - 1].ar} $a2"
        return "${surahs[s1 - 1].ar}، " + if (a1 == a2) "الآية $a1" else "من $a1 إلى $a2"
    }
}

fun two(n: Int) = n.toString().padStart(2, '0')

fun clock(t: Double): String {
    val s = t.coerceAtLeast(0.0).toInt()
    return if (s >= 3600) "${s / 3600}:${two(s / 60 % 60)}:${two(s % 60)}" else "${s / 60}:${two(s % 60)}"
}

/** « 3 س 25 د » ou « 25 د ». */
fun spoken(seconds: Double): String {
    val m = (seconds / 60).toInt()
    return if (m >= 60) "${m / 60} س" + (if (m % 60 > 0) " ${m % 60} د" else "") else "$m د"
}

/** « 850 م.ب » ou « 1.7 غ.ب ». */
fun megas(bytes: Long): String {
    val mb = bytes / 1_000_000.0
    if (mb >= 1000) { val d = Math.round(mb / 100); return "${d / 10}.${d % 10} غ.ب" }
    return "${Math.round(mb)} م.ب"
}

/** « 1:05:30 », « 65:30 » ou « 3930 » en secondes. Accepte aussi les chiffres arabes. */
fun seconds(text: String): Double? {
    val latin = text.trim().map { c -> if (c.isDigit()) ('0' + Character.getNumericValue(c)) else c }.joinToString("")
    val parts = latin.split(":")
    if (parts.size !in 1..3) return null
    var total = 0
    for (p in parts) {
        val n = p.toIntOrNull() ?: return null
        if (n !in 0 until 100_000) return null
        total = total * 60 + n
    }
    return total.toDouble()
}
