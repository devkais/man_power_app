import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../domain/contexto_marcacion.dart';

/// Horario de hoy, solo informativo: no restringe la marcación.
class HorarioMarcacion extends StatelessWidget {
  const HorarioMarcacion({super.key, required this.tramos});

  final List<TramoHorario> tramos;

  @override
  Widget build(BuildContext context) => GroupedList(
    header: 'Horario de hoy',
    children: [
      Padding(
        padding: AppSpacing.groupedRow,
        child: tramos.isEmpty
            ? const CaptionText('Sin horario para hoy.')
            : Wrap(
                spacing: AppSpacing.xl,
                runSpacing: AppSpacing.xs,
                children: [
                  for (final t in tramos)
                    Text(
                      Fmt.timeRange(t.inicio, t.fin, sep: ' – '),
                      style: context.mono(),
                    ),
                ],
              ),
      ),
    ],
  );
}
