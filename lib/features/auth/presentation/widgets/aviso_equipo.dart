import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';

/// Composición común de los avisos sobre el celular en el login.
class AvisoEquipo extends StatelessWidget {
  const AvisoEquipo({
    super.key,
    required this.ilustracion,
    required this.titulo,
    required this.texto,
    required this.acciones,
    this.textoAccesible,
    this.aviso,
  });

  /// Decorativa: el lector de pantalla solo lee los textos.
  final Widget ilustracion;
  final String titulo;
  final String texto;

  /// Lo que lee el lector de pantalla en lugar de [texto], si necesita más.
  final String? textoAccesible;

  /// Resultado del último intento, encima de las acciones.
  final Widget? aviso;
  final List<Widget> acciones;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(child: Center(child: ilustracion)),
      const SizedBox(height: AppSpacing.lg),
      // Sustituye al formulario: el lector de pantalla debe anunciarlo.
      Semantics(
        header: true,
        liveRegion: true,
        child: Text(
          titulo,
          textAlign: TextAlign.center,
          style: context.text.displayMedium,
        ),
      ),
      const SizedBox(height: AppSpacing.xs),
      Text(
        texto,
        semanticsLabel: textoAccesible,
        textAlign: TextAlign.center,
        style: context.text.bodyMedium?.copyWith(
          color: context.colors.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.section),
      ?aviso,
      ...acciones,
    ],
  );
}
