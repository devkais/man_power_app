import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';

/// Un ícono y un mensaje en el centro de la hoja, en lugar de la preparación.
class AvisoCentral extends StatelessWidget {
  const AvisoCentral({
    super.key,
    required this.icono,
    required this.texto,
    this.titulo,
    this.color,
    this.alto = 200,
  });

  final IconData icono;
  final String texto;
  final String? titulo;
  final Color? color;

  /// Alto mínimo, para que la hoja no se encoja de golpe al sustituir a la
  /// preparación.
  final double alto;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: alto),
    child: Semantics(
      container: true,
      liveRegion: true,
      child: MergeSemantics(
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icono, size: 56, color: color ?? context.colors.primary),
            const SizedBox(height: AppSpacing.lg),
            if (titulo case final titulo?) ...[
              Text(
                titulo,
                textAlign: TextAlign.center,
                style: context.text.titleLarge,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                texto,
                textAlign: TextAlign.center,
                style: context.text.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
            ] else
              Text(
                texto,
                textAlign: TextAlign.center,
                style: context.text.titleLarge,
              ),
          ],
        ),
      ),
    ),
  );
}
