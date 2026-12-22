import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/network_providers.dart';
import '../../../core/utils/business_day.dart';
import '../data/api_asistencias_repository.dart';
import '../domain/asistencia.dart';
import '../domain/asistencias_repository.dart';
import '../domain/jornada_en_vivo.dart';
import '../domain/registros_periodo.dart';
import 'frescura_providers.dart';

final asistenciasRepositoryProvider = Provider<AsistenciasRepository>(
  (ref) => ApiAsistenciasRepository(ref.watch(apiClientProvider)),
);

/// Identidad de cada consulta en [FrescuraConsultas].
Object claveReporte(PeriodoAsistencia p) => ('reporte', p);
Object claveRegistros(PeriodoAsistencia p) => ('registros', p);
Object claveMarcaciones(ConsultaMarcaciones q) => ('marcaciones', q);

/// Reporte de cualquier periodo. Vive mientras alguna pantalla lo use y
/// pertenece al inicio de sesión vigente (ver [sesionIdProvider]).
final reporteAsistenciasProvider = FutureProvider.autoDispose
    .family<ReporteAsistencias, PeriodoAsistencia>((ref, periodo) {
      ref.watch(sesionIdProvider);
      final repo = ref.watch(asistenciasRepositoryProvider);
      return ref
          .watch(frescuraConsultasProvider)
          .consultar(claveReporte(periodo), () => repo.obtenerReporte(periodo));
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
  (ref) => _periodoReciente(ref.watch(businessDayProvider)),
);

PeriodoAsistencia periodoDelDia(DateTime dia) => PeriodoAsistencia(dia, dia);

PeriodoAsistencia _periodoReciente(DateTime hoy) =>
    PeriodoAsistencia.ultimosDias(hoy, 14);

/// Una página del historial. El `limit` forma parte de su identidad: la misma
/// página con otro límite es otra consulta.
@immutable
class ConsultaMarcaciones {
  const ConsultaMarcaciones(
    this.periodo,
    this.page, {
    this.limit = registrosPorPaginaHistorial,
  });

  final PeriodoAsistencia periodo;
  final int page;
  final int limit;

  @override
  bool operator ==(Object other) =>
      other is ConsultaMarcaciones &&
      other.periodo == periodo &&
      other.page == page &&
      other.limit == limit;

  @override
  int get hashCode => Object.hash(periodo, page, limit);
}

/// Una página del historial (pestaña Marcaciones de Asistencias).
final marcacionesProvider = FutureProvider.autoDispose
    .family<PaginaMarcaciones, ConsultaMarcaciones>((ref, q) {
      ref.watch(sesionIdProvider);
      final repo = ref.watch(asistenciasRepositoryProvider);
      return ref
          .watch(frescuraConsultasProvider)
          .consultar(
            claveMarcaciones(q),
            () => repo.obtenerMarcaciones(
              q.periodo,
              page: q.page,
              limit: q.limit,
            ),
          );
    });

/// Todos los registros de un periodo corto (un día, una semana), con las
/// páginas adicionales ya descargadas y comprobadas. Es la consulta que
/// usan la jornada de hoy y la comprobación de marcaciones inciertas.
final registrosPeriodoProvider = FutureProvider.autoDispose
    .family<RegistrosPeriodo, PeriodoAsistencia>((ref, periodo) {
      ref.watch(sesionIdProvider);
      final repo = ref.watch(asistenciasRepositoryProvider);
      return ref
          .watch(frescuraConsultasProvider)
          .consultar(
            claveRegistros(periodo),
            () => repo.obtenerRegistros(periodo),
          );
    });

/// Registros de hoy (todas las páginas), para Inicio, el detalle de la
/// jornada y Perfil.
///
/// Riverpod conserva el valor anterior de un provider mientras recarga o si
/// falla. Por eso lo «de hoy» se lee de una consulta propia de cada día: una
/// recarga fallida conserva lo de hoy, y al cambiar el día se empieza de cero.
final registrosHoyProvider = Provider.autoDispose<AsyncValue<RegistrosPeriodo>>(
  (ref) {
    final hoy = ref.watch(businessDayProvider);
    return ref.watch(registrosPeriodoProvider(periodoDelDia(hoy)));
  },
);

/// Jornada de un día dentro de su reporte reciente (`null` si aún no figura).
final jornadaDelDiaProvider = FutureProvider.autoDispose
    .family<DiaAsistencia?, DateTime>((ref, dia) async {
      final reporte = await ref.watch(
        reporteAsistenciasProvider(_periodoReciente(dia)).future,
      );
      return reporte.dia(dia);
    });

/// Jornada de hoy; nunca la de otro día (ver [registrosHoyProvider]).
final jornadaHoyProvider = Provider.autoDispose<AsyncValue<DiaAsistencia?>>(
  (ref) => ref.watch(jornadaDelDiaProvider(ref.watch(businessDayProvider))),
);

/// La jornada de hoy interpretada una sola vez: tramos oficiales de ManPower
/// o, si aún no hay, estimación con las marcas candidatas. `null` mientras
/// no hay datos. Inicio, el detalle y Perfil leen este resultado.
final jornadaEnVivoProvider = Provider.autoDispose<JornadaEnVivo?>((ref) {
  final hoy = ref.watch(businessDayProvider);
  final jornada = ref.watch(jornadaHoyProvider);
  final registros = ref.watch(registrosHoyProvider);
  if (jornada.isLoading && !jornada.hasValue) return null;
  final dia = jornada.value;
  // Sin el reporte no se sabe si hay tramos oficiales: no se estima.
  if (jornada.hasError && !jornada.hasValue) {
    return JornadaEnVivo(
      origen: OrigenJornada.insuficiente,
      marcasEnRevision:
          registros.value?.delDia(hoy).where((m) => m.enRevision).length ?? 0,
    );
  }
  final hayOficial = JornadaEnVivo.tieneTramosOficiales(dia);
  if (!hayOficial && registros.isLoading && !registros.hasValue) return null;
  final plantilla = ref.watch(tramosReferenciaProvider).value ?? const [];
  final datos = registros.value;
  return JornadaEnVivo.calcular(
    dia: dia,
    registrosDeHoy: datos?.delDia(hoy),
    registrosCompletos: datos?.completo ?? false,
    posiciones: plantilla.isEmpty ? 2 : plantilla.length * 2,
  );
});

/// Vuelve a pedir las consultas de asistencia en uso. Como son autoDispose,
/// solo existen (y se recargan) las que alguna pantalla está mostrando.
///
/// Si al revisar resulta que cambió el día, las consultas que dependen de él
/// pasan solas al periodo nuevo: aquí solo se recarga el mes anterior elegido
/// (invalidarlas todas volvería a pedir los periodos de ayer).
final refrescarAsistenciasProvider = Provider<void Function()>(
  (ref) => () {
    final dia = ref.read(businessDayProvider);
    ref.read(businessDayProvider.notifier).check();
    if (ref.read(businessDayProvider) != dia) {
      if (ref.read(mesAsistenciasProvider) != null) {
        ref.invalidate(
          reporteAsistenciasProvider(ref.read(periodoMesActualProvider)),
        );
        ref.invalidate(marcacionesProvider);
      }
      return;
    }
    ref.invalidate(reporteAsistenciasProvider);
    ref.invalidate(marcacionesProvider);
    ref.invalidate(registrosPeriodoProvider);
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
