import 'package:flutter/material.dart';

import '../extensions/context_extensions.dart';
import '../theme/tokens/app_spacing.dart';
import 'primary_button.dart';

/// Abre un bottom sheet modal con el estilo del sistema de diseño
/// (esquinas de 24, fondo surface, scrim al 40 %, arrastrable para cerrar).
Future<T?> showAppBottomSheet<T>(
  BuildContext context, {
  required WidgetBuilder builder,
}) {
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    useRootNavigator: true,
    builder: builder,
  );
}

/// La misma hoja de [showAppBottomSheet] como página de una ruta con dirección
/// propia (`GoRoute.pageBuilder`): la ruta **es** la hoja.
class BottomSheetPage<T> extends Page<T> {
  const BottomSheetPage({required this.child, super.key, super.name});

  final Widget child;

  @override
  Route<T> createRoute(BuildContext context) {
    final textos = MaterialLocalizations.of(context);
    return ModalBottomSheetRoute<T>(
      settings: this,
      isScrollControlled: true,
      useSafeArea: true,
      modalBarrierColor: Theme.of(context).bottomSheetTheme.modalBarrierColor,
      barrierLabel: textos.scrimLabel,
      barrierOnTapHint: textos.scrimOnTapHint(textos.bottomSheetLabel),
      builder: (_) => child,
    );
  }
}

/// Estructura común de un bottom sheet: agarradera, título, subtítulo
/// opcional, botón de cerrar y contenido.
class BottomSheetLayout extends StatelessWidget {
  const BottomSheetLayout({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final Widget? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final safeBottom = MediaQuery.paddingOf(context).bottom;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          AppSpacing.pageMargin,
          AppSpacing.md,
          AppSpacing.pageMargin,
          AppSpacing.xl + safeBottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: colors.outlineVariant,
                  borderRadius: AppRadius.fullAll,
                ),
              ),
            ),
            const SizedBox(height: AppSpacing.md),
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: context.text.headlineMedium),
                      if (subtitle != null) ...[
                        const SizedBox(height: AppSpacing.xs),
                        subtitle!,
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: AppSpacing.md),
                CircleIconButton(
                  icon: Icons.close_rounded,
                  semanticLabel: 'Cerrar',
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ],
            ),
            const SizedBox(height: AppSpacing.lg),
            ...children,
          ],
        ),
      ),
    );
  }
}
