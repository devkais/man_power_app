import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'geocerca.dart';
import 'ubicacion_marcacion.dart';

/// Lo que la app muestra antes de enviar. Solo orienta: decide el servidor.
enum DecisionGeocerca { permitir, advertir, bloquear }

/// Holgura para el redondeo de los `double` en los bordes (1 micrómetro).
const _tolerancia = 1e-6;

/// Distancia Haversine en metros (radio terrestre 6 371 000 m).
double distanciaMetros(double lat1, double lon1, double lat2, double lon2) {
  double rad(double g) => g * math.pi / 180;
  final dLat = math.sin(rad(lat2 - lat1) / 2);
  final dLon = math.sin(rad(lon2 - lon1) / 2);
  final a =
      dLat * dLat + math.cos(rad(lat1)) * math.cos(rad(lat2)) * dLon * dLon;
  return 2 * 6371000 * math.asin(math.min(1, math.sqrt(a)));
}

/// Reglas de la pantalla del contrato:
/// * `distancia − precisión > radio` (seguro fuera) → bloquear;
/// * precisión peor que la máxima, o distancia entre el radio y
///   radio + precisión → advertir (la marca puede quedar en revisión);
/// * en otro caso → permitir.
DecisionGeocerca decidirGeocerca({
  required double distancia,
  required double precision,
  required double radio,
  required double precisionMaxima,
}) {
  if (distancia - precision > radio + _tolerancia) {
    return DecisionGeocerca.bloquear;
  }
  if (precision > precisionMaxima + _tolerancia ||
      distancia > radio + _tolerancia) {
    return DecisionGeocerca.advertir;
  }
  return DecisionGeocerca.permitir;
}

@immutable
class EvaluacionGeocerca {
  const EvaluacionGeocerca({
    required this.geocerca,
    required this.distancia,
    required this.decision,
  });

  /// La sucursal más cercana.
  final Geocerca geocerca;
  final double distancia;
  final DecisionGeocerca decision;
}

/// Evalúa [ubicacion] contra la sucursal **más cercana**: es lo que hace el
/// servidor, aunque otra más lejana tenga un radio que alcance al empleado.
/// `null` = no hay dónde marcar. La posición no debe tener `defectos`.
EvaluacionGeocerca? evaluarGeocercas(
  List<Geocerca> geocercas,
  UbicacionMarcacion ubicacion,
) {
  Geocerca? cercana;
  var menor = double.infinity;
  for (final g in geocercas.where((g) => g.valida)) {
    final d = distanciaMetros(
      ubicacion.latitud,
      ubicacion.longitud,
      g.latitud,
      g.longitud,
    );
    if (d < menor) {
      cercana = g;
      menor = d;
    }
  }
  if (cercana == null) return null;
  return EvaluacionGeocerca(
    geocerca: cercana,
    distancia: menor,
    decision: decidirGeocerca(
      distancia: menor,
      precision: ubicacion.precisionMetros,
      radio: cercana.radioMetros,
      precisionMaxima: cercana.precisionMaximaMetros,
    ),
  );
}
