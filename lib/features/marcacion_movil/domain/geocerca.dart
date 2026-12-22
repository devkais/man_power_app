import 'package:flutter/foundation.dart';

/// Sucursal donde se puede marcar (`contexto.geocercas[]`). Radio y precisión
/// máxima los configura RRHH por sucursal: nunca se asumen en la app.
@immutable
class Geocerca {
  const Geocerca({
    required this.nombre,
    required this.latitud,
    required this.longitud,
    required this.radioMetros,
    required this.precisionMaximaMetros,
    this.sucursalId,
  });

  /// `null` si le falta un dato para evaluarla: una sucursal mal configurada
  /// no impide marcar en las demás.
  static Geocerca? fromJsonOrNull(Map<String, dynamic> j) {
    if (j case {
      'latitud': final num latitud,
      'longitud': final num longitud,
      'radioMetros': final num radio,
      'precisionMaximaMetros': final num precisionMaxima,
    }) {
      final id = j['sucursalId'];
      final geocerca = Geocerca(
        sucursalId: id is num ? id.toInt() : null,
        nombre: '${j['nombre'] ?? 'la sucursal'}',
        latitud: latitud.toDouble(),
        longitud: longitud.toDouble(),
        radioMetros: radio.toDouble(),
        precisionMaximaMetros: precisionMaxima.toDouble(),
      );
      return geocerca.valida ? geocerca : null;
    }
    return null;
  }

  final int? sucursalId;
  final String nombre;
  final double latitud;
  final double longitud;
  final double radioMetros;
  final double precisionMaximaMetros;

  /// Se puede evaluar. Un radio de 0 es válido: se aplica como el servidor.
  bool get valida =>
      latitud.isFinite &&
      latitud.abs() <= 90 &&
      longitud.isFinite &&
      longitud.abs() <= 180 &&
      radioMetros.isFinite &&
      radioMetros >= 0 &&
      precisionMaximaMetros.isFinite &&
      precisionMaximaMetros >= 0;
}
