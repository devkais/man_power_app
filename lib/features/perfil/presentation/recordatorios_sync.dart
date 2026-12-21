import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/ids_notificaciones.dart';
import '../../../core/notifications/local_notifications.dart';
import '../../../core/utils/clock_time.dart';
import '../../../core/utils/formatters.dart';
import '../../asistencias/public/domain.dart';
import '../../asistencias/public/providers.dart';
import '../../auth/presentation/auth_view_model.dart';
import '../domain/recordatorios.dart';
import 'recordatorios_view_model.dart';

/// Minutos de anticipación del aviso de entrada.
const avisoEntradaAntes = Duration(minutes: 5);

/// Hora del aviso de entrada: 5 minutos antes del primer tramo.
ClockTime? horaAvisoEntrada(List<TramoJornada> tramos, ClockTime? entrada) {
  final inicio = tramos.isNotEmpty ? tramos.first.inicioEsperado : entrada;
  if (inicio == null) return null;
  return ClockTime.fromDateTime(
    DateTime(
      2000,
      1,
      1,
      inicio.hour,
      inicio.minute,
    ).subtract(avisoEntradaAntes),
  );
}

/// Mantiene programadas las notificaciones de jornada según las preferencias
/// de Recordatorios y el horario del empleado. Se activa desde el shell
/// principal (solo con sesión). Los cambios de vacaciones los avisa
/// `app/avisos/avisos_vacaciones.dart`.
final recordatoriosSyncProvider = Provider.autoDispose<void>((ref) {
  final notificaciones = ref.watch(localNotificationsProvider);
  final usuarioId = ref.watch(authViewModelProvider.select((s) => s.value?.id));
  if (usuarioId == null) return;

  final preferencias = ref.watch(recordatoriosViewModelProvider).value;
  final tramos = ref.watch(tramosReferenciaProvider).value;
  // Al conceder "Alarmas y recordatorios" se reprograman como exactos.
  ref.watch(avisosExactosProvider.select((v) => v.value));
  if (preferencias == null || tramos == null) return;
  unawaited(_programarJornada(notificaciones, preferencias, tramos));
});

Future<void> _programarJornada(
  LocalNotifications n,
  Recordatorios r,
  List<TramoJornada> tramos,
) async {
  final entrada = r.entradaManana ? horaAvisoEntrada(tramos, null) : null;
  final pausa = r.almuerzo ? pausaEntreTramos(tramos) : null;
  if (entrada != null || pausa != null || r.estadoVacaciones) {
    await n.pedirPermiso();
  }

  for (final d in IdsNotificaciones.diasLaborables) {
    if (entrada == null) {
      await n.cancelar(IdsNotificaciones.entrada(d));
    } else {
      await n.programarSemanal(
        id: IdsNotificaciones.entrada(d),
        diaSemana: d,
        hora: entrada,
        titulo: 'Tu jornada empieza en 5 minutos',
        cuerpo:
            'Entrada ${Fmt.time(tramos.first.inicioEsperado)}. '
            'Recuerda marcar en el biométrico.',
      );
    }
    if (pausa == null) {
      await n.cancelar(IdsNotificaciones.almuerzo(d));
    } else {
      await n.programarSemanal(
        id: IdsNotificaciones.almuerzo(d),
        diaSemana: d,
        hora: pausa.$1,
        titulo: 'Hora de almuerzo',
        cuerpo:
            'Almuerzo ${Fmt.timeRange(pausa.$1, pausa.$2)}. '
            'Marca tu salida y tu regreso.',
      );
    }
  }
}
