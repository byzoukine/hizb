package ch.byzoukine.hizb

import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight

/** Un jeu de couleurs complet, le même que sur l'iPhone. */
class Theme(val name: String, val light: Boolean, vararg v: Long) {
    private val c = v.map { Color(0xFF000000 or it) }
    val bg = c[0]; val hi = c[1]; val surf = c[2]; val on = c[3]; val line = c[4]; val ink = c[5]; val mut = c[6]
    val gold = c[7]; val b1 = c[8]; val b2 = c[9]; val onb = c[10]; val lamp = c[11]; val off = c[12]; val red = c[13]
    val button = Brush.verticalGradient(listOf(b1, b2))
    fun i(x: Color) = x.toArgb()
    companion object {
        val all = listOf(
            Theme("سيف وان", false, 0x0D2C24, 0x18503F, 0x123A2F, 0x215546, 0x2D4E43, 0xF4EDDC, 0xA3B8AD, 0xEBB246, 0xF4ECD9, 0xE8DFCA, 0x0D2C24, 0xEBB246, 0x3D6153, 0xEE7A5C),
            Theme("أسود وذهبي", false, 0x0B0B0C, 0x2A2620, 0x1F1D1A, 0x3A342A, 0x2E2B26, 0xF6EFE0, 0xAAA294, 0xE3C27A, 0xF7E3AD, 0xCFA752, 0x1B1609, 0xFFD98A, 0x4B463C, 0xD9774F),
            Theme("زمردي", false, 0x04231D, 0x0C5142, 0x0B3B30, 0x15614F, 0x14493C, 0xF3F4E4, 0x9DC2B4, 0xE6CB86, 0xF8E7B5, 0xD6B262, 0x06281F, 0xFFE3A0, 0x2F6A5A, 0xEE7A5C),
            Theme("ورق المصحف", true, 0xFBF4E2, 0xF0DFB8, 0xEFE2C4, 0xDCC79A, 0xE0D0A9, 0x2B2114, 0x76664A, 0x8C5F14, 0xA87828, 0x855A12, 0xFFF8E6, 0xF2C76A, 0xCDB98C, 0xB43C23),
            Theme("أبيض وفيروزي", true, 0xFFFFFF, 0xCFECEC, 0xE4F3F3, 0xBFE0E0, 0xD5E6E7, 0x0C2B30, 0x55727A, 0x0A7280, 0x16909F, 0x086673, 0xFFFFFF, 0x7FD6D6, 0xA9CDD0, 0xE0643C),
            Theme("عنابي", false, 0x260812, 0x6B1A33, 0x48101F, 0x7C2540, 0x54202F, 0xFBEEE6, 0xD0A3A8, 0xF0C39A, 0xFBDCBD, 0xD99C6C, 0x330A17, 0xFFC79A, 0x7C4350, 0xF29B78),
            Theme("الفجر", true, 0xFDF3F0, 0xF6CFD0, 0xF8E0DE, 0xECBFC4, 0xEED3D1, 0x3A1C3A, 0x82627D, 0x8F3D6B, 0xB65A86, 0x8B3866, 0xFFF5F2, 0xFFB98F, 0xD5B3BF, 0xE0704F))
        fun at(i: Int) = all.getOrElse(i) { all[0] }
    }
}
val LocalTheme = staticCompositionLocalOf { Theme.all[0] }
val Ui = FontFamily(Font(R.font.alexandria, FontWeight.Normal), Font(R.font.alexandria_semibold, FontWeight.Bold))
val Ruqaa = FontFamily(Font(R.font.ruqaa))
val Hafs = FontFamily(Font(R.font.hafs))
val SurahNames = FontFamily(Font(R.font.surah))
