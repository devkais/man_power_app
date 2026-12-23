import 'package:flutter/foundation.dart';

import '../../../core/utils/momento_telefono.dart';

export '../../../core/utils/momento_telefono.dart' show MomentoTelefono;

/// Motivos por los que una posición no sirve para marcar.
enum ProblemaUbicacion { coordenadasInvalidas, precisionInvalida, antigua }

/// Antigüedad máxima de la posición al usarla. Es una decisión del cliente (el
/// contrato solo pide una posición «fresca»); no es un valor del servidor.
const antiguedadMaximaUbicacion = Duration(seconds: 30);

/// Posición leída del sistema operativo para una marca.
@immutable
class UbicacionMarcacion {
  const UbicacionMarcacion({
    required this.latitud,
    required this.longitud,
    required this.precisionMetros,
    required this.recibidaEn,
    required this.edadAlRecibir,
    required this.simulada,
  });

  final double latitud;
  final double longitud;

  /// Android `Location.accuracy`, iOS `horizontalAccuracy`. Si el sistema no
  /// la informa debe llegar negativa: Android devuelve `0` cuando falta
  /// (`hasAccuracy() == false`) y no puede pasar por una precisión perfecta.
  final double precisionMetros;

  /// Cuándo la entregó el sistema a la app. No basta para saber si es
  /// reciente: el sistema puede entregar una guardada en caché.
  final MomentoTelefono recibidaEn;

  /// Cuánto hacía que se había calculado al recibirla, medido por el sistema
  /// con **un solo reloj**: Android `elapsedRealtimeNanos` (ahora − lectura);
  /// iOS `Date()` − `CLLocation.timestamp`. Nunca la hora del GPS contra la
  /// del teléfono: con el teléfono desfasado todas parecerían antiguas.
  final Duration edadAlRecibir;

  /// `ubicacionSimulada`, tal como lo informa el sistema (nunca un valor fijo).
  final bool simulada;

  /// Antigüedad en [ahora]: la que traía más el tiempo en la app.
  Duration edad(MomentoTelefono ahora) =>
      edadAlRecibir.abs() + recibidaEn.tiempoHasta(ahora);

  /// Datos imposibles, sin mirar la antigüedad.
  List<ProblemaUbicacion> get defectos => [
    if (!latitud.isFinite ||
        latitud.abs() > 90 ||
        !longitud.isFinite ||
        longitud.abs() > 180)
      ProblemaUbicacion.coordenadasInvalidas,
    // El contrato admite entre 0 y 100000 m.
    if (!precisionMetros.isFinite ||
        precisionMetros < 0 ||
        precisionMetros > 100000)
      ProblemaUbicacion.precisionInvalida,
  ];

  /// Todo lo que impide usar la posición en [ahora].
  List<ProblemaUbicacion> problemas(MomentoTelefono ahora) => [
    ...defectos,
    if (edad(ahora) > antiguedadMaximaUbicacion) ProblemaUbicacion.antigua,
  ];
}
