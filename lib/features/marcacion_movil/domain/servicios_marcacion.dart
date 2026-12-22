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

abstract interface class ServicioIntegridad {
  /// Al abrir la pantalla (Android prepara Play Integrity). Se puede repetir y
  /// no falla si la integridad no está disponible.
  Future<void> preparar();

  /// `tokenIntegridad` de la cadena firmada, distinto en cada llamada; `null`
  /// si no está disponible (la marca quedará en revisión).
  Future<String?> token(String cadenaFirmada);
}

enum ResultadoBiometria {
  verificada,

  /// El empleado canceló, no se le reconoció o el sensor quedó bloqueado por
  /// fallos: no se marca.
  cancelada,

  /// El teléfono no tiene huella ni rostro que pedir. Se marca declarando
  /// `NINGUNA`: el servidor la deja en revisión (`BIOMETRIA_FALTANTE`).
  noDisponible,

  /// Hay sensor, pero ahora está ocupado: no se marca y se puede reintentar.
  temporalmenteIndisponible,
}

abstract interface class ServicioBiometria {
  /// Lanza si la verificación no funciona en esta instalación: es un fallo
  /// técnico, no un teléfono sin sensor, y detiene la marca.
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

  static final _cronometro = Stopwatch()..start();

  @override
  MomentoTelefono momento() => MomentoTelefono(
    utc: BusinessClock.deviceNowUtc(),
    monotonico: _cronometro.elapsed,
  );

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
