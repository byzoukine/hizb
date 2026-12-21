package ch.byzoukine.hizb

import androidx.compose.animation.*
import androidx.compose.animation.core.*
import androidx.compose.foundation.*
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.rounded.*
import androidx.compose.material3.Icon
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.*
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.*
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.*
import androidx.compose.ui.window.Dialog

@Composable fun T(text: String, size: Float = 15f, bold: Boolean = false, color: Color = LocalTheme.current.ink, modifier: Modifier = Modifier,
                  font: FontFamily = Ui, align: TextAlign = TextAlign.Start, lines: Int = Int.MAX_VALUE, height: Float = 1.45f) =
    Text(text, modifier, color, size.sp, fontWeight = if (bold && font == Ui) FontWeight.Bold else FontWeight.Normal, fontFamily = font, textAlign = align,
        maxLines = lines, overflow = TextOverflow.Ellipsis, lineHeight = (size * height).sp)

/** Une ligne qui rétrécit jusqu'à tenir dans la largeur. */
@Composable fun Fit(text: String, size: Float, color: Color, font: FontFamily, modifier: Modifier = Modifier, bold: Boolean = false, lines: Int = 1, height: Float = 1.5f) {
    var s by remember(text, size) { mutableFloatStateOf(size) }; var ok by remember(text, size) { mutableStateOf(false) }
    Text(text, modifier.drawWithContent { if (ok) drawContent() }, color, s.sp, fontFamily = font, textAlign = TextAlign.Center, maxLines = lines, lineHeight = (s * height).sp,
        fontWeight = if (bold) FontWeight.Bold else FontWeight.Normal, softWrap = lines > 1,
        onTextLayout = { if ((it.hasVisualOverflow || it.didOverflowWidth) && s > size * 0.4f) s *= 0.94f else ok = true })
}

/** S'enfonce légèrement sous le doigt, avec une petite vibration. */
fun Modifier.press(scale: Float = 0.96f, enabled: Boolean = true, label: String? = null, onClick: () -> Unit): Modifier = composed {
    val src = remember { MutableInteractionSource() }; val down by src.collectIsPressedAsState(); val haptic = LocalHapticFeedback.current
    val s by animateFloatAsState(if (down) scale else 1f, if (down) tween(90) else spring(0.55f, 500f), label = "appui")
    graphicsLayer { scaleX = s; scaleY = s; alpha = if (down) 0.85f else 1f }
        .then(if (label != null) Modifier.semantics { contentDescription = label } else Modifier)
        .clickable(src, null, enabled, role = Role.Button) { haptic.performHapticFeedback(HapticFeedbackType.TextHandleMove); onClick() }
}

@Composable fun Ic(v: ImageVector, size: Dp = 24.dp, color: Color = LocalTheme.current.ink, modifier: Modifier = Modifier) = Icon(v, null, modifier.size(size), color)
@Composable fun IconBtn(v: ImageVector, label: String, size: Dp = 24.dp, box: Dp = 48.dp, color: Color = LocalTheme.current.ink, onClick: () -> Unit) =
    Box(Modifier.size(box).press(0.88f, label = label, onClick = onClick), Alignment.Center) { Ic(v, size, color) }

@Composable fun Modifier.card(): Modifier { val t = LocalTheme.current; val s = RoundedCornerShape(18.dp); return clip(s).background(t.surf).border(1.dp, t.line, s) }
@Composable fun Line(start: Dp = 0.dp) = Box(Modifier.fillMaxWidth().padding(start = start).height(1.dp).background(LocalTheme.current.line))

@Composable fun WideButton(title: String, modifier: Modifier = Modifier, enabled: Boolean = true, onClick: () -> Unit) {
    val t = LocalTheme.current
    Box(modifier.fillMaxWidth().alpha(if (enabled) 1f else 0.4f).press(0.97f, enabled, onClick = onClick).clip(CircleShape).background(t.button).heightIn(min = 54.dp).padding(horizontal = 16.dp, vertical = 8.dp), Alignment.Center) {
        T(title, 16.5f, true, t.onb, align = TextAlign.Center)
    }
}
@Composable fun Quiet(title: String, color: Color = LocalTheme.current.gold, modifier: Modifier = Modifier, onClick: () -> Unit) =
    Box(modifier.press(onClick = onClick).heightIn(min = 44.dp).padding(horizontal = 4.dp), Alignment.Center) { T(title, 15f, true, color, align = TextAlign.Center) }
@Composable fun Pill(title: String, onClick: () -> Unit) {
    val t = LocalTheme.current
    Box(Modifier.press(onClick = onClick).clip(CircleShape).border(1.dp, t.off, CircleShape).heightIn(min = 44.dp).padding(horizontal = 18.dp), Alignment.Center) { T(title) }
}

@Composable fun Segments(titles: List<String>, chosen: Int, modifier: Modifier = Modifier, pick: (Int) -> Unit) {
    val t = LocalTheme.current
    Row(modifier.fillMaxWidth().clip(CircleShape).background(t.surf).padding(4.dp), Arrangement.spacedBy(4.dp)) {
        titles.forEachIndexed { i, s ->
            val on = i == chosen; val c by animateColorAsState(if (on) t.on else Color.Transparent, label = "segment")
            Box(Modifier.weight(1f).press { pick(i) }.clip(CircleShape).background(c).heightIn(min = 44.dp).padding(horizontal = 2.dp), Alignment.Center) { T(s, 13.5f, on, if (on) t.ink else t.mut, align = TextAlign.Center, lines = 1) }
        }
    }
}

@Composable fun Switch(on: Boolean) {
    val t = LocalTheme.current; val p by animateFloatAsState(if (on) 1f else 0f, spring(0.7f, 600f), label = "interrupteur")
    Canvas(Modifier.size(52.dp, 31.dp)) {
        drawRoundRect(lerp(t.off, t.gold, p.coerceIn(0f, 1f)), cornerRadius = androidx.compose.ui.geometry.CornerRadius(size.height / 2))
        val r = size.height / 2 - 2.5.dp.toPx(); val x = size.width - size.height / 2 - p * (size.width - size.height)
        drawCircle(Color.White, r, Offset(x, size.height / 2))
    }
}
@Composable fun Bar(value: Float, modifier: Modifier = Modifier) {
    val t = LocalTheme.current; val v by animateFloatAsState(value.coerceIn(0f, 1f), label = "progression")
    Box(modifier.fillMaxWidth().height(5.dp).clip(CircleShape).background(t.line)) { Box(Modifier.fillMaxWidth(v).fillMaxHeight().clip(CircleShape).background(t.gold)) }
}
@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable fun Track(value: Double, max: Double, label: String, change: (Double) -> Unit, done: () -> Unit) {
    val t = LocalTheme.current
    CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Ltr) {
        Slider(value.toFloat().coerceIn(0f, max.toFloat().coerceAtLeast(1f)), { change(it.toDouble()) }, Modifier.fillMaxWidth().semantics { contentDescription = label }, onValueChangeFinished = done,
            valueRange = 0f..max.toFloat().coerceAtLeast(1f), colors = SliderDefaults.colors(thumbColor = t.b1, activeTrackColor = t.gold, inactiveTrackColor = t.line),
            thumb = { Box(Modifier.size(22.dp).shadow(3.dp, CircleShape).background(t.b1, CircleShape)) },
            track = { s -> val f = if (s.valueRange.endInclusive > 0) s.value / s.valueRange.endInclusive else 0f
                Box(Modifier.fillMaxWidth().height(5.dp).clip(CircleShape).background(t.line)) { Box(Modifier.fillMaxWidth(f.coerceIn(0f, 1f)).fillMaxHeight().background(t.gold)) } })
    }
}

class Ask(val title: String, val text: String, val yes: String = "حذف", val run: () -> Unit)
@Composable fun Alert(title: String, text: String, yes: String, danger: Boolean, close: () -> Unit, run: (() -> Unit)? = null) {
    val t = LocalTheme.current; val dir = LocalLayoutDirection.current
    Dialog(close) {
        CompositionLocalProvider(LocalLayoutDirection provides dir) {
            Column(Modifier.fillMaxWidth().card().padding(22.dp), Arrangement.spacedBy(12.dp)) {
                T(title, 19f, true); if (text.isNotEmpty()) T(text, 15f, color = t.mut)
                Row(Modifier.fillMaxWidth(), Arrangement.spacedBy(22.dp, Alignment.End)) {
                    if (run != null) Quiet("إلغاء", t.mut) { close() }
                    Quiet(yes, if (danger) t.red else t.gold) { close(); run?.invoke() }
                }
            }
        }
    }
}

// Ornements

fun arch(size: Size, inset: Float = 0f, closed: Boolean = true) = Art.arch(size.width, size.height, inset = inset, closed = closed).asComposePath()
fun star(size: Size, pad: Float = 0f) = Art.star(size.width / 2, size.height / 2, size.minDimension / 2 - pad).asComposePath()
object ArchShape : Shape { override fun createOutline(size: Size, layoutDirection: LayoutDirection, density: Density) = Outline.Generic(arch(size, 25f)) }

@Composable fun StarBadge(text: String, size: Dp, font: Float, fill: Color, stroke: Color, width: Float, color: Color) =
    Box(Modifier.size(size).drawBehind { val p = star(this.size, 1.5.dp.toPx()); drawPath(p, fill); drawPath(p, stroke, style = Stroke(width.dp.toPx(), join = StrokeJoin.Round)) }, Alignment.Center) { T(text, font, true, color, height = 1.1f) }

/** Fond commun : lumière douce en haut de l'écran. */
@Composable fun Backdrop() {
    val t = LocalTheme.current; val bg by animateColorAsState(t.bg, tween(400), label = "fond"); val hi by animateColorAsState(t.hi, tween(400), label = "lueur")
    Canvas(Modifier.fillMaxSize()) { drawRect(bg); drawRect(Brush.radialGradient(listOf(hi, hi.copy(alpha = 0f)), Offset(size.width / 2, 124.dp.toPx()), 460.dp.toPx())) }
}

/** L'arche éclairée, avec son contenu et, si `tour` est donné, les 60 hizbs en perles. */
@Composable fun ArchScene(modifier: Modifier, tour: Tour? = null, content: @Composable BoxScope.(Dp) -> Unit) {
    val t = LocalTheme.current
    val glow by rememberInfiniteTransition(label = "lampe").animateFloat(0.35f, 1f, infiniteRepeatable(tween(2500, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "lampe")
    var lit by remember { mutableStateOf(false) }; LaunchedEffect(Unit) { lit = true }
    val beads by animateFloatAsState(if (lit) 60f else 0f, tween(1100, easing = LinearOutSlowInEasing), label = "perles")
    BoxWithConstraints(modifier, Alignment.Center) {
        val w = minOf(maxWidth, maxHeight * 340 / 396)
        Box(Modifier.size(w, w * 396 / 340), Alignment.Center) {
            Canvas(Modifier.fillMaxSize().graphicsLayer(compositingStrategy = CompositingStrategy.Offscreen)) {
                val i25 = arch(size, 25f)
                drawPath(arch(size, 12f), t.surf); drawPath(i25, t.bg)
                drawPath(i25, Brush.radialGradient(0f to t.lamp.copy(alpha = 0.5f), 0.3f to t.lamp.copy(alpha = 0.18f), 0.65f to t.hi.copy(alpha = 0.35f), 1f to t.hi.copy(alpha = 0.5f), center = Offset(size.width / 2, size.height * 0.94f), radius = size.height * 0.83f))
                drawPath(arch(size, 12f, false), t.gold.copy(alpha = 0.38f), style = Stroke(1.dp.toPx())); drawPath(arch(size, 25f, false), t.gold, style = Stroke(1.6.dp.toPx()))
                drawRect(Brush.verticalGradient(0.78f to Color.Black, 1f to Color.Transparent), blendMode = BlendMode.DstIn)
            }
            Canvas(Modifier.fillMaxSize()) {
                val c = Offset(size.width / 2, size.height * 0.72f); val r = size.width * 0.4f
                drawCircle(Brush.radialGradient(listOf(t.lamp.copy(alpha = 0.3f * glow), Color.Transparent), c, r), r, c)
            }
            if (tour != null) Canvas(Modifier.fillMaxSize()) { beads(t, tour, beads) }
            content(w)
        }
    }
}
private fun DrawScope.beads(t: Theme, tour: Tour, lit: Float) {
    val m = PathMeasure().apply { setPath(arch(size, 0f, false), false) }; val u = size.width / 340
    for (h in 1..60) {
        val a = (lit - h + 1).coerceIn(0f, 1f); if (a == 0f) continue
        val p = m.getPosition(m.length * (h - 0.5f) / 60)
        fun dot(r: Float, c: Color) = drawCircle(c.copy(alpha = c.alpha * a), r * u, p)
        when { h == tour.hizb -> { dot(11f, t.gold.copy(alpha = 0.25f)); dot(6f, t.ink) }; h !in tour.scope -> dot(1.2f, t.off); h in tour.done -> dot(4f, t.gold); else -> dot(3f, t.off) }
    }
}

/** Bouton rond dans une étoile. Pendant l'écoute, l'anneau s'éclaire et l'étoile respire doucement. */
@Composable fun Medal(size: Dp, icon: ImageVector, label: String, active: Boolean, loading: Boolean = false, onClick: () -> Unit) {
    val t = LocalTheme.current
    val breath = if (active) rememberInfiniteTransition(label = "souffle").animateFloat(0f, 1f, infiniteRepeatable(tween(2000, easing = FastOutSlowInEasing), RepeatMode.Reverse), label = "souffle") else remember { mutableFloatStateOf(0f) }
    val on by animateFloatAsState(if (active) 1f else 0f, tween(500), label = "actif")
    Box(Modifier.size(size), Alignment.Center) {
        Canvas(Modifier.fillMaxSize()) {
            val s = this.size.width; val b = breath.value
            drawCircle(t.gold.copy(alpha = 0.3f + 0.45f * on), s * 0.45f, style = Stroke((1 + 0.6f * on).dp.toPx()))
            if (on > 0) drawCircle(Brush.radialGradient(listOf(t.gold.copy(alpha = (0.28f + 0.18f * b) * on), Color.Transparent), center, s * 0.42f), s * 0.42f)
            val k = 1 + 0.022f * b; val p = Art.star(s / 2, s / 2, s * 0.385f * k).asComposePath()
            drawPath(p, t.bg.copy(alpha = 0.78f)); drawPath(p, lerp(t.red, t.gold, on), style = Stroke(1.8.dp.toPx(), join = StrokeJoin.Round))
            drawPath(Art.star(s / 2, s / 2, s * 0.335f * k).asComposePath(), t.gold.copy(alpha = 0.45f * on), style = Stroke(1.dp.toPx()))
        }
        Box(Modifier.size(size / 2).press(0.92f, label = label, onClick = onClick).shadow(5.dp, CircleShape).background(t.button, CircleShape), Alignment.Center) {
            if (loading) Spinner(size * 0.2f, t.onb) else Crossfade(icon, animationSpec = tween(180), label = "icone") { Ic(it, size * 0.27f, t.onb) }
        }
    }
}
@Composable fun Spinner(size: Dp, color: Color) {
    val a by rememberInfiniteTransition(label = "attente").animateFloat(0f, 360f, infiniteRepeatable(tween(900, easing = LinearEasing)), label = "attente")
    Canvas(Modifier.size(size)) { drawArc(color, a, 260f, false, style = Stroke(2.5.dp.toPx(), cap = StrokeCap.Round)) }
}
@Composable fun Head(title: String, close: () -> Unit) = Row(Modifier.fillMaxWidth().padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
    T(title, 30f, font = Ruqaa, modifier = Modifier.weight(1f), height = 1.5f, lines = 1); IconBtn(Icons.Rounded.Close, "إغلاق", onClick = close)
}

/** Remonte un élément sur le précédent, sans laisser de vide dessous. */
fun Modifier.up(d: Dp) = layout { m, c -> val p = m.measure(c); val k = d.roundToPx(); layout(p.width, p.height - k) { p.place(0, -k) } }
