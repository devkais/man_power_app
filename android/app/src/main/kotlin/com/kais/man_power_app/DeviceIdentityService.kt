package com.kais.man_power_app

import android.os.Build
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyInfo
import android.security.keystore.KeyPermanentlyInvalidatedException
import android.security.keystore.KeyProperties
import android.util.Base64
import java.io.IOException
import java.security.GeneralSecurityException
import java.security.KeyFactory
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.ProviderException
import java.security.Signature
import java.security.spec.ECGenParameterSpec

/**
 * Llave de firma del celular en Android Keystore (contrato: ECDSA P-256,
 * SHA-256, `PURPOSE_SIGN`; StrongBox si existe y, si no, TEE).
 *
 * Nunca destruye una llave por una duda: solo "no existe" y "invalidada para
 * siempre" se informan como pérdida; cualquier otro fallo del Keystore es
 * `keyUnavailableTemporarily`.
 */
class DeviceIdentityService {
    private val provider = "AndroidKeyStore"

    private fun keyStore(): KeyStore = KeyStore.getInstance(provider).apply { load(null) }

    /** Clave pública en SubjectPublicKeyInfo DER (91 bytes), base64 estándar. */
    fun getOrCreateSigningKey(alias: String): String {
        val current = status(alias)
        if (current == STATUS_AVAILABLE) return publicKeyOf(alias)
        if (current != STATUS_MISSING) {
            // Invalidada o inaccesible: no se sobrescribe sin que Dart decida.
            throw DeviceError(
                if (current == STATUS_INVALIDATED) "keyPermanentlyInvalidated"
                else "keyUnavailableTemporarily",
                "La llave no está operativa",
            )
        }
        if (Build.VERSION.SDK_INT >= 28) {
            try {
                return encode(generate(alias, strongBox = true))
            } catch (e: ProviderException) {
                // StrongBoxUnavailableException es una ProviderException, y
                // algunos equipos sin StrongBox lanzan la genérica: TEE.
                runCatching { keyStore().deleteEntry(alias) }
            }
        }
        return try {
            encode(generate(alias, strongBox = false))
        } catch (e: Exception) {
            throw mapFailure(e)
        }
    }

    private fun generate(alias: String, strongBox: Boolean): ByteArray {
        val builder = KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_SIGN)
            .setAlgorithmParameterSpec(ECGenParameterSpec("secp256r1"))
            .setDigests(KeyProperties.DIGEST_SHA256)
            .setUserAuthenticationRequired(false)
        if (strongBox && Build.VERSION.SDK_INT >= 28) builder.setIsStrongBoxBacked(true)
        val generator = KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, provider)
        generator.initialize(builder.build())
        return generator.generateKeyPair().public.encoded
    }

    private fun encode(bytes: ByteArray) = Base64.encodeToString(bytes, Base64.NO_WRAP)

    private fun publicKeyOf(alias: String): String {
        val certificate = try {
            keyStore().getCertificate(alias)
        } catch (e: Exception) {
            throw mapFailure(e)
        } ?: throw DeviceError("keyNotFound", "Sin certificado para la llave")
        return encode(certificate.publicKey.encoded)
    }

    /** ECDSA P-256 con SHA-256, firma DER. */
    fun sign(alias: String, data: ByteArray): ByteArray {
        try {
            val key = keyStore().getKey(alias, null) as? PrivateKey
                ?: throw DeviceError("keyNotFound", "La llave no existe")
            val signature = Signature.getInstance("SHA256withECDSA")
            signature.initSign(key)
            signature.update(data)
            return signature.sign()
        } catch (e: DeviceError) {
            throw e
        } catch (e: Exception) {
            throw mapFailure(e)
        }
    }

    fun deleteKey(alias: String) {
        try {
            val store = keyStore()
            if (store.containsAlias(alias)) store.deleteEntry(alias)
        } catch (e: Exception) {
            throw mapFailure(e)
        }
    }

    fun status(alias: String): String {
        return try {
            val store = keyStore()
            if (!store.containsAlias(alias)) return STATUS_MISSING
            val key = store.getKey(alias, null) as? PrivateKey ?: return STATUS_MISSING
            // Una inicialización de prueba detecta una llave invalidada.
            Signature.getInstance("SHA256withECDSA").initSign(key)
            STATUS_AVAILABLE
        } catch (e: Exception) {
            lossOf(e) ?: STATUS_TEMPORARY
        }
    }

    /**
     * Pérdida definitiva confirmada por el sistema, o `null` si es una duda.
     * `UnrecoverableKeyException` por sí sola NO es prueba: el Keystore también
     * la lanza cuando su servicio falla un momento ("Failed to obtain
     * information about key"), así que se mira la causa.
     */
    private fun lossOf(e: Throwable): String? {
        var cause: Throwable? = e
        repeat(8) {
            val current = cause ?: return null
            if (current is KeyPermanentlyInvalidatedException) return STATUS_INVALIDATED
            if (Build.VERSION.SDK_INT >= 33 && current is android.security.KeyStoreException) {
                when (current.numericErrorCode) {
                    android.security.KeyStoreException.ERROR_KEY_CORRUPTED -> return STATUS_INVALIDATED
                    android.security.KeyStoreException.ERROR_KEY_DOES_NOT_EXIST -> return STATUS_MISSING
                }
            }
            cause = current.cause
        }
        return null
    }

    /** `strongBox`, `trustedEnvironment` o `software` (comprobación de hardware). */
    fun securityLevel(alias: String): String {
        return try {
            val key = keyStore().getKey(alias, null) as? PrivateKey
                ?: throw DeviceError("keyNotFound", "La llave no existe")
            val info = KeyFactory.getInstance(key.algorithm, provider)
                .getKeySpec(key, KeyInfo::class.java)
            if (Build.VERSION.SDK_INT >= 31) {
                when (info.securityLevel) {
                    KeyProperties.SECURITY_LEVEL_STRONGBOX -> "strongBox"
                    KeyProperties.SECURITY_LEVEL_TRUSTED_ENVIRONMENT,
                    KeyProperties.SECURITY_LEVEL_UNKNOWN_SECURE -> "trustedEnvironment"
                    KeyProperties.SECURITY_LEVEL_SOFTWARE -> "software"
                    else -> "unknown"
                }
            } else {
                @Suppress("DEPRECATION")
                if (info.isInsideSecureHardware) "trustedEnvironment" else "software"
            }
        } catch (e: DeviceError) {
            throw e
        } catch (e: Exception) {
            throw mapFailure(e)
        }
    }

    private fun mapFailure(e: Exception): DeviceError = when (lossOf(e)) {
        STATUS_INVALIDATED -> DeviceError("keyPermanentlyInvalidated", e.message)
        STATUS_MISSING -> DeviceError("keyNotFound", e.message)
        else -> when (e) {
            is GeneralSecurityException, is ProviderException, is IOException ->
                DeviceError("keyUnavailableTemporarily", e.message)
            else -> DeviceError("internal", e.message)
        }
    }

    companion object {
        const val STATUS_AVAILABLE = "available"
        const val STATUS_MISSING = "missing"
        const val STATUS_TEMPORARY = "temporarilyUnavailable"
        const val STATUS_INVALIDATED = "permanentlyInvalidated"
    }
}
