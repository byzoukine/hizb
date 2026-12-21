package ch.byzoukine.hizb

import android.app.Application
import android.app.NotificationChannel
import android.app.NotificationManager

class HizbApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Art.app = this; Store.load(this); Quran.load(this); Catalog.load(this); Engine.load(this); Library.load(this)
        getSystemService(NotificationManager::class.java).apply {
            createNotificationChannel(NotificationChannel(PLAY, "التلاوة", NotificationManager.IMPORTANCE_LOW))
            createNotificationChannel(NotificationChannel(DOWNLOAD, "التنزيل", NotificationManager.IMPORTANCE_LOW))
        }
    }
    companion object { const val PLAY = "lecture"; const val DOWNLOAD = "telechargement" }
}
