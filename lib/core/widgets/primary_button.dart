import 'package:flutter/material.dart';

import '../extensions/context_extensions.dart';
import '../theme/tokens/app_spacing.dart';
import 'tap_scale.dart';

enum ButtonSize { regular, compact }

/// Botón principal tipo píldora (bg primary / texto on-primary).
class PrimaryButton extends StatelessWidget {
  const PrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.size = ButtonSize.regular,
    this.loading = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final ButtonSize size;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final enabled = onPressed != null && !loading;
    final vPad = size == ButtonSize.regular ? AppSpacing.lg : AppSpacing.md;

    return Semantics(
      button: true,
      enabled: enabled,
      child: TapScale(
        onTap: enabled ? onPressed : null,
        child: AnimatedOpacity(
          duration: AppMotion.stateChange,
          opacity: enabled || loading ? 1 : 0.5,
          child: Container(
            width: double.infinity,
            padding: EdgeInsets.symmetric(
              horizontal: AppSpacing.xl,
              vertical: vPad,
            ),
            decoration: BoxDecoration(
              color: colors.primary,
              borderRadius: AppRadius.fullAll,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (loading)
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator.adaptive(
                      strokeWidth: 2,
                      valueColor: AlwaysStoppedAnimation(colors.onPrimary),
                      backgroundColor: colors.onPrimary.withValues(alpha: 0.2),
                    ),
                  )
                else if (icon != null)
                  Icon(icon, size: 20, color: colors.onPrimary),
                if (loading || icon != null)
                  const SizedBox(width: AppSpacing.sm),
                Flexible(
                  child: Text(
                    label,
                    textAlign: TextAlign.center,
                    style: context.text.labelLarge?.copyWith(
                      color: colors.onPrimary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Acción de texto con chevron ("Ver todas >").
class LinkButton extends StatelessWidget {
  const LinkButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.trailingIcon = Icons.chevron_right_rounded,
    this.color,
    this.small = false,
  });

  final String label;
  final VoidCallback onPressed;
  final IconData? trailingIcon;

  /// Color del texto; por defecto `primary`.
  final Color? color;

  /// `true` usa label-sm (acciones secundarias dentro de una fila).
  final bool small;

  @override
  Widget build(BuildContext context) {
    final color = this.color ?? context.colors.primary;
    final style = small ? context.text.labelSmall : context.text.labelLarge;
    return TapScale(
      onTap: onPressed,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Flexible: con texto ampliado la etiqueta pasa de línea.
            Flexible(
              child: Text(label, style: style?.copyWith(color: color)),
            ),
            if (trailingIcon != null) ...[
              const SizedBox(width: AppSpacing.xs),
              Icon(trailingIcon, size: 18, color: color),
            ],
          ],
        ),
      ),
    );
  }
}

/// Botón circular de 32 px (p. ej. cerrar bottom sheet).
class CircleIconButton extends StatelessWidget {
  const CircleIconButton({
    super.key,
    required this.icon,
    required this.onPressed,
    required this.semanticLabel,
    this.filled = true,
  });

  final IconData icon;
  final VoidCallback onPressed;
  final String semanticLabel;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TapScale(
      onTap: onPressed,
      semanticLabel: semanticLabel,
      child: Container(
        width: 32,
        height: 32,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: filled ? colors.surfaceContainerLow : Colors.transparent,
          shape: BoxShape.circle,
        ),
        child: Icon(icon, size: 20, color: colors.onSurfaceVariant),
      ),
    );
  }
}
