package com.kais.man_power_app

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.Executors

/** Error con código para Dart (`DeviceErrorCode`). */
class DeviceError(val code: String, message: String?) : Exception(message)

/**
 * Canal `kais/device`: identidad e integridad del celular. Las operaciones
 * del Keystore corren fuera del hilo principal; la respuesta vuelve a él.
 */
class DeviceChannel(
    private val context: Context,
    messenger: BinaryMessenger,
    private val identity: DeviceIdentityService = DeviceIdentityService(),
    private val integrity: DeviceIntegrityService = DeviceIntegrityService(context),
) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())

    init {
        MethodChannel(messenger, NAME).setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "requestIntegrityToken" -> {
                val hash = call.argument<String>("requestHash")
                    ?: return result.error("invalidArguments", "Falta requestHash", null)
                integrity.requestToken(
                    hash,
                    onSuccess = { result.success(it) },
                    onError = { result.error(it.code, it.message, null) },
                )
            }
            "prepareIntegrity" -> integrity.prepare(
                onSuccess = { result.success(null) },
                onError = { result.error(it.code, it.message, null) },
            )
            "appAttestGenerateKey", "appAttestAttest", "appAttestAssert" ->
                result.error("unsupported", "App Attest solo existe en iOS", null)
            else -> executor.execute {
                val outcome = try {
                    Outcome.Ok(handle(call))
                } catch (e: DeviceError) {
                    Outcome.Fail(e.code, e.message)
                } catch (e: NotImplementedError) {
                    Outcome.NotImplemented
                } catch (e: Exception) {
                    Outcome.Fail("internal", e.message)
                }
                main.post {
                    when (outcome) {
                        is Outcome.Ok -> result.success(outcome.value)
                        is Outcome.Fail -> result.error(outcome.code, outcome.message, null)
                        Outcome.NotImplemented -> result.notImplemented()
                    }
                }
            }
        }
    }

    private fun alias(call: MethodCall): String =
        call.argument<String>("alias")?.takeIf { it.isNotBlank() }
            ?: throw DeviceError("invalidArguments", "Falta alias")

    private fun handle(call: MethodCall): Any? = when (call.method) {
        "getOrCreateSigningKey" -> identity.getOrCreateSigningKey(alias(call))
        "sign" -> identity.sign(
            alias(call),
            call.argument<ByteArray>("data")
                ?: throw DeviceError("invalidArguments", "Faltan datos"),
        )
        "deleteKey" -> {
            identity.deleteKey(alias(call))
            null
        }
        "keyStatus" -> identity.status(alias(call))
        "keySecurityLevel" -> identity.securityLevel(alias(call))
        "deviceInfo" -> deviceInfo()
        else -> throw NotImplementedError()
    }

    private fun deviceInfo(): Map<String, String> {
        val name = try {
            Settings.Global.getString(context.contentResolver, "device_name")
        } catch (e: Exception) {
            null
        }
        return mapOf(
            "name" to (name?.takeIf { it.isNotBlank() } ?: "${Build.MANUFACTURER} ${Build.MODEL}"),
            "manufacturer" to Build.MANUFACTURER,
            "model" to Build.MODEL,
            "systemVersion" to Build.VERSION.RELEASE,
        )
    }

    private sealed class Outcome {
        class Ok(val value: Any?) : Outcome()
        class Fail(val code: String, val message: String?) : Outcome()
        object NotImplemented : Outcome()
    }

    companion object {
        const val NAME = "kais/device"

        /** Un solo hilo para todo el proceso, aunque se recree la actividad. */
        private val executor = Executors.newSingleThreadExecutor()
    }
}
