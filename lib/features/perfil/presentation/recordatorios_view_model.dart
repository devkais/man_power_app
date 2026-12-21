import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/local_notifications.dart';
import '../domain/perfil_repository.dart';
import '../domain/recordatorios.dart';
import 'perfil_providers.dart';

/// Preferencias de recordatorios y el permiso de avisos a la hora exacta.
/// La View solo muestra los interruptores y el diálogo que explica el
/// permiso.
class RecordatoriosViewModel extends AsyncNotifier<Recordatorios> {
  PerfilRepository get _repo => ref.read(perfilRepositoryProvider);
  LocalNotifications get _notificaciones =>
      ref.read(localNotificationsProvider);

  @override
  Future<Recordatorios> build() => _repo.obtenerRecordatorios();

  /// Actualización optimista: cambia la UI al instante y guarda en segundo plano.
  Future<void> actualizar(Recordatorios Function(Recordatorios) cambio) async {
    final actual = state.value;
    if (actual == null) return;
    final nuevo = cambio(actual);
    state = AsyncData(nuevo);
    try {
      await _repo.guardarRecordatorios(nuevo);
    } catch (e, st) {
      state = AsyncError(e, st);
      state = AsyncData(actual);
    }
  }

  /// Las acciones devuelven `true` cuando la View debe explicar y pedir el
  /// permiso de avisos a la hora exacta: se activó un recordatorio con hora
  /// y el sistema no lo permite.
  Future<bool> cambiarEntradaManana(bool activo) =>
      _cambiar((r) => r.copyWith(entradaManana: activo), activoConHora: activo);

  Future<bool> cambiarAlmuerzo(bool activo) =>
      _cambiar((r) => r.copyWith(almuerzo: activo), activoConHora: activo);

  Future<bool> cambiarEstadoVacaciones(bool activo) => _cambiar(
    (r) => r.copyWith(estadoVacaciones: activo),
    activoConHora: false,
  );

  Future<bool> _cambiar(
    Recordatorios Function(Recordatorios) cambio, {
    required bool activoConHora,
  }) async {
    await actualizar(cambio);
    if (!activoConHora || !ref.mounted) return false;
    return !await _notificaciones.avisosExactos();
  }

  /// Abre el ajuste del sistema para permitir «Alarmas y recordatorios».
  Future<void> pedirAvisosExactos() => _notificaciones.pedirAvisosExactos();
}

final recordatoriosViewModelProvider =
    AsyncNotifierProvider<RecordatoriosViewModel, Recordatorios>(
      RecordatoriosViewModel.new,
    );

/// Hay recordatorios con hora y el sistema puede retrasarlos (sin permiso de
/// alarmas exactas).
final avisosPuedenRetrasarseProvider = Provider.autoDispose<bool>((ref) {
  final recordatorios = ref.watch(recordatoriosViewModelProvider).value;
  if (recordatorios == null || !recordatorios.conHora) return false;
  return ref.watch(avisosExactosProvider).value == false;
});
