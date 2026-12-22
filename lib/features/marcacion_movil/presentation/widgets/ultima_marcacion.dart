import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../asistencias/public/domain.dart';
import '../../../asistencias/public/ui.dart';
import 'fila_dato.dart';

/// Fila con la última marca de hoy, de cualquier origen: el ícono distingue la
/// fuente, sin nombrar relojes. Solo dice el estado si no es una marca normal.
class UltimaMarcacion extends StatelessWidget {
  const UltimaMarcacion({super.key, required this.marca});

  final Marcacion? marca;

  @override
  Widget build(BuildContext context) {
    final m = marca;
    if (m == null) {
      return GroupedTile(
        icon: Icons.history_rounded,
        iconColor: context.colors.onSurfaceVariant,
        title: 'Sin marcas hoy',
      );
    }
    final normal =
        m.estado == null ||
        m.estado == EstadoMarca.valida ||
        m.estado == EstadoMarca.aprobada;
    final hora = Fmt.clock(m.fecha);
    return Semantics(
      container: true,
      label: [
        'Última marca a las $hora',
        m.fuente.etiqueta,
        ?m.etiquetaEstado,
      ].join('. '),
      excludeSemantics: true,
      child: FilaDato(
        icono: iconoFuenteMarca(m.fuente),
        titulo: 'Última marca',
        dato: Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text(hora, style: context.mono()),
            if (!normal) EstadoMarcaLabel(marca: m),
          ],
        ),
      ),
    );
  }
}
