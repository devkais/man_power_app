import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';

import '../domain/servicios_marcacion.dart';

/// Huella o rostro del teléfono (`BiometricPrompt` / `LAContext`). No se
/// admite el PIN ni el patrón: el contrato pide biometría.
class BiometriaEquipo implements ServicioBiometria {
  BiometriaEquipo([LocalAuthentication? auth])
    : _auth = auth ?? LocalAuthentication();

  static const _motivo = 'Confirma tu identidad para marcar asistencia';

  final LocalAuthentication _auth;

  @override
  Future<ResultadoBiometria> verificar() async {
    try {
      // Sin consultar antes los registrados: iOS responde «ninguno» también con
      // el sensor bloqueado, y fallar a propósito permitiría marcar sin
      // verificación. El motivo exacto lo da `authenticate`.
      final verificada = await _auth.authenticate(
        localizedReason: _motivo,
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
      return verificada
          ? ResultadoBiometria.verificada
          : ResultadoBiometria.cancelada;
    } on LocalAuthException catch (e) {
      return switch (e.code) {
        LocalAuthExceptionCode.noBiometricHardware ||
        LocalAuthExceptionCode.noBiometricsEnrolled ||
        LocalAuthExceptionCode.noCredentialsSet ||
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable ||
        LocalAuthExceptionCode.deviceError => ResultadoBiometria.noDisponible,
        // Cancelar, agotar el tiempo o bloquear el sensor a base de fallos
        // no puede servir para marcar sin verificación.
        _ => ResultadoBiometria.cancelada,
      };
    } on PlatformException {
      return ResultadoBiometria.cancelada;
    } on MissingPluginException {
      return ResultadoBiometria.noDisponible;
    }
  }
}
