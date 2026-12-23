import '../../../core/utils/business_clock.dart';
import '../../asistencias/public/domain.dart'
    show PeriodoAsistencia, RegistrosPeriodo;
import 'resultado_marcacion.dart';
import 'ubicacion_marcacion.dart';

/// Capacidades del teléfono que necesita la marcación. Las implementa `data/`.

/// Identidad del celular y su llave ECDSA P-256.
abstract interface class ServicioFirma {
  Future<String> installationId();

  /// Firma la cadena en UTF-8 y devuelve la firma DER en base64 estándar.
  Future<String> firmar(String cadena);
}

/// Solo con [verificada] se marca.
enum ResultadoBiometria {
  verificada,
  cancelada,
  noReconocida,

  /// Sin sensor, sin huella ni rostro registrados o sin permiso para usarlos.
  noDisponible,

  /// El sensor está en uso: se puede reintentar enseguida.
  ocupada,

  /// Demasiados fallos: hay que desbloquear antes el celular.
  bloqueada,
}

abstract interface class ServicioBiometria {
  /// Pide la huella o el rostro, nunca el PIN. Lanza [FalloBiometria] si la
  /// verificación no se pudo iniciar.
  Future<ResultadoBiometria> verificar();
}

/// Solo [pedirPermiso] puede mostrar un diálogo del sistema: así la app siempre
/// explica antes para qué lo pide. Las lecturas nunca preguntan: sin permiso,
/// con el GPS apagado o sin señal fallan con `UbicacionNoDisponible` y su causa.
abstract interface class ServicioUbicacion {
  /// Lo que impide leer la posición ahora, **sin preguntar nada**; `null` si se
  /// puede. [CausaUbicacion.permisoDenegado] = se puede pedir: nunca se pidió,
  /// se negó, se revocó o caducó «solo esta vez». Android no distingue ahí un
  /// permiso bloqueado: lo dice [pedirPermiso].
  Future<CausaUbicacion?> estadoPermiso();

  /// Muestra el diálogo del sistema si falta el permiso (o la precisión) y
  /// devuelve el estado que queda. Solo tras una acción del empleado.
  Future<CausaUbicacion?> pedirPermiso();

  /// Posiciones precisas mientras alguien escuche: el GPS se enciende al
  /// suscribirse y **se apaga al cancelar** la suscripción (al salir de la
  /// pantalla o pasar a segundo plano).
  Stream<UbicacionMarcacion> observar();

  /// Una posición nueva, no la guardada en caché. Espera unos segundos a que
  /// mejore la precisión y siempre termina (tiene su propio límite de tiempo).
  Future<UbicacionMarcacion> obtenerPosicion();
}

abstract interface class RelojMarcacion {
  /// Relojes del teléfono, sin corregir.
  MomentoTelefono momento();

  /// Hora del servidor (o la del teléfono si no está [sincronizado]).
  DateTime servidorUtc();

  bool get sincronizado;
}

/// El reloj de la app ([BusinessClock]).
class RelojDeNegocio implements RelojMarcacion {
  const RelojDeNegocio();

  @override
  MomentoTelefono momento() => MomentoTelefono.actual();

  @override
  DateTime servidorUtc() => BusinessClock.nowUtc();

  @override
  bool get sincronizado => BusinessClock.synchronized;
}

/// Registros de un periodo, para comprobar un envío sin respuesta. Deben
/// pedirse de nuevo al servidor: unos guardados no tendrían la marca.
typedef ConsultarRegistros = Future<RegistrosPeriodo> Function(
  PeriodoAsistencia periodo,
);

/// Identificador de la sesión vigente (no el token); `null` sin sesión.
typedef SesionActual = Object? Function();
