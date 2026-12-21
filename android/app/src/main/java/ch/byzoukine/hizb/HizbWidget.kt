package ch.byzoukine.hizb

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.widget.RemoteViews

class HizbWidget : AppWidgetProvider() {
    data class State(val hizb: Int, val surah: String, val done: Int, val total: Int, val playing: Boolean, val theme: Int)

    override fun onUpdate(c: Context, m: AppWidgetManager, ids: IntArray) = ids.forEach { draw(c, m, it) }
    override fun onAppWidgetOptionsChanged(c: Context, m: AppWidgetManager, id: Int, o: Bundle) = draw(c, m, id)

    companion object {
        private var shown: State? = null
        private fun state(): State {
            val live = Engine.hizb?.takeIf { Engine.inTour }
            return State(live ?: Engine.tour.hizb, (if (live != null) Engine.surah else Engine.tourSurah).ar, Engine.tour.doneCount, Engine.tour.scope.size, Engine.playing, Store.theme)
        }
        fun refresh(c: Context) {
            val s = state(); if (s == shown) return
            val m = AppWidgetManager.getInstance(c) ?: return
            shown = s
            runCatching { m.getAppWidgetIds(ComponentName(c, HizbWidget::class.java)).forEach { draw(c, m, it) } }
        }
        private fun draw(c: Context, m: AppWidgetManager, id: Int) {
            val o = m.getAppWidgetOptions(id); val d = c.resources.displayMetrics.density
            val w = (o.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0).takeIf { it > 40 } ?: 155).coerceAtMost(420)
            val h = (o.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, 0).takeIf { it > 40 } ?: 155).coerceAtMost(420)
            val scale = d.coerceAtMost(2.5f); val s = state()
            val v = RemoteViews(c.packageName, R.layout.widget)
            v.setImageViewBitmap(R.id.image, Art.widget((w * scale).toInt(), (h * scale).toInt(), scale, s))
            v.setContentDescription(R.id.image, "الحزب ${s.hizb}، ${s.surah}"); v.setContentDescription(R.id.play, if (s.playing) "إيقاف مؤقت" else "تشغيل")
            v.setOnClickPendingIntent(R.id.image, openApp(c))
            v.setOnClickPendingIntent(R.id.play, PendingIntent.getBroadcast(c, 0, Intent(c, ToggleReceiver::class.java), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT))
            m.updateAppWidget(id, v)
        }
    }
}
