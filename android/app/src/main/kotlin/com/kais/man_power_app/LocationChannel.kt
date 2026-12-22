package com.kais.man_power_app

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.location.LocationManagerCompat
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Canales `kais/ubicacion` (permiso y ajustes) y `kais/ubicacion/posiciones`
 * (lecturas) de la marcación. Usa `LocationManager` del sistema, sin Google
 * Play Services, y solo mientras Dart escucha. Nada en segundo plano.
 */
class LocationChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler, EventChannel.StreamHandler, LocationListener {
    private val methods = MethodChannel(messenger, "kais/ubicacion")
    private val events = EventChannel(messenger, "kais/ubicacion/posiciones")
    private val manager =
        activity.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private var sink: EventChannel.EventSink? = null

    /** Llamadas a `pedirPermiso` que esperan la respuesta del diálogo. */
    private val pending = mutableListOf<MethodChannel.Result>()

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    fun dispose() {
        stop()
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        answerPending("permisoDenegado")
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            // Nunca muestra un diálogo.
            "estadoPermiso" -> result.success(state(asked = false))
            "pedirPermiso" -> askPermission(result)
            "abrirAjustes" -> result.success(openSettings(call.argument<String>("destino")))
            else -> result.notImplemented()
        }
    }

    private fun askPermission(result: MethodChannel.Result) {
        if (granted(Manifest.permission.ACCESS_FINE_LOCATION)) {
            result.success(state(asked = false))
            return
        }
        pending.add(result)
        if (pending.size > 1) return
        // Android 12+ exige pedir los dos a la vez; el usuario puede conceder
        // solo la aproximada. Si ya hay otro diálogo de permisos abierto (el de
        // notificaciones), Android responde vacío enseguida.
        ActivityCompat.requestPermissions(
            activity,
            arrayOf(
                Manifest.permission.ACCESS_FINE_LOCATION,
                Manifest.permission.ACCESS_COARSE_LOCATION,
            ),
            REQUEST_CODE,
        )
    }

    /** `true` si la respuesta del diálogo era de este canal. */
    fun onRequestPermissionsResult(requestCode: Int, grantResults: IntArray): Boolean {
        if (requestCode != REQUEST_CODE) return false
        // Vacío: el diálogo se interrumpió, no hubo una negativa.
        answerPending(state(asked = grantResults.isNotEmpty()))
        return true
    }

    private fun answerPending(state: String) {
        val results = pending.toList()
        pending.clear()
        results.forEach { it.success(state) }
    }

    /** Nombres de `CausaUbicacion` de Dart, u `ok`. */
    private fun state(asked: Boolean): String = when {
        !granted(Manifest.permission.ACCESS_FINE_LOCATION) -> when {
            granted(Manifest.permission.ACCESS_COARSE_LOCATION) -> "soloAproximada"
            // Recién preguntado y sin derecho a explicar: el sistema ya no
            // volverá a mostrar el diálogo.
            asked && !ActivityCompat.shouldShowRequestPermissionRationale(
                activity,
                Manifest.permission.ACCESS_FINE_LOCATION,
            ) -> "permisoBloqueado"
            else -> "permisoDenegado"
        }
        !LocationManagerCompat.isLocationEnabled(manager) || providers().isEmpty() -> "gpsApagado"
        else -> "ok"
    }

    private fun granted(permission: String) =
        ContextCompat.checkSelfPermission(activity, permission) == PackageManager.PERMISSION_GRANTED

    /** El GPS y, para interiores, el proveedor combinado (Android 12+) o la red. */
    private fun providers(): List<String> {
        val wanted = mutableListOf(LocationManager.GPS_PROVIDER)
        wanted.add(
            if (Build.VERSION.SDK_INT >= 31 &&
                manager.allProviders.contains(LocationManager.FUSED_PROVIDER)
            ) {
                LocationManager.FUSED_PROVIDER
            } else {
                LocationManager.NETWORK_PROVIDER
            },
        )
        return wanted.filter {
            manager.allProviders.contains(it) && manager.isProviderEnabled(it)
        }
    }

    private fun openSettings(target: String?): Boolean {
        val intent = if (target == "ubicacion") {
            Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS)
        } else {
            Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.fromParts("package", activity.packageName, null),
            )
        }
        return try {
            activity.startActivity(intent)
            true
        } catch (e: ActivityNotFoundException) {
            false
        }
    }

    @SuppressLint("MissingPermission")
    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        stop()
        val state = state(asked = false)
        if (state != "ok") {
            events.error(state, null, null)
            return
        }
        sink = events
        try {
            providers().forEach {
                manager.requestLocationUpdates(it, INTERVAL_MS, 0f, this, Looper.getMainLooper())
            }
        } catch (e: SecurityException) {
            stop()
            events.error("permisoDenegado", null, null)
        }
    }

    /**
     * La app dejó de verse: se apaga el GPS aunque Dart siga escuchando (una
     * marca a medias), y quien esperaba recibe el error.
     */
    fun onActivityStopped() {
        val listening = sink ?: return
        stop()
        listening.error("sinPosicion", null, null)
    }

    override fun onCancel(arguments: Any?) = stop()

    private fun stop() {
        manager.removeUpdates(this)
        sink = null
    }

    override fun onLocationChanged(location: Location) {
        // Edad con un solo reloj (desde el arranque del teléfono): no depende
        // de la hora del GPS ni de la que tenga puesta el usuario.
        val ageNanos = SystemClock.elapsedRealtimeNanos() - location.elapsedRealtimeNanos
        @Suppress("DEPRECATION")
        val mock = if (Build.VERSION.SDK_INT >= 31) location.isMock else location.isFromMockProvider
        sink?.success(
            mapOf(
                "latitud" to location.latitude,
                "longitud" to location.longitude,
                // Sin dato, `accuracy` vale 0: no puede pasar por perfecta.
                "precisionMetros" to if (location.hasAccuracy()) location.accuracy.toDouble() else -1.0,
                "edadMs" to ageNanos / 1_000_000,
                "simulada" to mock,
            ),
        )
    }

    override fun onProviderDisabled(provider: String) {
        if (!LocationManagerCompat.isLocationEnabled(manager) || providers().isEmpty()) {
            sink?.error("gpsApagado", null, null)
        }
    }

    // Antes de Android 11 el sistema llama a estos dos sin implementación por
    // defecto: deben existir.
    override fun onProviderEnabled(provider: String) = Unit

    @Deprecated("Sin uso desde Android 10")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) = Unit

    private companion object {
        const val REQUEST_CODE = 7301
        const val INTERVAL_MS = 1000L
    }
}
