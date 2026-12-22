import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/notifications/ids_notificaciones.dart';
import '../../../core/notifications/programador_recordatorios.dart';
import '../../../core/notifications/local_notifications.dart';
import '../../../core/utils/clock_offset.dart';
import '../../../core/utils/clock_time.dart';
import '../../../core/utils/formatters.dart';
import '../../asistencias/public/domain.dart';
import '../../asistencias/public/providers.dart';
import '../../auth/public/providers.dart';
import '../domain/carga_recordatorio.dart';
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
/// `app/avisos/anunciar_vacaciones.dart`.
///
/// Las horas del horario son de Bolivia según el servidor; el teléfono puede
/// ir adelantado o atrasado, así que se compensa el desfase
/// `horaServidor − horaTelefono` ([clockOffsetProvider], que solo cambia
/// cuando se movió al menos un minuto). Se reprograma al cambiar las
/// preferencias, el horario, el permiso de alarmas exactas o ese desfase.
/// Programar y cancelar pasan por [ProgramadorRecordatorios]: no hay
/// duplicados ni una programación vieja que termine tras cerrar sesión.
final recordatoriosSyncProvider = Provider.autoDispose<void>((ref) {
  final programador = ref.watch(programadorRecordatoriosProvider);
  final usuarioId = ref.watch(authViewModelProvider.select((s) => s.value?.id));
  if (usuarioId == null) return;

  final preferencias = ref.watch(recordatoriosViewModelProvider).value;
  final tramos = ref.watch(tramosReferenciaProvider).value;
  // Al conceder "Alarmas y recordatorios" se reprograman como exactos.
  final exactos = ref.watch(avisosExactosProvider.select((v) => v.value));
  final desfase = ref.watch(clockOffsetProvider);
  if (preferencias == null || tramos == null) return;
  unawaited(
    programador
        .aplicar(
          recordatoriosDeJornada(
            preferencias,
            tramos,
            desfase: desfase,
            carga: CargaRecordatorio(usuarioId).codificar(),
          ),
          pedirPermiso: preferencias.conHora || preferencias.estadoVacaciones,
          variante: 'exactos=$exactos',
        )
        .catchError((Object _) {}),
  );
});

/// Los avisos de jornada que corresponden a las preferencias (id → aviso;
/// `null` = cancelar ese id).
Map<int, RecordatorioSemanal?> recordatoriosDeJornada(
  Recordatorios r,
  List<TramoJornada> tramos, {
  Duration desfase = Duration.zero,
  String? carga,
}) {
  final inicio = tramos.isNotEmpty ? tramos.first.inicioEsperado : null;
  final pausa = r.almuerzo ? pausaEntreTramos(tramos) : null;
  final deseados = <int, RecordatorioSemanal?>{};
  for (final d in IdsNotificaciones.diasLaborables) {
    deseados[IdsNotificaciones.entrada(d)] = !r.entradaManana || inicio == null
        ? null
        : _aviso(
            momentoSemanal(
              diaSemana: d,
              hora: inicio,
              anticipacion: avisoEntradaAntes,
              desfase: desfase,
            ),
            titulo: 'Tu jornada empieza en 5 minutos',
            cuerpo:
                'Entrada ${Fmt.time(inicio)}. '
                'Recuerda registrar tu asistencia.',
            carga: carga,
          );
    deseados[IdsNotificaciones.almuerzo(d)] = pausa == null
        ? null
        : _aviso(
            momentoSemanal(diaSemana: d, hora: pausa.$1, desfase: desfase),
            titulo: 'Hora de almuerzo',
            cuerpo:
                'Almuerzo ${Fmt.timeRange(pausa.$1, pausa.$2)}. '
                'Marca tu salida y tu regreso.',
            carga: carga,
          );
  }
  return deseados;
}

RecordatorioSemanal _aviso(
  MomentoSemanal m, {
  required String titulo,
  required String cuerpo,
  required String? carga,
}) => RecordatorioSemanal(
  diaSemana: m.diaSemana,
  hora: m.hora,
  titulo: titulo,
  cuerpo: cuerpo,
  carga: carga,
);
