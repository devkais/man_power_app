import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';

enum BiometricResult {
  verified,

  /// La persona o el sistema cerraron el diálogo.
  canceled,

  /// No coincidió o se agotó el tiempo.
  notRecognized,

  /// Sin sensor, sin huella ni rostro registrados o sin permiso para usarlos.
  /// iOS no distingue un permiso negado de un teléfono sin sensor.
  unavailable,

  /// El teléfono no pudo verificar (sin espacio, falta una actualización de
  /// seguridad): no significa que ya no tenga huella ni rostro.
  deviceError,

  /// El sensor está en uso: se puede repetir enseguida.
  busy,

  /// Demasiados fallos: hay que desbloquear antes el celular.
  lockedOut,
}

/// Lo que el sistema deja saber del sensor. Android no dice cuál es ([other]).
enum BiometricKind { face, fingerprint, other, none }

/// La verificación no se pudo iniciar en esta instalación: fallo técnico.
class BiometricException implements Exception {
  const BiometricException(this.cause);
  final Object cause;

  @override
  String toString() => 'BiometricException($cause)';
}

/// Huella o rostro del teléfono (`BiometricPrompt` / `LAContext`). Nunca admite
/// el PIN ni el patrón. Único lugar de la app que usa `local_auth`: cada módulo
/// lo adapta en su `data/`.
class LocalBiometrics {
  LocalBiometrics([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;
  int _open = 0;

  /// El diálogo del sistema está abierto: la app pierde el foco por eso.
  bool get inProgress => _open > 0;

  /// Solo para elegir textos o saber si vale la pena ofrecerla. iOS responde
  /// [BiometricKind.none] también con el sensor bloqueado: no sirve para
  /// decidir si se puede verificar.
  Future<BiometricKind> kind() async {
    try {
      final available = await _auth.getAvailableBiometrics();
      if (available.isEmpty) return BiometricKind.none;
      if (available.contains(BiometricType.face)) return BiometricKind.face;
      return available.contains(BiometricType.fingerprint)
          ? BiometricKind.fingerprint
          : BiometricKind.other;
    } on Object {
      return BiometricKind.none;
    }
  }

  /// Muestra el diálogo del sistema con [reason]. Lanza [BiometricException].
  ///
  /// No consulta antes los registrados: iOS responde «ninguno» también con el
  /// sensor bloqueado. El motivo exacto lo da `authenticate`.
  Future<BiometricResult> authenticate(String reason) async {
    _open++;
    try {
      final verified = await _auth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        authMessages: const [
          AndroidAuthMessages(
            signInTitle: 'Verifica tu identidad',
            signInHint: '',
            cancelButton: 'Cancelar',
          ),
          IOSAuthMessages(localizedFallbackTitle: ''),
        ],
      );
      return verified
          ? BiometricResult.verified
          : BiometricResult.notRecognized;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.userCanceled ||
        LocalAuthExceptionCode.systemCanceled ||
        LocalAuthExceptionCode.userRequestedFallback =>
          BiometricResult.canceled,
        LocalAuthExceptionCode.timeout => BiometricResult.notRecognized,
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noCredentialsSet => BiometricResult.unavailable,
        LocalAuthExceptionCode.deviceError => BiometricResult.deviceError,
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable ||
        LocalAuthExceptionCode.authInProgress => BiometricResult.busy,
        LocalAuthExceptionCode.temporaryLockout ||
        LocalAuthExceptionCode.biometricLockout => BiometricResult.lockedOut,
        // `uiUnavailable`, `unknownError` y los que agregue el plugin.
        _ => throw BiometricException(e),
      };
    } on MissingPluginException catch (e) {
      throw BiometricException(e);
    } on PlatformException catch (e) {
      throw BiometricException(e);
    } finally {
      _open--;
    }
  }
}
