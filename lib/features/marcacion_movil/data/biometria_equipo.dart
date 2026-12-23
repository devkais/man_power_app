import '../../../core/platform/local_biometrics.dart';
import '../domain/resultado_marcacion.dart';
import '../domain/servicios_marcacion.dart';

/// La biometría del teléfono ([LocalBiometrics]) como la necesita una marca.
class BiometriaEquipo implements ServicioBiometria {
  BiometriaEquipo(this._biometrics);

  static const _motivo = 'Confirma tu identidad para marcar';

  final LocalBiometrics _biometrics;

  @override
  Future<ResultadoBiometria> verificar() async {
    try {
      return switch (await _biometrics.authenticate(_motivo)) {
        BiometricResult.verified => ResultadoBiometria.verificada,
        BiometricResult.canceled => ResultadoBiometria.cancelada,
        BiometricResult.notRecognized => ResultadoBiometria.noReconocida,
        BiometricResult.unavailable ||
        BiometricResult.deviceError => ResultadoBiometria.noDisponible,
        BiometricResult.busy => ResultadoBiometria.ocupada,
        BiometricResult.lockedOut => ResultadoBiometria.bloqueada,
      };
    } on BiometricException catch (e) {
      throw FalloBiometria(e);
    }
  }
}
