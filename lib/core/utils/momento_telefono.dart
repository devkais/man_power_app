import 'package:flutter/foundation.dart';

import 'business_clock.dart';

/// Un mismo momento leído en los dos relojes del teléfono.
///
/// Ninguno basta por separado: el de pared salta si el usuario cambia la hora
/// y el monotónico puede detenerse mientras el teléfono duerme.
@immutable
class MomentoTelefono {
  const MomentoTelefono({required this.utc, required this.monotonico});

  /// Ahora, sin la corrección del servidor.
  MomentoTelefono.actual()
    : utc = BusinessClock.deviceNowUtc(),
      monotonico = _cronometro.elapsed;

  static final _cronometro = Stopwatch()..start();

  /// Hora real del teléfono, sin corregir.
  final DateTime utc;

  /// Lectura de un cronómetro que nunca retrocede.
  final Duration monotonico;

  /// Tiempo hasta [posterior] según el reloj que más avanzó: ante un cambio de
  /// hora o una suspensión sobreestima, nunca se queda corto.
  Duration tiempoHasta(MomentoTelefono posterior) {
    final pared = posterior.utc.difference(utc).abs();
    final crono = posterior.monotonico - monotonico;
    return pared > crono ? pared : crono;
  }

  /// La hora del teléfono se atrasó entre este momento y [posterior]: el
  /// cronómetro nunca avanza más que la hora real, salvo ajustes menores.
  bool horaAtrasadaHasta(MomentoTelefono posterior) =>
      posterior.utc.difference(utc) + const Duration(minutes: 1) <
      posterior.monotonico - monotonico;
}
