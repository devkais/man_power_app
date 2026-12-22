package com.kais.man_power_app

import android.content.Context
import android.content.pm.PackageManager
import com.google.android.play.core.integrity.IntegrityManagerFactory
import com.google.android.play.core.integrity.StandardIntegrityException
import com.google.android.play.core.integrity.StandardIntegrityManager
import com.google.android.play.core.integrity.StandardIntegrityManager.PrepareIntegrityTokenRequest
import com.google.android.play.core.integrity.StandardIntegrityManager.StandardIntegrityTokenProvider
import com.google.android.play.core.integrity.StandardIntegrityManager.StandardIntegrityTokenRequest
import com.google.android.play.core.integrity.model.StandardIntegrityErrorCode

/**
 * Play Integrity, petición estándar: se prepara el proveedor al abrir
 * Marcación y se pide un token por intento, ligado con `requestHash` (SHA-256
 * hexadecimal de la cadena firmada).
 *
 * El número de proyecto de Google Cloud no está en el código: llega por
 * `--dart-define=GOOGLE_CLOUD_PROJECT_NUMBER=…` → meta-data del manifiesto.
 * Si falta o no es válido, todo devuelve `integrityUnavailable` (la marca
 * queda PENDIENTE en el servidor; no se rompe nada).
 */
class DeviceIntegrityService(private val context: Context) {
    private var tokenProvider: StandardIntegrityTokenProvider? = null

    private fun projectNumber(): Long? {
        val info = context.packageManager.getApplicationInfo(
            context.packageName, PackageManager.GET_META_DATA
        )
        // `getString` daría null si el empaquetador guardó el número como
        // entero (lo hace cuando cabe en 32 bits): se acepta cualquier tipo.
        @Suppress("DEPRECATION")
        val raw = info.metaData?.get(META_PROJECT_NUMBER)?.toString()?.trim()
        return raw?.toLongOrNull()?.takeIf { it > 0 }
    }

    private fun manager(): StandardIntegrityManager =
        IntegrityManagerFactory.createStandard(context)

    /** Prepara (o reutiliza) el proveedor de tokens. */
    fun prepare(onSuccess: () -> Unit, onError: (DeviceError) -> Unit) {
        if (tokenProvider != null) return onSuccess()
        val project = try {
            projectNumber()
        } catch (e: Exception) {
            null
        }
        if (project == null) {
            return onError(
                DeviceError("integrityUnavailable", "Falta el número de proyecto de Google Cloud")
            )
        }
        try {
            manager()
                .prepareIntegrityToken(
                    PrepareIntegrityTokenRequest.builder().setCloudProjectNumber(project).build()
                )
                .addOnSuccessListener {
                    tokenProvider = it
                    onSuccess()
                }
                .addOnFailureListener {
                    onError(DeviceError("integrityUnavailable", it.message))
                }
        } catch (e: Exception) {
            onError(DeviceError("integrityUnavailable", e.message))
        }
    }

    fun requestToken(
        requestHash: String,
        onSuccess: (String) -> Unit,
        onError: (DeviceError) -> Unit,
    ) = requestToken(requestHash, canRetry = true, onSuccess, onError)

    private fun requestToken(
        requestHash: String,
        canRetry: Boolean,
        onSuccess: (String) -> Unit,
        onError: (DeviceError) -> Unit,
    ) {
        prepare(
            onSuccess = {
                val provider = tokenProvider
                    ?: return@prepare onError(DeviceError("integrityUnavailable", "Sin proveedor"))
                try {
                    provider
                        .request(
                            StandardIntegrityTokenRequest.builder()
                                .setRequestHash(requestHash)
                                .build()
                        )
                        .addOnSuccessListener { onSuccess(it.token()) }
                        .addOnFailureListener {
                            val expired = (it as? StandardIntegrityException)?.errorCode ==
                                StandardIntegrityErrorCode.INTEGRITY_TOKEN_PROVIDER_INVALID
                            if (expired) tokenProvider = null
                            if (expired && canRetry) {
                                // Proveedor caducado: se prepara otro y se
                                // repite una sola vez.
                                requestToken(requestHash, canRetry = false, onSuccess, onError)
                            } else {
                                onError(DeviceError("integrityUnavailable", it.message))
                            }
                        }
                } catch (e: Exception) {
                    onError(DeviceError("integrityUnavailable", e.message))
                }
            },
            onError = onError,
        )
    }

    companion object {
        const val META_PROJECT_NUMBER = "com.kais.man_power_app.GOOGLE_CLOUD_PROJECT_NUMBER"
    }
}
