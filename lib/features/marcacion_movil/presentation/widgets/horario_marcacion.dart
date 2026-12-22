import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/contexto_marcacion.dart';
import 'fila_dato.dart';

/// Fila con el horario de hoy, solo informativo: no restringe la marcación.
class HorarioMarcacion extends StatelessWidget {
  const HorarioMarcacion({super.key, required this.tramos});

  final List<TramoHorario> tramos;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: FilaDato(
      icono: Icons.calendar_today_outlined,
      titulo: 'Horario',
      dato: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          for (final t in tramos)
            Text(Fmt.timeRange(t.inicio, t.fin), style: context.mono()),
        ],
      ),
    ),
  );
}
