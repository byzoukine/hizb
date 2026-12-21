package ch.byzoukine.hizb

import android.content.Context
import android.content.SharedPreferences
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue

/** Réglages gardés sur le téléphone. */
object Store {
    lateinit var p: SharedPreferences private set
    var theme by mutableIntStateOf(0); private set
    var onboarded by mutableStateOf(false); private set
    var dakheelDraw by mutableStateOf(true); private set
    var haramDraw by mutableStateOf(true); private set
    var mineDraw by mutableStateOf(true); private set

    fun load(c: Context) {
        p = c.getSharedPreferences("hizb", Context.MODE_PRIVATE)
        theme = p.getInt("theme", 0); onboarded = p.getBoolean("onboarded", false)
        dakheelDraw = p.getBoolean("dakheelDraw", true); haramDraw = p.getBoolean("haramDraw", true); mineDraw = p.getBoolean("mineDraw", true)
    }
    fun chooseTheme(i: Int) { theme = i; p.edit().putInt("theme", i).apply() }
    fun finishOnboarding() { onboarded = true; p.edit().putBoolean("onboarded", true).commit() }
    fun draw(key: String, on: Boolean) {
        when (key) { "dakheelDraw" -> dakheelDraw = on; "haramDraw" -> haramDraw = on; "mineDraw" -> mineDraw = on }
        p.edit().putBoolean(key, on).apply()
    }
    inline fun <reified T> read(key: String): T? = p.getString(key, null)?.let { runCatching { json.decodeFromString<T>(it) }.getOrNull() }
    inline fun <reified T> write(key: String, v: T) { p.edit().putString(key, json.encodeToString(kotlinx.serialization.serializer<T>(), v)).apply() }
}
