import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../shared/presentation/refrescar.dart';
import 'auth_view_model.dart';

/// Único coordinador de la renovación de la sesión según el ciclo de vida. Lo
/// activa `MainShell` (hay sesión mientras esté montado), que además le
/// entrega cada cambio de estado de la app ([alCambiarCiclo]):
/// - renueva una vez la sesión restaurada al abrir la app;
/// - tras un regreso **efectivo** desde segundo plano (`hidden`/`paused` →
///   `resumed`) renueva y recarga las consultas en uso. Perder el foco un
///   momento (`inactive` → `resumed`) no hace nada.
/// No hay renovación por intervalo.
class RenovacionSesionSync extends Notifier<void> {
  bool _enSegundoPlano = false;

  @override
  void build() {
    _enSegundoPlano = false;
    final auth = ref.read(authViewModelProvider.notifier);
    // Al restaurar no hace falta recargar: las consultas que empiezan ahora
    // esperan a la renovación.
    if (auth.tomarRestauracion()) unawaited(auth.renovarSesion());
  }

  void alCambiarCiclo(AppLifecycleState estado) {
    switch (estado) {
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _enSegundoPlano = true;
      case AppLifecycleState.resumed when _enSegundoPlano:
        _enSegundoPlano = false;
        _alVolver();
      case _:
        break;
    }
  }

  /// La recarga se pide con la renovación ya en curso: `ApiClient` retiene
  /// esas consultas hasta que termina y salen una sola vez, con el token
  /// nuevo. Pedirla al final repetiría las que empezaron mientras tanto (p.
  /// ej. si cambió el día). Si la renovación falla por red salen igual, y si
  /// la sesión termina se cancelan.
  void _alVolver() {
    if (ref.read(sessionTokenProvider) == null) return;
    // Ya se está renovando (al abrir, o un regreso anterior): sus consultas
    // siguen esperando.
    final sesion = ref.read(sessionTokenProvider.notifier);
    if (sesion.renovacionEnCurso != null) return;
    unawaited(ref.read(authViewModelProvider.notifier).renovarSesion());
    ref.read(refrescarDatosProvider)();
  }
}

final renovacionSesionSyncProvider =
    NotifierProvider.autoDispose<RenovacionSesionSync, void>(
      RenovacionSesionSync.new,
    );
