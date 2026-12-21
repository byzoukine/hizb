package ch.byzoukine.hizb

import android.content.Context
import android.graphics.*
import androidx.core.content.res.ResourcesCompat
import java.io.ByteArrayOutputStream
import kotlin.math.PI
import kotlin.math.cos
import kotlin.math.min
import kotlin.math.sin

/** Dessins hors de l'interface : image de l'écran verrouillé et widget. */
object Art {
    lateinit var app: Context
    private val ui by lazy { ResourcesCompat.getFont(app, R.font.alexandria)!! }
    private val bold by lazy { ResourcesCompat.getFont(app, R.font.alexandria_semibold)!! }
    private val ruqaa by lazy { ResourcesCompat.getFont(app, R.font.ruqaa)!! }
    private val surah by lazy { ResourcesCompat.getFont(app, R.font.surah)!! }

    /** Arche de mihrab, dessinée dans un cadre de 340 × 396. */
    fun arch(w: Float, h: Float, x: Float = 0f, y: Float = 0f, inset: Float = 0f, closed: Boolean = true): Path {
        val i = inset; val l = 14 + i; val r = 326 - i; val t = 10 + i * 1.45f; val s = 176 + i * 0.35f
        val p = Path()
        p.moveTo(r, 396f); p.lineTo(r, s)
        p.cubicTo(r, 104 + i * 0.6f, 246 - i * 0.3f, 78 + i, 170f, t)
        p.cubicTo(94 + i * 0.3f, 78 + i, l, 104 + i * 0.6f, l, s)
        p.lineTo(l, 396f); if (closed) p.close()
        p.transform(Matrix().apply { setScale(w / 340, h / 396); postTranslate(x, y) })
        return p
    }
    /** Étoile à huit branches. */
    fun star(cx: Float, cy: Float, r: Float): Path {
        val p = Path()
        for (i in 0 until 16) {
            val a = i * PI / 8; val q = if (i % 2 == 0) r else r * 0.83f
            val x = cx + (q * sin(a)).toFloat(); val y = cy - (q * cos(a)).toFloat()
            if (i == 0) p.moveTo(x, y) else p.lineTo(x, y)
        }
        p.close(); return p
    }
    private fun fill(c: Int) = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = c }
    private fun line(c: Int, w: Float) = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = c; style = Paint.Style.STROKE; strokeWidth = w; strokeJoin = Paint.Join.ROUND; strokeCap = Paint.Cap.ROUND }
    private fun alpha(c: Int, a: Float) = Color.argb((a * 255).toInt(), Color.red(c), Color.green(c), Color.blue(c))
    private fun Canvas.word(t: String, x: Float, y: Float, size: Float, f: Typeface, c: Int, align: Paint.Align = Paint.Align.CENTER, max: Float = 0f) {
        val p = fill(c); p.typeface = f; p.textSize = size; p.textAlign = align
        if (max > 0) while (p.measureText(t) > max && p.textSize > 6) p.textSize *= 0.94f
        drawText(t, x, y, p)
    }

    private var key = ""; private var bytes = ByteArray(0)
    fun cover(h: Int, s: Surah): ByteArray {
        val k = "$h-${s.id}-${Store.theme}"
        if (k != key) { bytes = ByteArrayOutputStream().also { coverBitmap(h, s).compress(Bitmap.CompressFormat.JPEG, 90, it) }.toByteArray(); key = k }
        return bytes
    }
    fun coverBitmap(h: Int, s: Surah): Bitmap {
        val t = Theme.at(Store.theme); val b = Bitmap.createBitmap(640, 640, Bitmap.Config.ARGB_8888); val c = Canvas(b); c.scale(1.6f, 1.6f)
        c.drawPaint(Paint().apply { shader = RadialGradient(200f, 168f, 330f, t.i(t.hi), t.i(t.bg), Shader.TileMode.CLAMP) })
        val gold = t.i(t.gold)
        c.drawPath(arch(300f, 349f, 50f, 59.5f), fill(alpha(t.i(t.bg), 0.55f)))
        c.drawPath(arch(300f, 349f, 50f, 59.5f, closed = false), line(alpha(gold, 0.9f), 3f))
        c.drawPath(arch(322f, 375f, 39f, 46.5f, closed = false), line(alpha(gold, 0.35f), 1.5f))
        c.drawPath(star(200f, 210f, 102f), fill(t.i(t.surf))); c.drawPath(star(200f, 210f, 102f), line(gold, 4f))
        c.drawPath(star(200f, 210f, 89f), line(alpha(gold, 0.4f), 1.5f))
        c.word("الحزب", 200f, 178f, 25f, ruqaa, gold)
        c.word("$h", 200f, 252f, if (h > 9) 72f else 82f, bold, t.i(t.ink), max = 132f)
        c.word(s.cal, 200f, 366f, 62f, surah, gold, max = 230f)
        return b
    }

    /** Widget, dessiné à la taille exacte de sa case. Le bouton est en bas à gauche. */
    fun widget(w: Int, h: Int, d: Float, s: HizbWidget.State): Bitmap {
        val t = Theme.at(s.theme); val b = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888); val c = Canvas(b)
        val round = 26 * d; val u = min(w, h) / 155f; val m = 15 * u
        c.clipPath(Path().apply { addRoundRect(0f, 0f, w.toFloat(), h.toFloat(), round, round, Path.Direction.CW) })
        c.drawPaint(Paint().apply { shader = RadialGradient(w * 0.2f, h * 0.15f, maxOf(w, h) * 1.15f, t.i(t.hi), t.i(t.bg), Shader.TileMode.CLAMP) })
        val gold = t.i(t.gold)
        c.drawPath(star(w * 0.78f, h * 0.24f, 75 * u), line(alpha(gold, 0.10f), u))
        val right = w - m
        c.word("الحزب", right, m + 15 * u, 18 * u, ruqaa, gold, Paint.Align.RIGHT)
        c.word("${s.hizb}", right, m + 54 * u, 40 * u, bold, t.i(t.ink), Paint.Align.RIGHT)
        val r = 31 * u; val cx = m + r; val cy = h - m - r
        c.drawCircle(cx, cy, r - 1.5f * u, line(alpha(gold, 0.25f), 3 * u))
        val o = RectF(cx - r + 1.5f * u, cy - r + 1.5f * u, cx + r - 1.5f * u, cy + r - 1.5f * u)
        if (s.done > 0) c.drawArc(o, -90f, 360f * s.done / maxOf(s.total, 1), false, line(gold, 3 * u))
        c.drawPath(star(cx, cy, r - 6 * u), fill(alpha(t.i(t.bg), 0.8f))); c.drawPath(star(cx, cy, r - 6 * u), line(t.i(if (s.playing) t.gold else t.red), 1.5f * u))
        c.drawCircle(cx, cy, 16 * u, Paint(Paint.ANTI_ALIAS_FLAG).apply { shader = LinearGradient(0f, cy - 16 * u, 0f, cy + 16 * u, t.i(t.b1), t.i(t.b2), Shader.TileMode.CLAMP) })
        val on = fill(t.i(t.onb))
        if (s.playing) { c.drawRoundRect(cx - 6 * u, cy - 6.5f * u, cx - 1.8f * u, cy + 6.5f * u, u, u, on); c.drawRoundRect(cx + 1.8f * u, cy - 6.5f * u, cx + 6 * u, cy + 6.5f * u, u, u, on) }
        else c.drawPath(Path().apply { moveTo(cx - 4.5f * u, cy - 7 * u); lineTo(cx + 7.5f * u, cy); lineTo(cx - 4.5f * u, cy + 7 * u); close() }, on)
        val room = right - (cx + r) - 6 * u
        c.word(s.surah, right, h - m - 17 * u, 13 * u, bold, alpha(t.i(t.ink), 0.88f), Paint.Align.RIGHT, room)
        c.word("${s.done} / ${s.total}", right, h - m - u, 11.5f * u, ui, t.i(t.mut), Paint.Align.RIGHT, room)
        return b
    }
}
