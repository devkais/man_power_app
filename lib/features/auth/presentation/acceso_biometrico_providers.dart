import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'acceso_biometrico_state.dart';
import 'acceso_biometrico_view_model.dart';
import 'auth_view_model.dart';

/// Lo que hay que tapar ahora. En el login no hay nada privado: el bloqueo
/// solo cuenta con una sesión dentro o por restaurar.
final coberturaAccesoProvider = Provider<CoberturaAcceso>((ref) {
  final acceso = ref.watch(accesoBiometricoProvider);
  final enLogin = ref.watch(
    authViewModelProvider.select(
      (s) => !s.isLoading && !s.hasError && s.value == null,
    ),
  );
  if (enLogin) return CoberturaAcceso.ninguna;
  return switch (acceso) {
    AccesoDesactivado() ||
    AccesoDesbloqueado(oculto: false) => CoberturaAcceso.ninguna,
    AccesoDesbloqueado() ||
    AccesoBloqueado(comprobando: true) => CoberturaAcceso.privacidad,
    _ => CoberturaAcceso.bloqueo,
  };
});

/// Hay una sesión, pero nadie la ha desbloqueado: lo que ocurra debajo no se
/// está viendo.
final appBloqueadaProvider = Provider<bool>(
  (ref) => ref.watch(coberturaAccesoProvider) == CoberturaAcceso.bloqueo,
);
