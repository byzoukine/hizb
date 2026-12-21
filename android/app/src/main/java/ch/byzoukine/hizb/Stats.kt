package ch.byzoukine.hizb

import kotlinx.serialization.Serializable
import java.time.LocalDate

enum class Period(val title: String, val length: Int?) { WEEK("7 أيام", 7), MONTH("30 يومًا", 30), YEAR("سنة", 365), ALL("الكل", null) }
data class Bar(val label: String, val detail: String, val seconds: Double, val now: Boolean)

/** Secondes par jour, hizbs écoutés en entier, khatmas terminées. */
@Serializable data class Stats(
    val days: Map<String, Double> = emptyMap(),
    val counts: Map<Int, Int> = emptyMap(),
    val log: Map<String, Map<Int, Int>> = emptyMap(),
    val rounds: List<String> = emptyList(),
) {
    data class Summary(val seconds: Double, val before: Double?, val activeDays: Int, val average: Double, val counts: Map<Int, Int>,
                       val rounds: Int, val best: Pair<String, Double>?, val longest: Int) { val completed get() = counts.values.sum() }

    fun heard(hizb: Int, day: String = key()): Stats {
        val l = log[day].orEmpty()
        return copy(counts = counts + (hizb to (counts[hizb] ?: 0) + 1), log = log + (day to (l + (hizb to (l[hizb] ?: 0) + 1))))
    }
    fun listened(s: Double, day: String = key()) = copy(days = days + (day to (days[day] ?: 0.0) + s))
    val today get() = days[key()] ?: 0.0

    fun summary(p: Period): Summary {
        val first = p.length?.let { key(LocalDate.now().minusDays(it - 1L)) } ?: ""
        val inside = days.filter { it.key >= first && it.value >= 1 }
        val seconds = inside.values.sum(); val active = inside.values.count { it >= 60 }
        var before: Double? = null; var c = counts
        if (p.length != null) {
            val old = key(LocalDate.now().minusDays(2L * p.length - 1))
            before = days.filter { it.key >= old && it.key < first }.values.sum().takeIf { it >= 60 }
            val m = HashMap<Int, Int>()
            for ((d, h) in log) if (d >= first) for ((k, v) in h) m[k] = (m[k] ?: 0) + v
            c = m
        }
        return Summary(seconds, before, active, if (active == 0) 0.0 else seconds / active, c, rounds.count { it >= first },
            inside.maxByOrNull { it.value }?.let { it.key to it.value }, longest(inside))
    }
    private fun ordinals(d: Map<String, Double>) = d.filter { it.value >= 60 }.keys.map { LocalDate.parse(it).toEpochDay() }
    private fun longest(d: Map<String, Double>): Int {
        var best = 0; var run = 0; var last = Long.MIN_VALUE
        for (n in ordinals(d).sorted()) { run = if (n - 1 == last) run + 1 else 1; best = maxOf(best, run); last = n }
        return best
    }
    /** Jours de suite avec au moins une minute. Aujourd'hui ne casse pas la série s'il est encore vide. */
    val streak: Int get() {
        val on = ordinals(days).toSet(); val now = LocalDate.now().toEpochDay()
        var day = if (now in on) now else now - 1; var n = 0
        while (day in on) { n++; day-- }
        return n
    }
    fun bars(p: Period): List<Bar> {
        val today = LocalDate.now()
        if (p == Period.WEEK || p == Period.MONTH) {
            val n = p.length!!; val names = listOf("اثنين", "ثلاثاء", "أربعاء", "خميس", "جمعة", "سبت", "أحد")
            return (0 until n).map { i ->
                val back = n - 1 - i; val d = today.minusDays(back.toLong()); val k = key(d)
                val name = if (back == 0) "اليوم" else names[d.dayOfWeek.value - 1]
                Bar(if (p == Period.WEEK) name else if (back % 7 == 0) short(k) else "", "$name ${short(k)}", days[k] ?: 0.0, back == 0)
            }
        }
        val first = days.keys.minOrNull()?.let { LocalDate.parse(it) } ?: today
        if (p == Period.ALL && (today.year - first.year) * 12 + today.monthValue - first.monthValue + 1 > 12)
            return (first.year..today.year).map { y -> Bar("$y", "$y", sum("$y-"), y == today.year) }
        return (0 until 12).map { i ->
            val d = today.withDayOfMonth(1).minusMonths(11L - i)
            Bar("${d.monthValue}", "${d.monthValue}/${d.year}", sum("${d.year}-${two(d.monthValue)}-"), i == 11)
        }
    }
    private fun sum(prefix: String) = days.filter { it.key.startsWith(prefix) }.values.sum()
    fun last(h: Int) = log.filter { h in it.value }.keys.maxOrNull()
    /** Les hizbs les moins écoutés d'abord, puis les plus anciens. */
    fun weakest(scope: Set<Int>) = scope.sortedWith(compareBy({ counts[it] ?: 0 }, { last(it) ?: "" }, { it }))

    companion object {
        fun key(d: LocalDate = LocalDate.now()) = "${d.year}-${two(d.monthValue)}-${two(d.dayOfMonth)}"
        fun short(k: String) = LocalDate.parse(k).let { "${it.dayOfMonth}/${it.monthValue}" }
    }
}
