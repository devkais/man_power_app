import 'package:flutter_riverpod/misc.dart';

import '../../core/notifications/local_notifications.dart';
import '../../features/asistencias/public/providers.dart';
import '../../features/auth/presentation/auth_view_model.dart';
import '../../features/avisos/presentation/widgets/campana_avisos.dart';
import '../../features/vacaciones/public/providers.dart';
import '../../shared/presentation/empleado_header.dart';
import '../../shared/presentation/refrescar.dart';

/// Conecta el encabezado y el refresco global (`shared/`) con los módulos
/// que tienen esos datos (ver `appOverrides`).
List<Override> encabezadoYRefrescoOverrides() => [
  // "Contabilidad · #1042": departamento (si otra pantalla ya cargó el
  // historial de vacaciones) y número de empleado. Sin departamento se usa
  // el rol de `/auth/me`. El encabezado no descarga el historial.
  datosEmpleadoProvider.overrideWith((ref) {
    final usuario = ref.watch(usuarioActualProvider);
    final departamento = ref.watch(departamentoProvider);
    return DatosEmpleado(
      nombre: usuario.nombreCompleto,
      subtitulo: [
        departamento ?? usuario.nombreRoles,
        if (usuario.empleadoId != null) '#${usuario.empleadoId}',
      ].join(' · '),
    );
  }),
  // Con la mascota apagada, los avisos se abren desde aquí.
  campanaEncabezadoProvider.overrideWithValue(const CampanaAvisos()),
  refrescarDatosProvider.overrideWith(
    (ref) => () {
      ref.invalidate(vacacionesViewModelProvider);
      // El permiso de alarmas exactas pudo cambiar en los ajustes del sistema.
      ref.invalidate(avisosExactosProvider);
      ref.read(refrescarAsistenciasProvider)();
    },
  ),
];
