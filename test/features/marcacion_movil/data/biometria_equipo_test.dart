import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:man_power_app/core/platform/local_biometrics.dart';
import 'package:man_power_app/features/marcacion_movil/data/biometria_equipo.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';

import '../../../support/fake_local_auth.dart';

/// La traducción de cada código del plugin está en
/// `core/platform/local_biometrics_test.dart`.
void main() {
  late FakeLocalAuth auth;
  late BiometriaEquipo biometria;

  setUp(() {
    auth = FakeLocalAuth();
    biometria = BiometriaEquipo(LocalBiometrics(auth));
  });

  for (final (respuesta, esperado) in <(Object, ResultadoBiometria)>[
    (true, ResultadoBiometria.verificada),
    (false, ResultadoBiometria.noReconocida),
    (LocalAuthExceptionCode.userCanceled, ResultadoBiometria.cancelada),
    (
      LocalAuthExceptionCode.noBiometricHardware,
      ResultadoBiometria.noDisponible,
    ),
    (LocalAuthExceptionCode.deviceError, ResultadoBiometria.noDisponible),
    (LocalAuthExceptionCode.authInProgress, ResultadoBiometria.ocupada),
    (LocalAuthExceptionCode.biometricLockout, ResultadoBiometria.bloqueada),
  ]) {
    test('$respuesta → ${esperado.name}', () async {
      auth.respuesta = respuesta is LocalAuthExceptionCode
          ? LocalAuthException(code: respuesta)
          : respuesta;
      expect(await biometria.verificar(), esperado);
      expect(auth.motivo, 'Confirma tu identidad para marcar');
    });
  }

  test('no se pudo iniciar: error de la marca', () async {
    auth.respuesta = MissingPluginException();
    await expectLater(biometria.verificar(), throwsA(isA<FalloBiometria>()));
  });
}
