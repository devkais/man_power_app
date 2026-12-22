import 'package:flutter/material.dart';

import '../../../../core/widgets/widgets.dart';
import '../../../../shared/domain/tono_estado.dart';
import '../../../../shared/presentation/tono_estado_style.dart';
import '../../domain/evaluacion_geocerca.dart';
import '../marcacion_state.dart';

/// Fila con la sucursal más cercana: distancia, radio y si se puede marcar allí.
class TarjetaSucursal extends StatelessWidget {
  const TarjetaSucursal({super.key, required this.ubicacion});

  final UbicacionLista ubicacion;

  @override
  Widget build(BuildContext context) {
    final evaluacion = ubicacion.evaluacion;
    final geocerca = evaluacion.geocerca;
    final (tono, icono, estado) = switch (evaluacion.decision) {
      DecisionGeocerca.permitir => (
        TonoEstado.positivo,
        Icons.check_circle_rounded,
        'Dentro del área',
      ),
      DecisionGeocerca.advertir => (
        TonoEstado.advertencia,
        Icons.error_outline_rounded,
        ubicacion.precisionBaja
            ? 'Precisión insuficiente'
            : 'En el límite del área',
      ),
      DecisionGeocerca.bloquear => (
        TonoEstado.negativo,
        Icons.wrong_location_outlined,
        'Fuera del área',
      ),
    };
    return GroupedTile(
      icon: Icons.storefront_outlined,
      title: geocerca.nombre,
      subtitle:
          'A ${evaluacion.distancia.round()} m · '
          'Radio ${geocerca.radioMetros.round()} m',
      // Solo se anuncia el cambio de estado, no cada distancia nueva.
      trailing: Semantics(
        container: true,
        liveRegion: true,
        label: estado,
        child: Icon(icono, color: tono.color(context)),
      ),
    );
  }
}
