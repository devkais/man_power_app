import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';

/// Un paso en curso, anunciado a los lectores de pantalla. Con reducción de
/// movimiento el indicador no gira.
class IndicadorProgreso extends StatelessWidget {
  const IndicadorProgreso(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Row(
      children: [
        SizedBox.square(
          dimension: 20,
          child: MediaQuery.disableAnimationsOf(context)
              ? Icon(
                  Icons.hourglass_top_rounded,
                  size: 20,
                  color: context.colors.primary,
                )
              : const CircularProgressIndicator.adaptive(strokeWidth: 2),
        ),
        const SizedBox(width: AppSpacing.md),
        Expanded(child: Text(texto, style: context.text.bodyLarge)),
      ],
    ),
  );
}

/// Un [IndicadorProgreso] como fila de una lista, del alto de una fila con
/// subtítulo para que la hoja no salte al sustituirla.
class FilaProgreso extends StatelessWidget {
  const FilaProgreso(this.texto, {super.key});

  final String texto;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpacing.groupedRow,
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 40),
      child: Center(child: IndicadorProgreso(texto)),
    ),
  );
}
