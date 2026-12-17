package es.podcarp.app

import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.widget.Toast
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

/**
 * Actividad principal. Hereda de AudioServiceActivity para que el audio siga en segundo plano,
 * y añade el canal «installApk» que usa el sistema de actualizaciones (igual que CarpioTV).
 */
class MainActivity : AudioServiceActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "es.podcarp.app/update")
            .setMethodCallHandler { call, result ->
                if (call.method == "installApk") {
                    try {
                        installApk(this, File(call.argument<String>("path")!!))
                        result.success(null)
                    } catch (e: Exception) {
                        result.error("install", e.message, null)
                    }
                } else result.notImplemented()
            }
        // Ajustes de voz de Android, para descargar voces más naturales.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "es.podcarp.app/settings")
            .setMethodCallHandler { call, result ->
                if (call.method == "openTtsSettings") {
                    try {
                        startActivity(Intent("com.android.settings.TTS_SETTINGS").addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    } catch (e: Exception) {
                        startActivity(Intent(android.provider.Settings.ACTION_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                    }
                    result.success(null)
                } else result.notImplemented()
            }
        // Widget: la app envía lo que suena; y al abrir desde el widget se pregunta si hay que continuar.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "es.podcarp.app/widget")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "update" -> {
                        @Suppress("UNCHECKED_CAST")
                        PodcarpWidget.save(this, call.arguments as Map<String, Any?>)
                        result.success(null)
                    }
                    "takeLaunchAction" -> {
                        val a = intent?.getStringExtra(PodcarpWidget.EXTRA_LAUNCH)
                        intent?.removeExtra(PodcarpWidget.EXTRA_LAUNCH)
                        result.success(a)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    // Si la app ya estaba abierta y se pulsa play en el widget (con la app cerrada en segundo plano).
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getStringExtra(PodcarpWidget.EXTRA_LAUNCH) == "resume") {
            flutterEngine?.dartExecutor?.binaryMessenger?.let {
                MethodChannel(it, "es.podcarp.app/widget").invokeMethod("resume", null)
            }
            intent.removeExtra(PodcarpWidget.EXTRA_LAUNCH)
        }
    }
}

/** Instala el APK con PackageInstaller (más fiable que abrir el archivo). */
fun installApk(ctx: Context, file: File) {
    val pi = ctx.packageManager.packageInstaller
    val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL)
    val id = pi.createSession(params)
    pi.openSession(id).use { session ->
        session.openWrite("PodCarp.apk", 0, file.length()).use { out ->
            file.inputStream().use { it.copyTo(out) }
            session.fsync(out)
        }
        val intent = Intent(ctx, InstallReceiver::class.java)
        val pending = PendingIntent.getBroadcast(
            ctx, id, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
        )
        session.commit(pending.intentSender)
    }
}

/** Recibe el estado de la instalación: si Android pide confirmación, abre su ventana. */
class InstallReceiver : BroadcastReceiver() {
    override fun onReceive(ctx: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, -999)
        if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
            @Suppress("DEPRECATION")
            val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
            ctx.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else if (status != PackageInstaller.STATUS_SUCCESS) {
            val msg = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: "error $status"
            Toast.makeText(ctx, "No se pudo instalar: $msg", Toast.LENGTH_LONG).show()
        }
    }
}
