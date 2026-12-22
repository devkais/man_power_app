import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/domain/tono_estado.dart';
import '../../../../shared/presentation/tono_estado_style.dart';
import '../../domain/evaluacion_geocerca.dart';
import '../../domain/resultado_marcacion.dart';
import '../marcacion_state.dart';

/// La sucursal más cercana: distancia, radio y si se puede marcar allí.
class TarjetaSucursal extends StatelessWidget {
  const TarjetaSucursal({super.key, required this.ubicacion});

  final UbicacionLista ubicacion;

  @override
  Widget build(BuildContext context) {
    final evaluacion = ubicacion.evaluacion;
    final geocerca = evaluacion.geocerca;
    final (tono, icono, estado, detalle) = switch (evaluacion.decision) {
      DecisionGeocerca.permitir => (
        TonoEstado.positivo,
        Icons.check_circle_outline_rounded,
        'Dentro del área',
        null,
      ),
      DecisionGeocerca.advertir => (
        TonoEstado.advertencia,
        Icons.error_outline_rounded,
        ubicacion.precisionBaja
            ? 'Precisión insuficiente'
            : 'En el límite del área',
        'Señal GPS débil, tu marca puede quedar en revisión.',
      ),
      DecisionGeocerca.bloquear => (
        TonoEstado.negativo,
        Icons.wrong_location_outlined,
        'Fuera del área',
        FueraDeRadio(evaluacion).message,
      ),
    };
    final secundario = context.text.bodyMedium?.copyWith(
      color: context.colors.onSurfaceVariant,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(geocerca.nombre, style: context.text.titleMedium),
        if (evaluacion.decision != DecisionGeocerca.bloquear)
          Text(
            'Estás a ${evaluacion.distancia.round()} metros',
            style: context.text.bodyLarge,
          ),
        Text(
          'Radio permitido de ${geocerca.radioMetros.round()} metros · '
          'precisión de ${ubicacion.posicion.precisionMetros.round()} m',
          style: secundario,
        ),
        const SizedBox(height: AppSpacing.sm),
        Semantics(
          liveRegion: true,
          child: StatusLabel(
            label: estado,
            icon: icono,
            color: tono.color(context),
          ),
        ),
        if (detalle != null) Text(detalle, style: secundario),
        if (ubicacion.posicion.simulada)
          Text(
            'El teléfono indica una ubicación simulada: la marca se '
            'rechazará.',
            style: context.text.bodyMedium?.copyWith(
              color: context.colors.error,
            ),
          ),
      ],
    );
  }
}
