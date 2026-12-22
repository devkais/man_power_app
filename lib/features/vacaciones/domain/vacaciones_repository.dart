import '../../../core/errors/app_exception.dart';
import 'vacaciones.dart';

/// La escritura salió pero no hay respuesta concluyente (sin red, 408, 5xx o
/// una respuesta que no se entiende o no corresponde a lo pedido): **pudo
/// guardarse**. Antes de volver a enviarla se comprueba en el historial.
class EscrituraSinConfirmar extends AppException {
  const EscrituraSinConfirmar()
    : super('No sabemos si se guardó. Revisa tu historial.');
}

/// El servidor respondió a una consulta con algo que no tiene la forma del
/// contrato (o no es JSON).
class RespuestaIlegible extends AppException {
  const RespuestaIlegible() : super('No pudimos cargar tus vacaciones.');
}

/// Las escrituras lanzan [EscrituraSinConfirmar] si no se sabe si se
/// guardaron (también si la respuesta no trae un estado conocido y los días, o
/// habla de otra solicitud); un rechazo del servidor llega como `ApiException`
/// con su mensaje. Las consultas que no se entienden lanzan [RespuestaIlegible].
abstract interface class VacacionesRepository {
  /// `GET /vacaciones/mi-cuenta`. Devuelve `null` si el empleado no tiene
  /// una cuenta activa (404), que no es lo mismo que saldo cero.
  Future<CuentaVacaciones?> obtenerCuenta();

  /// `GET /vacaciones/mis-solicitudes` (ID descendente).
  Future<List<SolicitudVacaciones>> obtenerSolicitudes();

  /// `POST /vacaciones/solicitudes`. Se crea en PENDIENTE.
  Future<SolicitudVacaciones> solicitarVacaciones({
    required List<DiaSolicitud> dias,
    String? motivo,
  });

  /// `PATCH /vacaciones/mis-solicitudes/:id`: reemplaza días y motivo.
  Future<SolicitudVacaciones> editarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    String? motivo,
  });

  /// `POST /vacaciones/mis-solicitudes/:id/anular`. Una respuesta que no diga
  /// ANULADA tampoco es concluyente ([EscrituraSinConfirmar]).
  Future<SolicitudVacaciones> anularSolicitud(int id, {required String motivo});

  /// `POST /vacaciones/mis-solicitudes/:id/reprogramar`: devuelve la NUEVA
  /// solicitud; la original pasa a REPROGRAMADA.
  Future<SolicitudVacaciones> reprogramarSolicitud(
    int id, {
    required List<DiaSolicitud> dias,
    required String motivo,
  });
}
