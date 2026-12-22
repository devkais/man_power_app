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
  Future<ReporteAsistencias> obtenerReporte(PeriodoAsistencia periodo) =>
      _pedir(
        () => _api.get('/mis-asistencias', query: periodo.toQuery()),
        ReporteAsistencias.fromJson,
      );

  @override
  Future<PaginaMarcaciones> obtenerMarcaciones(
    PeriodoAsistencia periodo, {
    int page = 1,
    int limit = registrosPorPaginaHistorial,
  }) => _pedir(
    () => _api.get(
      '/mis-asistencias/marcaciones',
      query: {...periodo.toQuery(), 'page': '$page', 'limit': '$limit'},
    ),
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
    Duration? esperaPedida;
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
        if (e is ApiException) {
          if (e.isUnauthorized) rethrow;
          if (e.statusCode == 429) {
            esperaPedida = e.retryAfter ?? esperaSinIndicar;
          }
        }
        // Sin red, con error del servidor o ilegible: falta esa página y el
        // resultado queda incompleto.
        break;
      }
    }
    return RegistrosPeriodo.consolidar(
      periodo,
      paginas,
      paginasAnunciadas: anunciadas,
      esperaPedida: esperaPedida,
    );
  }

  /// Pide y convierte. Una respuesta que no es JSON o que no tiene la forma
  /// esperada es un error controlado; los demás errores de la petición salen
  /// intactos.
  static Future<T> _pedir<T>(
    Future<dynamic> Function() peticion,
    T Function(Map<String, dynamic>) leer,
  ) async {
    const ilegible = AppException('No pudimos cargar tus asistencias.');
    final dynamic json;
    try {
      json = await peticion();
    } on UnreadableResponseException {
      throw ilegible;
    }
    try {
      return leer(json as Map<String, dynamic>);
    } on Object {
      // `leer` solo interpreta la respuesta: cualquier fallo es de su forma.
      throw ilegible;
    }
  }
}
