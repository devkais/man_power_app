import 'package:flutter/foundation.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/utils/business_clock.dart';
import '../domain/contexto_marcacion.dart';
import '../domain/desafio_marcacion.dart';
import '../domain/intento_marcacion.dart';
import '../domain/marcacion_repository.dart';
import '../domain/resultado_marcacion.dart';

/// [MarcacionRepository] sobre la API de ManPower.
///
/// No reintenta ni reenvía nada: eso lo decide el dominio según el error.
class ApiMarcacionRepository implements MarcacionRepository {
  ApiMarcacionRepository({
    required this._api,
    required this._alRecibirHoraServidor,
  });

  final ApiClient _api;

  /// Recibe `horaServidor` del contexto y lo que tardó la petición según el
  /// cronómetro y según la hora del teléfono: si difieren, el teléfono durmió
  /// a mitad y la hora ya no vale.
  final void Function(
    DateTime serverUtc, {
    required Duration latency,
    required Duration wallLatency,
  })
  _alRecibirHoraServidor;

  @override
  Future<ContextoMarcacion> obtenerContexto() {
    final cronometro = Stopwatch()..start();
    final pedido = BusinessClock.deviceNowUtc();
    return _enviar(() => _api.get('/movil/marcacion/contexto'), (json) {
      final contexto = ContextoMarcacion.fromJson(json);
      _alRecibirHoraServidor(
        contexto.horaServidor,
        latency: cronometro.elapsed,
        wallLatency: BusinessClock.deviceNowUtc().difference(pedido),
      );
      return contexto;
    });
  }

  @override
  Future<DesafioMarcacion> solicitarDesafio() => _enviar(
    () => _api.post('/movil/marcacion/desafio'),
    DesafioMarcacion.fromJson,
  );

  @override
  Future<ResultadoMarcacion> registrar(SolicitudMarcacion solicitud) => _enviar(
    () => _api.post('/movil/marcaciones', body: solicitud.toJson()),
    ResultadoMarcacion.fromJson,
  );

  Future<T> _enviar<T>(
    Future<dynamic> Function() peticion,
    T Function(Map<String, dynamic>) leer,
  ) async {
    try {
      final json = await peticion();
      return leer(json as Map<String, dynamic>);
    } on SessionChangedException {
      rethrow;
    } on NetworkException {
      throw const SinRespuestaConcluyente.sinRed();
    } on ApiException catch (e) {
      // Solo los nombres de los campos: los valores no se registran.
      if (e.statusCode == 400) {
        debugPrint('Marcación: 400 en ${e.fieldErrors.keys.join(', ')}');
      }
      throw ErrorMarcacion.desdeRespuesta(
        estadoHttp: e.statusCode,
        codigo: e.code,
        mensaje: e.message,
      );
    } on Object {
      // Respuesta ilegible (o cualquier fallo del transporte): no dice si el
      // servidor llegó a actuar, así que nunca es un error concluyente.
      throw const SinRespuestaConcluyente();
    }
  }
}
