import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:man_power_app/core/platform/local_biometrics.dart';

import '../../support/fake_local_auth.dart';

void main() {
  late FakeLocalAuth auth;
  late LocalBiometrics biometrics;

  setUp(() {
    auth = FakeLocalAuth();
    biometrics = LocalBiometrics(auth);
  });

  test('verificada, solo con huella o rostro y con el motivo pedido', () async {
    expect(await biometrics.authenticate('motivo'), BiometricResult.verified);
    expect(auth.soloBiometria, isTrue);
    expect(auth.motivo, 'motivo');
  });

  test('no reconocido', () async {
    auth.respuesta = false;
    expect(
      await biometrics.authenticate('motivo'),
      BiometricResult.notRecognized,
    );
  });

  // iOS dice «sin biometría registrada» también con el sensor bloqueado:
  // consultarla antes confundiría los dos casos. El doble lanza si se llama a
  // otra cosa que `authenticate`.

  // `null`: fallo técnico. Con todos los códigos del plugin: uno nuevo debe
  // decidirse aquí.
  const esperados = <LocalAuthExceptionCode, BiometricResult?>{
    LocalAuthExceptionCode.userCanceled: BiometricResult.canceled,
    LocalAuthExceptionCode.systemCanceled: BiometricResult.canceled,
    LocalAuthExceptionCode.userRequestedFallback: BiometricResult.canceled,
    LocalAuthExceptionCode.timeout: BiometricResult.notRecognized,
    LocalAuthExceptionCode.temporaryLockout: BiometricResult.lockedOut,
    LocalAuthExceptionCode.biometricLockout: BiometricResult.lockedOut,
    LocalAuthExceptionCode.noBiometricHardware: BiometricResult.unavailable,
    LocalAuthExceptionCode.noBiometricsEnrolled: BiometricResult.unavailable,
    LocalAuthExceptionCode.noCredentialsSet: BiometricResult.unavailable,
    LocalAuthExceptionCode.deviceError: BiometricResult.deviceError,
    LocalAuthExceptionCode.biometricHardwareTemporarilyUnavailable:
        BiometricResult.busy,
    LocalAuthExceptionCode.authInProgress: BiometricResult.busy,
    LocalAuthExceptionCode.uiUnavailable: null,
    LocalAuthExceptionCode.unknownError: null,
  };
  for (final codigo in LocalAuthExceptionCode.values) {
    test('${codigo.name} → ${esperados[codigo]?.name ?? 'fallo'}', () async {
      expect(esperados, contains(codigo));
      auth.respuesta = LocalAuthException(code: codigo);
      final resultado = biometrics.authenticate('motivo');
      if (esperados[codigo] case final esperado?) {
        expect(await resultado, esperado);
      } else {
        await expectLater(resultado, throwsA(isA<BiometricException>()));
      }
    });
  }

  for (final fallo in [
    MissingPluginException(),
    PlatformException(code: 'channel-error'),
    PlatformException(code: 'x'),
  ]) {
    test('fallo de la plataforma ($fallo): nunca verificada', () async {
      auth.respuesta = fallo;
      await expectLater(
        biometrics.authenticate('motivo'),
        throwsA(isA<BiometricException>()),
      );
    });
  }
}
