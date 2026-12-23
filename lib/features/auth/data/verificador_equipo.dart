import '../../../core/platform/local_biometrics.dart';
import '../domain/acceso_biometrico.dart';

/// La biometría del teléfono ([LocalBiometrics]) como la necesita el acceso.
class VerificadorEquipo implements VerificadorAcceso {
  const VerificadorEquipo(this._biometrics);

  final LocalBiometrics _biometrics;

  @override
  bool get enCurso => _biometrics.inProgress;

  @override
  Future<ResultadoVerificacion> verificar(String motivo) async {
    try {
      return switch (await _biometrics.authenticate(motivo)) {
        BiometricResult.verified => ResultadoVerificacion.verificada,
        BiometricResult.canceled => ResultadoVerificacion.cancelada,
        BiometricResult.notRecognized => ResultadoVerificacion.noReconocida,
        BiometricResult.unavailable => ResultadoVerificacion.noDisponible,
        // No retira el acceso: el celular puede seguir teniendo biometría.
        BiometricResult.deviceError => ResultadoVerificacion.fallo,
        BiometricResult.busy => ResultadoVerificacion.ocupada,
        BiometricResult.lockedOut => ResultadoVerificacion.bloqueada,
      };
    } on BiometricException {
      return ResultadoVerificacion.fallo;
    }
  }

  /// Solo iOS dice qué sensor es, y allí son Face ID y Touch ID.
  @override
  Future<TipoBiometria> tipo() async => switch (await _biometrics.kind()) {
    BiometricKind.face => TipoBiometria.faceId,
    BiometricKind.fingerprint => TipoBiometria.touchId,
    BiometricKind.other => TipoBiometria.otra,
    BiometricKind.none => TipoBiometria.ninguna,
  };
}
