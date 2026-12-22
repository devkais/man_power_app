import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';

/// Composición común de los avisos sobre el celular en el login.
class AvisoEquipo extends StatelessWidget {
  const AvisoEquipo({
    super.key,
    required this.icono,
    required this.titulo,
    required this.texto,
    required this.acciones,
    this.textoAccesible,
    this.error,
  });

  final IconData icono;
  final String titulo;
  final String texto;

  /// Lo que lee el lector de pantalla en lugar de [texto], si necesita más.
  final String? textoAccesible;
  final String? error;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Icon(icono, size: 48, color: context.colors.primary),
      const SizedBox(height: AppSpacing.lg),
      // Sustituye al formulario: el lector de pantalla debe anunciarlo.
      Semantics(
        header: true,
        liveRegion: true,
        child: Text(
          titulo,
          textAlign: TextAlign.center,
          style: context.text.headlineSmall,
        ),
      ),
      const SizedBox(height: AppSpacing.sm),
      Text(
        texto,
        semanticsLabel: textoAccesible,
        textAlign: TextAlign.center,
        style: context.text.bodyMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      FeedbackBanner(message: error, type: FeedbackType.error),
      if (error != null) const SizedBox(height: AppSpacing.lg),
      ...acciones,
    ],
  );
}
