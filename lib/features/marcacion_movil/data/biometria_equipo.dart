import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import 'package:local_auth_darwin/local_auth_darwin.dart';

import '../domain/resultado_marcacion.dart';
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
        LocalAuthExceptionCode.deviceError => ResultadoBiometria.noDisponible,
        LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable =>
          ResultadoBiometria.temporalmenteIndisponible,
        // Cancelar, agotar el tiempo, bloquear el sensor a base de fallos o
        // tener otra verificación en curso no puede servir para marcar sin
        // verificación.
        _ => ResultadoBiometria.cancelada,
      };
    } on MissingPluginException catch (e) {
      throw FalloPreparacion(e);
    } on PlatformException catch (e) {
      // Así informa Pigeon de que falta la parte nativa del plugin.
      if (e.code == 'channel-error') throw FalloPreparacion(e);
      return ResultadoBiometria.cancelada;
    }
  }
}
