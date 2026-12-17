package es.podcarp.app

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.support.v4.media.session.MediaControllerCompat
import android.support.v4.media.session.PlaybackStateCompat
import android.view.View
import android.widget.RemoteViews
import com.ryanheise.audioservice.PodcarpBridge
import java.io.File

/**
 * Widget de la pantalla de inicio: portada, título, capítulo y botones ⟲15 · play/pausa · ⟳30.
 * La app le pasa los datos con [save] (desde Flutter) y aquí se dibuja.
 */
class PodcarpWidget : AppWidgetProvider() {
    override fun onUpdate(ctx: Context, mgr: AppWidgetManager, ids: IntArray) = refresh(ctx)

    companion object {
        private const val PREFS = "podcarp_widget"
        const val ACTION_REWIND = "es.podcarp.app.widget.REWIND"
        const val ACTION_TOGGLE = "es.podcarp.app.widget.TOGGLE"
        const val ACTION_FORWARD = "es.podcarp.app.widget.FORWARD"
        const val EXTRA_LAUNCH = "podcarp_launch_action"

        /** Guarda el estado que envía la app y redibuja el widget. */
        fun save(ctx: Context, data: Map<String, Any?>) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().apply {
                putBoolean("hasBook", data["hasBook"] as? Boolean ?: false)
                putString("title", data["title"] as? String)
                putString("subtitle", data["subtitle"] as? String)
                putString("author", data["author"] as? String)
                putBoolean("playing", data["playing"] as? Boolean ?: false)
                putString("cover", data["cover"] as? String)
                apply()
            }
            refresh(ctx)
        }

        fun setPlaying(ctx: Context, playing: Boolean) {
            ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean("playing", playing).apply()
        }

        fun refresh(ctx: Context) {
            val mgr = AppWidgetManager.getInstance(ctx)
            val ids = mgr.getAppWidgetIds(ComponentName(ctx, PodcarpWidget::class.java))
            if (ids.isEmpty()) return
            val p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val running = PodcarpBridge.isRunning()
            val hasBook = p.getBoolean("hasBook", false)
            val playing = running && p.getBoolean("playing", false)

            val v = RemoteViews(ctx.packageName, R.layout.podcarp_widget)
            v.setTextViewText(R.id.w_title, p.getString("title", null) ?: "PodCarp")
            v.setTextViewText(R.id.w_subtitle, p.getString("subtitle", null) ?: "Toca para elegir un audiolibro")
            val author = p.getString("author", null) ?: ""
            v.setTextViewText(R.id.w_author, author)
            v.setViewVisibility(R.id.w_author, if (author.isEmpty()) View.GONE else View.VISIBLE)
            v.setImageViewResource(R.id.w_play, if (playing) R.drawable.ic_w_pause else R.drawable.ic_w_play)

            val cover = p.getString("cover", null)?.let { loadCover(it) }
            if (cover != null) v.setImageViewBitmap(R.id.w_cover, cover) else v.setImageViewResource(R.id.w_cover, R.mipmap.ic_launcher)

            // Tocar el widget abre la app.
            v.setOnClickPendingIntent(R.id.w_root, openApp(ctx, null, 0))
            v.setViewVisibility(R.id.w_buttons, if (hasBook) View.VISIBLE else View.GONE)
            if (running) {
                v.setOnClickPendingIntent(R.id.w_rewind, action(ctx, ACTION_REWIND, 1))
                v.setOnClickPendingIntent(R.id.w_play, action(ctx, ACTION_TOGGLE, 2))
                v.setOnClickPendingIntent(R.id.w_forward, action(ctx, ACTION_FORWARD, 3))
            } else {
                // Sin la app en marcha: play abre PodCarp y continúa el último libro.
                val resume = openApp(ctx, "resume", 4)
                v.setOnClickPendingIntent(R.id.w_rewind, resume)
                v.setOnClickPendingIntent(R.id.w_play, resume)
                v.setOnClickPendingIntent(R.id.w_forward, resume)
            }
            mgr.updateAppWidget(ids, v)
        }

        private fun action(ctx: Context, action: String, code: Int): PendingIntent =
            PendingIntent.getBroadcast(
                ctx, code, Intent(ctx, WidgetActionReceiver::class.java).setAction(action),
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )

        fun openApp(ctx: Context, launch: String?, code: Int): PendingIntent {
            val i = Intent(ctx, MainActivity::class.java)
                .setAction(Intent.ACTION_MAIN)
                .addCategory(Intent.CATEGORY_LAUNCHER)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (launch != null) i.putExtra(EXTRA_LAUNCH, launch)
            return PendingIntent.getActivity(ctx, code, i, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }

        /** Lee la portada reducida (los widgets no admiten imágenes grandes). */
        private fun loadCover(path: String): Bitmap? = try {
            val f = File(path)
            if (!f.exists()) null else {
                val o = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(path, o)
                var sample = 1
                while (o.outWidth / sample > 400 || o.outHeight / sample > 400) sample *= 2
                BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = sample })
            }
        } catch (e: Exception) {
            null
        }
    }
}

/** Botones del widget: manda la orden al reproductor (como los botones de unos auriculares). */
class WidgetActionReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val token = PodcarpBridge.token()
        if (token == null) {
            // La app se cerró: se abre y continúa el último libro.
            PodcarpWidget.refresh(ctx)
            try {
                ctx.startActivity(
                    Intent(ctx, MainActivity::class.java)
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        .putExtra(PodcarpWidget.EXTRA_LAUNCH, "resume")
                )
            } catch (_: Exception) {
                // Android puede bloquearlo; el widget ya quedó listo para abrir la app al siguiente toque.
            }
            return
        }
        val c = MediaControllerCompat(ctx, token).transportControls
        val controller = MediaControllerCompat(ctx, token)
        when (intent.action) {
            PodcarpWidget.ACTION_REWIND -> c.rewind()
            PodcarpWidget.ACTION_FORWARD -> c.fastForward()
            PodcarpWidget.ACTION_TOGGLE -> {
                val playing = controller.playbackState?.state == PlaybackStateCompat.STATE_PLAYING
                if (playing) c.pause() else c.play()
            }
        }
    }
}
