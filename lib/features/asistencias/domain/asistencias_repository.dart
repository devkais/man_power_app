import 'asistencia.dart';
import 'registros_periodo.dart';

/// Registros por página que se piden para reunir un periodo corto (el máximo
/// que admite el contrato).
const registrosPorPaginaCompleta = 100;

/// Registros por página del historial mensual.
const registrosPorPaginaHistorial = 30;

abstract interface class AsistenciasRepository {
  /// `GET /mis-asistencias`: resumen y jornadas del periodo.
  Future<ReporteAsistencias> obtenerReporte(PeriodoAsistencia periodo);

  /// `GET /mis-asistencias/marcaciones`: registros originales paginados.
  Future<PaginaMarcaciones> obtenerMarcaciones(
    PeriodoAsistencia periodo, {
    int page = 1,
    int limit = registrosPorPaginaHistorial,
  });

  /// Todos los registros de [periodo]: pide `limit=100` y, si el servidor
  /// anuncia más páginas, descarga las demás. Si una página adicional falla o
  /// se contradice, el resultado queda marcado como incompleto.
  Future<RegistrosPeriodo> obtenerRegistros(PeriodoAsistencia periodo);
}
