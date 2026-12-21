package ch.byzoukine.hizb

import android.app.Notification
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import androidx.compose.runtime.snapshotFlow
import androidx.core.app.NotificationCompat
import androidx.core.app.ServiceCompat
import androidx.core.content.ContextCompat
import androidx.media3.common.ForwardingSimpleBasePlayer
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.Player
import androidx.media3.session.CommandButton
import androidx.media3.session.DefaultMediaNotificationProvider
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import androidx.media3.session.SessionCommand
import androidx.media3.session.SessionResult
import com.google.common.collect.ImmutableList
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import kotlinx.coroutines.*
import kotlinx.coroutines.flow.collectLatest

fun openApp(c: Context): PendingIntent = PendingIntent.getActivity(c, 0, Intent(c, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)

/** Montre un hizb entier comme une seule piste à l'écran verrouillé, même s'il est fait de plusieurs morceaux. */
class HizbPlayer : ForwardingSimpleBasePlayer(Engine.exo) {
    fun refresh() = invalidateState()
    override fun getState(): State {
        val s = super.getState()
        val commands = s.availableCommands.buildUpon().removeAll(Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_PREVIOUS,
            Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM, Player.COMMAND_SEEK_TO_MEDIA_ITEM,
            Player.COMMAND_SET_MEDIA_ITEM, Player.COMMAND_CHANGE_MEDIA_ITEMS, Player.COMMAND_SET_REPEAT_MODE, Player.COMMAND_SET_SHUFFLE_MODE, Player.COMMAND_SET_SPEED_AND_PITCH)
            .addAll(Player.COMMAND_PLAY_PAUSE, Player.COMMAND_SEEK_IN_CURRENT_MEDIA_ITEM, Player.COMMAND_SEEK_BACK, Player.COMMAND_SEEK_FORWARD).build()
        val h = Engine.hizb
        if (h == null || s.playlist.isEmpty()) return s.buildUpon().setAvailableCommands(commands).build()
        val surah = Engine.surah
        val meta = MediaMetadata.Builder().setTitle("الحزب $h، ${surah.ar}").setArtist(Library.selected.name).setAlbumTitle("الحزب")
            .setArtworkData(Art.cover(h, surah), MediaMetadata.PICTURE_TYPE_FRONT_COVER).build()
        val item = MediaItemData.Builder("hizb").setMediaItem(MediaItem.Builder().setMediaId("hizb-$h").setMediaMetadata(meta).build())
            .setMediaMetadata(meta).setDurationUs((Engine.duration * 1e6).toLong()).setIsSeekable(true).build()
        return s.buildUpon().setAvailableCommands(commands).setPlaylist(ImmutableList.of(item)).setCurrentMediaItemIndex(0)
            .setContentPositionMs { Engine.livePosition() }.setContentBufferedPositionMs { Engine.livePosition() }.setTotalBufferedDurationMs { 0L }
            .clearPositionDiscontinuity().build()
    }
    override fun handleSetPlayWhenReady(play: Boolean): ListenableFuture<*> {
        if (!play) Engine.pause() else if (Engine.hizb != null) Engine.play() else Engine.resumeTour()
        return Futures.immediateVoidFuture<Void>()
    }
    override fun handleSeek(index: Int, positionMs: Long, command: Int): ListenableFuture<*> {
        when (command) {
            Player.COMMAND_SEEK_BACK -> Engine.skip(-15.0)
            Player.COMMAND_SEEK_FORWARD -> Engine.skip(15.0)
            else -> if (positionMs >= 0) Engine.seek(positionMs / 1000.0)
        }
        return Futures.immediateVoidFuture<Void>()
    }
}

class PlaybackService : MediaSessionService() {
    private var session: MediaSession? = null
    private lateinit var player: HizbPlayer
    private val back = SessionCommand("back15", Bundle.EMPTY); private val ahead = SessionCommand("fwd15", Bundle.EMPTY)

    override fun onCreate() {
        super.onCreate()
        player = HizbPlayer()
        val buttons = listOf(
            CommandButton.Builder(CommandButton.ICON_SKIP_BACK_15).setDisplayName("رجوع 15 ثانية").setSessionCommand(back).build(),
            CommandButton.Builder(CommandButton.ICON_SKIP_FORWARD_15).setDisplayName("تقديم 15 ثانية").setSessionCommand(ahead).build())
        setMediaNotificationProvider(DefaultMediaNotificationProvider.Builder(this).setNotificationId(ID).setChannelId(HizbApp.PLAY).build().apply { setSmallIcon(R.drawable.ic_star) })
        session = MediaSession.Builder(this, player).setSessionActivity(openApp(this)).setCustomLayout(buttons)
            .setCallback(object : MediaSession.Callback {
                override fun onConnect(s: MediaSession, c: MediaSession.ControllerInfo) = MediaSession.ConnectionResult.AcceptedResultBuilder(s)
                    .setAvailableSessionCommands(MediaSession.ConnectionResult.DEFAULT_SESSION_COMMANDS.buildUpon().add(back).add(ahead).build())
                    .setCustomLayout(buttons).build()
                override fun onCustomCommand(s: MediaSession, c: MediaSession.ControllerInfo, k: SessionCommand, args: Bundle): ListenableFuture<SessionResult> {
                    when (k.customAction) { "back15" -> Engine.skip(-15.0); "fwd15" -> Engine.skip(15.0) }
                    return Futures.immediateFuture(SessionResult(SessionResult.RESULT_SUCCESS))
                }
            }).build().also { addSession(it) }
        Engine.onChange = { player.refresh(); HizbWidget.refresh(this) }
    }
    override fun onGetSession(c: MediaSession.ControllerInfo) = session

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == RESUME) {
            val n = NotificationCompat.Builder(this, HizbApp.PLAY).setSmallIcon(R.drawable.ic_star).setContentTitle("الحزب ${Engine.tour.hizb}").setContentIntent(openApp(this)).build()
            ServiceCompat.startForeground(this, ID, n, if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK else 0)
            if (!Engine.resumeTour()) { ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE); stopSelf() }
            return START_NOT_STICKY
        }
        super.onStartCommand(intent, flags, startId)
        return START_NOT_STICKY
    }
    override fun onTaskRemoved(rootIntent: Intent?) { Engine.save(true); if (!Engine.playing) stopSelf() }
    override fun onDestroy() {
        Engine.onChange = null; Engine.save(true)
        session?.release(); session = null
        super.onDestroy()
    }
    companion object {
        const val RESUME = "ch.byzoukine.hizb.RESUME"; private const val ID = 1001
        fun resume(c: Context) = ContextCompat.startForegroundService(c, Intent(c, PlaybackService::class.java).setAction(RESUME))
    }
}

/** Bouton du widget : pause, ou reprise de la tournée sans ouvrir l'app. */
class ToggleReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, i: Intent) {
        if (!Store.onboarded) { runCatching { openApp(c).send() }; return }
        if (Engine.playing) Engine.pause() else runCatching { PlaybackService.resume(c) }
    }
}

/** Garde les téléchargements en vie quand l'app n'est plus à l'écran. */
class DownloadService : Service() {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Main)
    override fun onBind(i: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) Library.stopDownloads()
        runCatching { ServiceCompat.startForeground(this, ID, note(Library.progress), if (Build.VERSION.SDK_INT >= 29) ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC else 0) }
        if (!Library.downloading) { ServiceCompat.stopForeground(this, ServiceCompat.STOP_FOREGROUND_REMOVE); stopSelf(); return START_NOT_STICKY }
        scope.coroutineContext.cancelChildren()
        scope.launch {
            var seen = false
            snapshotFlow { Library.progress }.collectLatest { p ->
                if (p != null) { seen = true; getSystemService(android.app.NotificationManager::class.java).notify(ID, note(p)); delay(600) }
                else if (seen && !Library.downloading) { ServiceCompat.stopForeground(this@DownloadService, ServiceCompat.STOP_FOREGROUND_REMOVE); stopSelf() }
            }
        }
        return START_NOT_STICKY
    }
    private fun note(p: Progress?): Notification = NotificationCompat.Builder(this, HizbApp.DOWNLOAD).setSmallIcon(android.R.drawable.stat_sys_download)
        .setContentTitle(p?.title ?: "تنزيل").setContentText(p?.let { if (it.waiting) "بانتظار الاتصال" else "${it.done + 1} من ${it.total}" })
        .setProgress(1000, ((p?.all ?: 0f) * 1000).toInt(), p == null).setOngoing(true).setOnlyAlertOnce(true).setContentIntent(openApp(this))
        .addAction(0, "إيقاف", PendingIntent.getService(this, 1, Intent(this, DownloadService::class.java).setAction(STOP), PendingIntent.FLAG_IMMUTABLE)).build()
    override fun onTimeout(startId: Int, fgsType: Int) { Library.stopDownloads(); stopSelf() }
    override fun onDestroy() { scope.cancel(); super.onDestroy() }
    companion object {
        private const val ID = 1002; private const val STOP = "stop"
        fun start(c: Context) { ContextCompat.startForegroundService(c, Intent(c, DownloadService::class.java)) }
    }
}
