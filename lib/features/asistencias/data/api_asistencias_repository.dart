import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/asistencia.dart';
import '../domain/asistencias_repository.dart';
import '../domain/registros_periodo.dart';

class ApiAsistenciasRepository implements AsistenciasRepository {
  const ApiAsistenciasRepository(this._api);

  final ApiClient _api;

  /// Tope de páginas por periodo (62 días máximo): protege de un servidor
  /// que anuncie un número absurdo.
  static const _maxPaginas = 50;

  @override
  Future<ReporteAsistencias> obtenerReporte(PeriodoAsistencia periodo) async =>
      _leer(
        await _api.get('/mis-asistencias', query: periodo.toQuery())
            as Map<String, dynamic>,
        ReporteAsistencias.fromJson,
      );

  @override
  Future<PaginaMarcaciones> obtenerMarcaciones(
    PeriodoAsistencia periodo, {
    int page = 1,
    int limit = registrosPorPaginaHistorial,
  }) async => _leer(
    await _api.get(
      '/mis-asistencias/marcaciones',
      query: {...periodo.toQuery(), 'page': '$page', 'limit': '$limit'},
    ) as Map<String, dynamic>,
    PaginaMarcaciones.fromJson,
  );

  @override
  Future<RegistrosPeriodo> obtenerRegistros(PeriodoAsistencia periodo) async {
    final primera = await obtenerMarcaciones(
      periodo,
      limit: registrosPorPaginaCompleta,
    );
    final paginas = [primera];
    final anunciadas = primera.totalPages;
    for (var n = 2; n <= anunciadas && n <= _maxPaginas; n++) {
      try {
        paginas.add(
          await obtenerMarcaciones(
            periodo,
            page: n,
            limit: registrosPorPaginaCompleta,
          ),
        );
      } on SessionChangedException {
        rethrow;
      } on AppException catch (e) {
        if (e is ApiException && e.isUnauthorized) rethrow;
        // Sin red, con error del servidor o ilegible: falta esa página y el
        // resultado queda incompleto.
        break;
      }
    }
    return RegistrosPeriodo.consolidar(
      periodo,
      paginas,
      paginasAnunciadas: anunciadas,
    );
  }

  /// Un formato inesperado en la respuesta (p. ej. una hora ilegible) es un
  /// error controlado, no una excepción de programación.
  T _leer<T>(Map<String, dynamic> json, T Function(Map<String, dynamic>) f) {
    try {
      return f(json);
    } on FormatException {
      throw const AppException(
        'ManPower envió datos de asistencia con un formato que la app no '
        'entiende. Intenta de nuevo más tarde.',
      );
    }
  }
}
