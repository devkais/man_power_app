import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_day.dart';
import '../data/api_asistencias_repository.dart';
import '../domain/asistencia.dart';
import '../domain/asistencias_repository.dart';
import '../domain/jornada_en_vivo.dart';

final asistenciasRepositoryProvider = Provider<AsistenciasRepository>(
  (ref) => ApiAsistenciasRepository(ref.watch(apiClientProvider)),
);

/// Reporte de cualquier periodo. Vive mientras alguna pantalla lo use y
/// pertenece al inicio de sesión vigente (ver [sesionIdProvider]).
final reporteAsistenciasProvider = FutureProvider.autoDispose
    .family<ReporteAsistencias, PeriodoAsistencia>((ref, periodo) {
      ref.watch(sesionIdProvider);
      return ref.watch(asistenciasRepositoryProvider).obtenerReporte(periodo);
    });

/// Mes elegido en Asistencias (día 1 del mes) o `null` = mes en curso, que
/// es el predeterminado. Vuelve al mes en curso con cada sesión.
class MesAsistenciasController extends Notifier<DateTime?> {
  @override
  DateTime? build() {
    ref.watch(sesionIdProvider);
    return null;
  }

  void elegir(DateTime mes) {
    final hoy = ref.read(businessDayProvider);
    final esActual = mes.year == hoy.year && mes.month == hoy.month;
    state = esActual ? null : DateTime(mes.year, mes.month);
  }
}

final mesAsistenciasProvider =
    NotifierProvider<MesAsistenciasController, DateTime?>(
      MesAsistenciasController.new,
    );

/// Meses que se pueden consultar: el actual y los 11 anteriores, del más
/// reciente al más antiguo.
const mesesConsultables = 12;

List<DateTime> mesesDisponibles(DateTime hoy) => [
  for (var i = 0; i < mesesConsultables; i++) DateTime(hoy.year, hoy.month - i),
];

/// Periodo de la pantalla Asistencias: el mes en curso hasta hoy o, si se
/// eligió un mes anterior, ese mes completo.
final periodoMesActualProvider = Provider<PeriodoAsistencia>((ref) {
  final hoy = ref.watch(businessDayProvider);
  final mes = ref.watch(mesAsistenciasProvider);
  if (mes == null || !mes.isBefore(DateTime(hoy.year, hoy.month))) {
    return PeriodoAsistencia.mesHasta(hoy);
  }
  return PeriodoAsistencia.mesCompleto(mes);
});

/// Periodo de Inicio: últimos 14 días (incluye hoy y las recientes aunque
/// el mes recién empiece).
final periodoRecienteProvider = Provider<PeriodoAsistencia>(
  (ref) => PeriodoAsistencia.ultimosDias(ref.watch(businessDayProvider), 14),
);

@immutable
class ConsultaMarcaciones {
  const ConsultaMarcaciones(this.periodo, this.page);

  final PeriodoAsistencia periodo;
  final int page;

  @override
  bool operator ==(Object other) =>
      other is ConsultaMarcaciones &&
      other.periodo == periodo &&
      other.page == page;

  @override
  int get hashCode => Object.hash(periodo, page);
}

final marcacionesProvider = FutureProvider.autoDispose
    .family<PaginaMarcaciones, ConsultaMarcaciones>((ref, q) {
      ref.watch(sesionIdProvider);
      return ref
          .watch(asistenciasRepositoryProvider)
          .obtenerMarcaciones(q.periodo, page: q.page);
    });

/// Marcaciones de hoy (para Inicio y Perfil).
final marcacionesHoyProvider = FutureProvider.autoDispose<PaginaMarcaciones>((
  ref,
) {
  final hoy = ref.watch(businessDayProvider);
  return ref.watch(
    marcacionesProvider(ConsultaMarcaciones(PeriodoAsistencia(hoy, hoy), 1))
        .future,
  );
});

/// Jornada de hoy dentro del reporte reciente (`null` si aún no figura).
final jornadaHoyProvider = FutureProvider.autoDispose<DiaAsistencia?>((
  ref,
) async {
  final reporte = await ref.watch(
    reporteAsistenciasProvider(ref.watch(periodoRecienteProvider)).future,
  );
  return reporte.dia(ref.watch(businessDayProvider));
});

/// Marcas de hoy por posición (minuto del día; `null` = falta): de los
/// tramos calculados por la API o, mientras no existan, las marcas crudas
/// con huecos según la plantilla. `null` mientras no hay datos.
final marcasHoyProvider = Provider.autoDispose<List<int?>?>((ref) {
  final tramos = ref.watch(jornadaHoyProvider).value?.tramos ?? const [];
  if (tramos.isNotEmpty) {
    return [
      for (final t in tramos) ...[
        minutoDeHora(t.entradaRegistrada),
        minutoDeHora(t.salidaRegistrada),
      ],
    ];
  }
  final pagina = ref.watch(marcacionesHoyProvider).value;
  if (pagina == null) return null;
  final plantilla = ref.watch(tramosReferenciaProvider).value ?? const [];
  final esperadas = plantilla.isEmpty ? 2 : plantilla.length * 2;
  final marcas = [for (final m in pagina.data.reversed) minutoDelDia(m.fecha)];
  return [...marcas, for (var i = marcas.length; i < esperadas; i++) null];
});

/// Vuelve a pedir las consultas de asistencia en uso. Como son autoDispose,
/// solo existen (y se recargan) las que alguna pantalla está mostrando.
final refrescarAsistenciasProvider = Provider<void Function()>(
  (ref) => () {
    ref.read(businessDayProvider.notifier).check();
    ref.invalidate(reporteAsistenciasProvider);
    ref.invalidate(marcacionesProvider);
  },
);

/// Tramos de referencia del horario: los de hoy o, si la API aún no los
/// calculó, los del último día que los tenga (sirven para el almuerzo, las
/// marcas esperadas y los recordatorios).
final tramosReferenciaProvider = FutureProvider.autoDispose<List<TramoJornada>>(
  (ref) async {
    final reporte = await ref.watch(
      reporteAsistenciasProvider(ref.watch(periodoRecienteProvider)).future,
    );
    for (final d in reporte.diasRecientes) {
      if (d.tramos.isNotEmpty) return d.tramos;
    }
    return const [];
  },
);
