import 'contexto_marcacion.dart';
import 'desafio_marcacion.dart';
import 'intento_marcacion.dart';
import 'resultado_marcacion.dart';

/// Endpoints de la marcación desde el celular. Los fallos se lanzan como
/// [ErrorMarcacion] (ver `ErrorMarcacion.desdeRespuesta`).
abstract interface class MarcacionRepository {
  /// `GET /movil/marcacion/contexto`.
  Future<ContextoMarcacion> obtenerContexto();

  /// `POST /movil/marcacion/desafio`.
  Future<DesafioMarcacion> solicitarDesafio();

  /// `POST /movil/marcaciones`. Sin respuesta concluyente lanza
  /// [SinRespuestaConcluyente]: nunca reenvía por su cuenta.
  Future<ResultadoMarcacion> registrar(SolicitudMarcacion solicitud);
}
