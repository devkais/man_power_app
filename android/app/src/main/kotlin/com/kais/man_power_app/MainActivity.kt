package com.kais.man_power_app

import android.content.ActivityNotFoundException
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

/**
 * Canal `kais/actualizacion`: lo que el actualizador necesita de Android.
 * - versionCode, abis, carpeta: datos para elegir y guardar el APK.
 * - sha256: verifica el archivo descargado.
 * - puedeInstalar / pedirPermiso: permiso "Instalar apps desconocidas".
 * - instalar: abre el instalador del sistema (el usuario confirma).
 * - abrirUrl: respaldo, abre la página de descargas en el navegador.
 */
class MainActivity : FlutterFragmentActivity() {
    // `FlutterFragmentActivity` y no `FlutterActivity`: lo exige
    // `BiometricPrompt` (`local_auth`).
    private var location: LocationChannel? = null

    /**
     * Una notificación pulsada se atiende una sola vez. Si Android destruyó la
     * pantalla (memoria, cambio de configuración) y la recrea, vuelve a
     * entregar el mismo intent: `flutter_local_notifications` lo informaría
     * como una pulsación nueva y Marcar se abriría sola.
     */
    override fun onCreate(savedInstanceState: Bundle?) {
        if (savedInstanceState != null && intent?.action == NOTIFICATION_ACTION) {
            intent = Intent(intent).setAction(Intent.ACTION_MAIN)
        }
        super.onCreate(savedInstanceState)
        // Sin vista previa en recientes. No afecta a las capturas de pantalla.
        // En versiones anteriores solo tapa la cubierta de Flutter.
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            setRecentsScreenshotEnabled(false)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<String>,
        grantResults: IntArray,
    ) {
        if (location?.onRequestPermissionsResult(requestCode, grantResults) == true) return
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    /** Nada de ubicación en segundo plano, tampoco con una marca a medias. */
    override fun onStop() {
        location?.onActivityStopped()
        super.onStop()
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        location?.dispose()
        location = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    /**
     * Al recuperar el foco (volver del bloqueo de pantalla, de otra app o de
     * un diálogo del sistema) se piden de nuevo los márgenes de las barras.
     * En Android 10 (EMUI) Flutter puede quedarse con los márgenes calculados
     * mientras la pantalla de bloqueo ocultaba la navegación: el margen
     * inferior queda en 0 y la barra de la app se dibuja debajo de los
     * botones atrás / inicio / recientes.
     */
    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) window.decorView.requestApplyInsets()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Identidad e integridad del celular (canal `kais/device`).
        DeviceChannel(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        // Posición para marcar (canales `kais/ubicacion`).
        location = LocationChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "kais/actualizacion")
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "versionCode" -> {
                            val info = packageManager.getPackageInfo(packageName, 0)
                            val code = if (Build.VERSION.SDK_INT >= 28) {
                                info.longVersionCode
                            } else {
                                @Suppress("DEPRECATION") info.versionCode.toLong()
                            }
                            result.success(code)
                        }
                        "abis" -> result.success(Build.SUPPORTED_ABIS.toList())
                        "carpeta" -> {
                            val dir = File(cacheDir, "actualizaciones")
                            dir.mkdirs()
                            result.success(dir.absolutePath)
                        }
                        "sha256" -> {
                            val path = call.argument<String>("path")!!
                            result.success(sha256(File(path)))
                        }
                        "puedeInstalar" -> result.success(
                            Build.VERSION.SDK_INT < 26 ||
                                packageManager.canRequestPackageInstalls()
                        )
                        "pedirPermiso" -> {
                            if (Build.VERSION.SDK_INT >= 26) {
                                startActivity(
                                    Intent(
                                        Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                        Uri.parse("package:$packageName")
                                    )
                                )
                            }
                            result.success(null)
                        }
                        "instalar" -> {
                            val file = File(call.argument<String>("path")!!)
                            val uri = FileProvider.getUriForFile(
                                this, "$packageName.actualizaciones", file
                            )
                            val intent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(uri, "application/vnd.android.package-archive")
                                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            }
                            startActivity(intent)
                            result.success(null)
                        }
                        "abrirUrl" -> {
                            val url = call.argument<String>("url")!!
                            startActivity(
                                Intent(Intent.ACTION_VIEW, Uri.parse(url))
                                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            )
                            result.success(null)
                        }
                        else -> result.notImplemented()
                    }
                } catch (e: ActivityNotFoundException) {
                    result.error("sin_app", e.message, null)
                } catch (e: Exception) {
                    result.error("error", e.message, null)
                }
            }
    }

    private fun sha256(file: File): String {
        val digest = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { input ->
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val n = input.read(buffer)
                if (n <= 0) break
                digest.update(buffer, 0, n)
            }
        }
        return digest.digest().joinToString("") { "%02x".format(it) }
    }

    private companion object {
        /** Acción que `flutter_local_notifications` pone al pulsar un aviso. */
        const val NOTIFICATION_ACTION = "SELECT_NOTIFICATION"
    }
}
