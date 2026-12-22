import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_day.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../domain/vacaciones.dart';
import '../domain/vacaciones_repository.dart';
import 'vacaciones_providers.dart';

@immutable
class VacacionesState {
  const VacacionesState({
    required this.cuenta,
    required this.solicitudes,
    this.visible = true,
  });

  /// Sin `vacaciones.personales.ver`: no se consultan saldo ni historial,
  /// pero se puede solicitar si se tiene `crear`.
  const VacacionesState.sinLectura()
    : cuenta = null,
      solicitudes = const [],
      visible = false;

  /// `null` si el empleado no tiene cuenta activa de vacaciones (o si no
  /// puede verla: ver [visible]).
  final CuentaVacaciones? cuenta;

  /// `false` si el usuario no tiene permiso para ver saldo e historial.
  final bool visible;

  /// ID descendente (la más reciente primero).
  final List<SolicitudVacaciones> solicitudes;

  SaldoVacaciones? get saldo => cuenta == null
      ? null
      : SaldoVacaciones(
          cuenta: cuenta!,
          pendientes: solicitudes
              .where((s) => s.estado == EstadoSolicitud.pendiente)
              .fold(0, (t, s) => t + s.diasComprometidos),
        );

  SolicitudVacaciones? get ultimaSolicitud =>
      solicitudes.isEmpty ? null : solicitudes.first;

  /// Departamento según la solicitud más reciente que lo informe.
  String? get departamento {
    for (final s in solicitudes) {
      if (s.departamento != null) return s.departamento;
    }
    return null;
  }

  SolicitudVacaciones? porId(int id) {
    for (final s in solicitudes) {
      if (s.id == id) return s;
    }
    return null;
  }
}

class VacacionesViewModel extends AsyncNotifier<VacacionesState> {
  VacacionesRepository get _repo => ref.read(vacacionesRepositoryProvider);

  @override
  Future<VacacionesState> build() async {
    // Pertenece al inicio de sesión vigente: otra sesión empieza de cero.
    ref.watch(sesionIdProvider);
    final puedeVer = ref.watch(
      authViewModelProvider.select(
        (s) => s.value?.puede(PermisoVacaciones.ver) ?? false,
      ),
    );
    if (!puedeVer) return const VacacionesState.sinLectura();
    final (
      cuenta,
      solicitudes,
    ) = await (_repo.obtenerCuenta(), _repo.obtenerSolicitudes()).wait
        .onError<ParallelWaitError>((e, _) {
          // Se propaga el primer error real (no el envoltorio).
          throw (e.errors.$1 ?? e.errors.$2)!.error;
        });
    final estado = VacacionesState(cuenta: cuenta, solicitudes: solicitudes);
    if (ref.mounted && estado.departamento != null) {
      ref.read(departamentoProvider.notifier).set(estado.departamento);
    }
    return estado;
  }

  /// Aplica en pantalla la respuesta del servidor apenas llega (sin esperar
  /// la recarga) y revalida en segundo plano lo que cambia de rebote: saldo,
  /// pendientes y, al reprogramar, la solicitud anterior.
  Future<SolicitudVacaciones> _aplicar(
    Future<SolicitudVacaciones> Function() accion,
  ) async {
    final resultado = await accion();
    if (!ref.mounted) return resultado;
    final actual = state.value;
    if (actual != null && actual.visible) {
      final solicitudes = [
        resultado,
        for (final s in actual.solicitudes)
          if (s.id != resultado.id) s,
      ]..sort((a, b) => b.id.compareTo(a.id));
      state = AsyncData(
        VacacionesState(cuenta: actual.cuenta, solicitudes: solicitudes),
      );
    }
    ref.invalidateSelf();
    return resultado;
  }

  Future<SolicitudVacaciones> solicitarVacaciones({
    required List<DiaSolicitud> dias,
    String? motivo,
  }) => _aplicar(() => _repo.solicitarVacaciones(dias: dias, motivo: motivo));

  Future<SolicitudVacaciones> editarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    String? motivo,
  }) => _aplicar(() => _repo.editarSolicitud(id, dias: dias, motivo: motivo));

  /// Revalida con el día y el estado de ahora (la hoja pudo quedar abierta
  /// a medianoche o la solicitud cambiar): `null` si todavía se puede anular;
  /// si no, el mensaje para el empleado.
  String? motivoNoAnulable(SolicitudVacaciones original) {
    ref.read(businessDayProvider.notifier).check();
    final hoy = ref.read(businessDayProvider);
    final actual = state.value?.porId(original.id) ?? original;
    if (!actual.noIniciada(hoy)) {
      return 'Estas vacaciones ya empezaron: ya no se pueden anular.';
    }
    if (!actual.puedeAnularse(hoy)) {
      return 'Esta solicitud cambió y ya no se puede anular.';
    }
    return null;
  }

  Future<SolicitudVacaciones> anularSolicitud(
    int id, {
    required String motivo,
  }) => _aplicar(() => _repo.anularSolicitud(id, motivo: motivo));

  Future<SolicitudVacaciones> reprogramarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    required String motivo,
  }) => _aplicar(
    () => _repo.reprogramarSolicitud(id, dias: dias, motivo: motivo),
  );
}

/// Vive mientras alguna pantalla lo use; al cerrar sesión se descarta.
final vacacionesViewModelProvider =
    AsyncNotifierProvider.autoDispose<VacacionesViewModel, VacacionesState>(
      VacacionesViewModel.new,
    );
