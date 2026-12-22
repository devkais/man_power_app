import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';

/// Fila de una lista: ícono, título y un dato a la derecha, que baja de línea
/// si no caben juntos (texto ampliado).
class FilaDato extends StatelessWidget {
  const FilaDato({
    super.key,
    required this.icono,
    required this.titulo,
    required this.dato,
    this.color,
  });

  final IconData icono;
  final String titulo;
  final Widget dato;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: AppSpacing.groupedRow,
    child: Row(
      children: [
        Icon(icono, size: 20, color: color ?? context.colors.primary),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: AppSpacing.md,
            children: [
              Text(titulo, style: context.text.bodyLarge),
              dato,
            ],
          ),
        ),
      ],
    ),
  );
}
