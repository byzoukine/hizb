package ch.byzoukine.hizb

import android.content.ComponentName
import android.graphics.Color as AColor
import android.os.Bundle
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.runtime.*
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.media3.session.MediaController
import androidx.media3.session.SessionToken
import com.google.common.util.concurrent.ListenableFuture

class MainActivity : ComponentActivity() {
    private var controller: ListenableFuture<MediaController>? = null
    override fun onCreate(b: Bundle?) {
        super.onCreate(b)
        setContent {
            val theme = Theme.at(Store.theme)
            LaunchedEffect(theme) {
                val s = if (theme.light) SystemBarStyle.light(AColor.TRANSPARENT, AColor.TRANSPARENT) else SystemBarStyle.dark(AColor.TRANSPARENT)
                enableEdgeToEdge(s, s)
                HizbWidget.refresh(this@MainActivity)
            }
            val d = LocalDensity.current
            CompositionLocalProvider(LocalTheme provides theme, LocalLayoutDirection provides LayoutDirection.Rtl,
                LocalDensity provides Density(d.density, d.fontScale.coerceIn(0.85f, 1.15f))) { Root() }
        }
    }
    // Relie l'app au service de lecture : la notification et l'écran verrouillé suivent.
    override fun onStart() { super.onStart(); controller = MediaController.Builder(this, SessionToken(this, ComponentName(this, PlaybackService::class.java))).buildAsync() }
    override fun onStop() { Engine.save(true); controller?.let { MediaController.releaseFuture(it) }; controller = null; super.onStop() }
}
