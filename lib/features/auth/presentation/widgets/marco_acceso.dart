import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';

/// Estructura de las pantallas de acceso (login y desbloqueo): barra superior
/// mínima, contenido centrado que se desplaza si no cabe y pie.
class MarcoAcceso extends StatelessWidget {
  const MarcoAcceso({
    super.key,
    required this.contenido,
    this.encabezado,
    this.pie,
  });

  /// Arriba a la izquierda, donde está el logo en Inicio.
  final Widget? encabezado;
  final List<Widget> contenido;
  final String? pie;

  /// Arriba, el mismo margen que la barra de las pestañas.
  static const _margen = EdgeInsets.fromLTRB(
    AppSpacing.pageMargin,
    PageScaffold.headerVerticalPadding,
    AppSpacing.pageMargin,
    AppSpacing.xl,
  );

  @override
  Widget build(BuildContext context) {
    final variant = context.colors.onSurfaceVariant;
    return SafeArea(
      child: LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: _margen,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: constraints.maxHeight - _margen.vertical,
            ),
            child: IntrinsicHeight(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // A la altura de la barra de Inicio: así el logo no se mueve
                  // al entrar.
                  SizedBox(
                    height: PageScaffold.headerHeightOf(context),
                    child: Row(
                      children: [
                        ?encabezado,
                        const Spacer(),
                        CaptionText(
                          context.isDark ? 'Oscuro' : 'Claro',
                          color: variant,
                        ),
                        const SizedBox(width: AppSpacing.sm),
                        const ThemeToggle(),
                      ],
                    ),
                  ),
                  const Spacer(),
                  const SizedBox(height: AppSpacing.section),
                  ...contenido,
                  const SizedBox(height: AppSpacing.section),
                  const Spacer(),
                  if (pie case final pie?)
                    CaptionText(
                      pie,
                      color: variant,
                      textAlign: TextAlign.center,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
