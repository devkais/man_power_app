import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:man_power_app/features/marcacion_movil/data/biometria_equipo.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';

class _Auth implements LocalAuthentication {
  Object? respuesta = true;
  bool? soloBiometria;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object?> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    soloBiometria = biometricOnly;
    if (respuesta case final bool valor) return valor;
    throw respuesta!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late _Auth auth;
  late BiometriaEquipo biometria;

  setUp(() {
    auth = _Auth();
    biometria = BiometriaEquipo(auth);
  });

  test('verificada, solo con huella o rostro', () async {
    expect(await biometria.verificar(), ResultadoBiometria.verificada);
    expect(auth.soloBiometria, isTrue);
  });

  test('no reconocido: cancelada', () async {
    auth.respuesta = false;
    expect(await biometria.verificar(), ResultadoBiometria.cancelada);
  });

  // iOS dice «sin biometría registrada» también con el sensor bloqueado:
  // consultarla antes dejaría marcar sin verificación tras varios fallos. El
  // doble lanza si se llama a otra cosa que `authenticate`.

  final esperados = {
    LocalAuthExceptionCode.userCanceled: ResultadoBiometria.cancelada,
    LocalAuthExceptionCode.systemCanceled: ResultadoBiometria.cancelada,
    LocalAuthExceptionCode.timeout: ResultadoBiometria.cancelada,
    LocalAuthExceptionCode.temporaryLockout: ResultadoBiometria.cancelada,
    LocalAuthExceptionCode.biometricLockout: ResultadoBiometria.cancelada,
    LocalAuthExceptionCode.unknownError: ResultadoBiometria.cancelada,
    LocalAuthExceptionCode.noBiometricHardware: ResultadoBiometria.noDisponible,
    LocalAuthExceptionCode.noBiometricsEnrolled:
        ResultadoBiometria.noDisponible,
    LocalAuthExceptionCode.noCredentialsSet: ResultadoBiometria.noDisponible,
    LocalAuthExceptionCode.deviceError: ResultadoBiometria.noDisponible,
    LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
        ResultadoBiometria.temporalmenteIndisponible,
    LocalAuthExceptionCode.authInProgress: ResultadoBiometria.cancelada,
  };
  for (final MapEntry(key: codigo, value: esperado) in esperados.entries) {
    test('${codigo.name} → ${esperado.name}', () async {
      auth.respuesta = LocalAuthException(code: codigo);
      expect(await biometria.verificar(), esperado);
    });
  }

  test('un fallo de la plataforma no deja marcar sin verificar', () async {
    auth.respuesta = PlatformException(code: 'x');
    expect(await biometria.verificar(), ResultadoBiometria.cancelada);
  });

  for (final fallo in [
    MissingPluginException(),
    PlatformException(code: 'channel-error'),
  ]) {
    test('sin el plugin (${fallo.runtimeType}): fallo técnico', () async {
      auth.respuesta = fallo;
      await expectLater(
        biometria.verificar(),
        throwsA(isA<FalloPreparacion>()),
      );
    });
  }
}
