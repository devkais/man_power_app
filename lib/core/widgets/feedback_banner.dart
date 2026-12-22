import 'package:flutter/material.dart';

import '../extensions/context_extensions.dart';
import '../theme/tokens/app_spacing.dart';

enum FeedbackType { success, warning, error }

/// Mensaje de confirmación, aviso o error en línea, con aparición animada.
class FeedbackBanner extends StatelessWidget {
  const FeedbackBanner({
    super.key,
    required this.message,
    required this.type,
    this.textAlign = TextAlign.center,
    this.icon,
  });

  final String? message;
  final FeedbackType type;
  final TextAlign textAlign;

  /// Decorativo: el mensaje lo dice todo.
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final (bg, fg) = switch (type) {
      FeedbackType.success => (
        colors.secondaryContainer,
        colors.onSecondaryContainer,
      ),
      FeedbackType.warning => (
        colors.tertiaryContainer,
        colors.onTertiaryContainer,
      ),
      FeedbackType.error => (colors.errorContainer, colors.onErrorContainer),
    };

    return AnimatedSize(
      duration: AppMotion.surfaceEnter,
      curve: AppMotion.enterCurve,
      alignment: Alignment.topCenter,
      child: message == null
          ? const SizedBox(width: double.infinity)
          : Semantics(
              liveRegion: true,
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.lg,
                  vertical: AppSpacing.sm + 2,
                ),
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: AppRadius.lgAll,
                ),
                child: icon == null
                    ? _text(context, fg)
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 18, color: fg),
                          const SizedBox(width: AppSpacing.sm),
                          Flexible(child: _text(context, fg)),
                        ],
                      ),
              ),
            ),
    );
  }

  Widget _text(BuildContext context, Color color) => Text(
    message!,
    textAlign: textAlign,
    style: context.text.bodyMedium?.copyWith(color: color),
  );
}
