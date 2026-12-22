import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/business_clock.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../asistencias/public/domain.dart';
import '../../../asistencias/public/ui.dart';

/// La última marca de hoy (del reloj o del celular).
class UltimaMarcacion extends StatelessWidget {
  const UltimaMarcacion({super.key, required this.marca});

  final Marcacion? marca;

  @override
  Widget build(BuildContext context) => GroupedList(
    header: 'Última marcación',
    children: [
      Padding(
        padding: AppSpacing.groupedRow,
        child: switch (marca) {
          null => const CaptionText('Aún no hay marcaciones hoy.'),
          final m => Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              FuenteMarcaIcon(fuente: m.fuente),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${Fmt.clock(BusinessClock.fromUtc(m.instante))} · '
                      '${m.sucursal ?? m.fuente.etiqueta}',
                      style: context.text.bodyLarge,
                    ),
                    EstadoMarcaLabel(marca: m),
                  ],
                ),
              ),
            ],
          ),
        },
      ),
    ],
  );
}
