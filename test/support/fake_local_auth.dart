import 'dart:async';

import 'package:local_auth/local_auth.dart';

/// Doble del plugin de biometría. [respuesta]: `bool` o el objeto a lanzar.
class FakeLocalAuth implements LocalAuthentication {
  Object respuesta = true;

  /// Lo que dice el sistema que hay registrado.
  List<BiometricType> registradas = [BiometricType.strong];

  /// Retiene el diálogo abierto.
  Completer<void>? espera;

  /// Veces que se mostró el diálogo.
  int dialogos = 0;
  bool? soloBiometria;
  String? motivo;

  @override
  Future<bool> authenticate({
    required String localizedReason,
    Iterable<Object?> authMessages = const [],
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async {
    soloBiometria = biometricOnly;
    motivo = localizedReason;
    dialogos++;
    await espera?.future;
    if (respuesta case final bool valor) return valor;
    throw respuesta;
  }

  @override
  Future<List<BiometricType>> getAvailableBiometrics() async => registradas;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
