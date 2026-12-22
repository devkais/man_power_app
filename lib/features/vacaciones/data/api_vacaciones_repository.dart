import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/vacaciones.dart';
import '../domain/vacaciones_repository.dart';

class ApiVacacionesRepository implements VacacionesRepository {
  const ApiVacacionesRepository(this._api);

  final ApiClient _api;

  static SolicitudVacaciones _solicitud(dynamic json) =>
      SolicitudVacaciones.fromJson(json as Map<String, dynamic>);

  /// Hace la petición y lee la respuesta. Lo que no se entiende (no es JSON,
  /// viene vacía o con otra forma) sale como [RespuestaIlegible].
  static Future<T> _pedir<T>(
    Future<dynamic> Function() peticion,
    T Function(dynamic json) leer,
  ) async {
    final dynamic json;
    try {
      json = await peticion();
    } on UnreadableResponseException {
      throw const RespuestaIlegible();
    }
    try {
      return leer(json);
    } on Object {
      // `leer` solo interpreta la respuesta: cualquier fallo es de su forma.
      throw const RespuestaIlegible();
    }
  }

  /// Clasifica una escritura: 4xx es una respuesta concluyente (no se guardó);
  /// el resto de fallos no dice si el servidor llegó a guardarla. Un 2xx solo
  /// la confirma con un estado conocido, sus días y lo que exija
  /// [corresponde] a lo pedido.
  static Future<SolicitudVacaciones> _escribir(
    Future<dynamic> Function() peticion, {
    bool Function(SolicitudVacaciones s)? corresponde,
  }) async {
    try {
      final s = await _pedir(peticion, _solicitud);
      final confirma =
          s.estado != EstadoSolicitud.desconocido &&
          s.dias.isNotEmpty &&
          (corresponde?.call(s) ?? true);
      return confirma ? s : throw const EscrituraSinConfirmar();
    } on NetworkException {
      throw const EscrituraSinConfirmar();
    } on RespuestaIlegible {
      throw const EscrituraSinConfirmar();
    } on ApiException catch (e) {
      // Un 408 (p. ej. de un proxy) tampoco lo aclara.
      if (e.statusCode >= 500 || e.statusCode == 408) {
        throw const EscrituraSinConfirmar();
      }
      rethrow;
    }
  }

  static Map<String, dynamic> _body(List<DiaSolicitud> dias, String? motivo) {
    final m = motivo?.trim();
    return {
      'dias': [for (final d in dias) d.toJson()],
      if (m != null && m.isNotEmpty) 'motivo': m,
    };
  }

  @override
  Future<CuentaVacaciones?> obtenerCuenta() async {
    try {
      return await _pedir(
        () => _api.get('/vacaciones/mi-cuenta'),
        (json) => CuentaVacaciones.fromJson(json as Map<String, dynamic>),
      );
    } on ApiException catch (e) {
      if (e.isNotFound) return null;
      rethrow;
    }
  }

  @override
  Future<List<SolicitudVacaciones>> obtenerSolicitudes() => _pedir(
    () => _api.get('/vacaciones/mis-solicitudes'),
    (json) => (json as List<dynamic>).map(_solicitud).toList(),
  );

  @override
  Future<SolicitudVacaciones> solicitarVacaciones({
    required List<DiaSolicitud> dias,
    String? motivo,
  }) => _escribir(
    () => _api.post('/vacaciones/solicitudes', body: _body(dias, motivo)),
  );

  @override
  Future<SolicitudVacaciones> editarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    String? motivo,
  }) => _escribir(
    () => _api.patch(
      '/vacaciones/mis-solicitudes/$id',
      body: _body(dias, motivo),
    ),
    corresponde: (s) => s.id == id,
  );

  @override
  Future<SolicitudVacaciones> anularSolicitud(
    int id, {
    required String motivo,
  }) => _escribir(
    () => _api.post(
      '/vacaciones/mis-solicitudes/$id/anular',
      body: {'motivo': motivo.trim()},
    ),
    corresponde: (s) => s.id == id && s.estado == EstadoSolicitud.anulada,
  );

  @override
  Future<SolicitudVacaciones> reprogramarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    required String motivo,
  }) => _escribir(
    () => _api.post(
      '/vacaciones/mis-solicitudes/$id/reprogramar',
      body: _body(dias, motivo),
    ),
    corresponde: (s) => s.id != id && s.reprogramadaDesdeId == id,
  );
}
