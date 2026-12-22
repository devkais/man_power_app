import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../extensions/context_extensions.dart';
import '../theme/tokens/app_spacing.dart';
import 'grouped_list.dart';
import 'section_header.dart';

/// Material translúcido con desenfoque (barra superior y de navegación).
/// Si el usuario activa "alto contraste" se usa un fondo opaco.
class GlassSurface extends StatelessWidget {
  const GlassSurface({super.key, required this.child, this.border});

  final Widget child;
  final Border? border;

  @override
  Widget build(BuildContext context) {
    final opaque = MediaQuery.highContrastOf(context);
    final decorated = DecoratedBox(
      decoration: BoxDecoration(
        color: opaque ? context.colors.surface : context.kais.glass,
        border: border,
      ),
      child: child,
    );
    if (opaque) return decorated;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
        child: decorated,
      ),
    );
  }
}

/// Scaffold de página con barra superior translúcida fija.
///
/// El contenido se desplaza por debajo de la barra. La altura de la barra se
/// adapta al tamaño de texto del sistema.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.header,
    required this.body,
    this.headerContentHeight = 40,
  });

  /// Contenido de la barra superior (sin padding).
  final Widget header;

  /// Contenido desplazable. Debe respetar `MediaQuery.paddingOf(context)`
  /// (usa [PageScrollView]).
  final Widget body;

  /// Alto aproximado del contenido de la barra a escala de texto 1.0.
  final double headerContentHeight;

  /// Margen de la barra por encima y por debajo de su contenido.
  static const double headerVerticalPadding = AppSpacing.md;

  /// Alto del contenido de la barra con el tamaño de texto actual. Lo usa
  /// también quien necesita alinear algo con ella (el acceso).
  static double headerHeightOf(BuildContext context, [double base = 40]) {
    final scaled = MediaQuery.textScalerOf(context).scale(base);
    return scaled < 40 ? 40 : scaled;
  }

  @override
  Widget build(BuildContext context) {
    final double height =
        headerVerticalPadding * 2 +
        headerHeightOf(context, headerContentHeight);

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: PreferredSize(
        preferredSize: Size.fromHeight(height),
        child: GlassSurface(
          child: SafeArea(
            bottom: false,
            child: SizedBox(
              height: height,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: AppSpacing.pageMargin,
                  vertical: headerVerticalPadding,
                ),
                child: header,
              ),
            ),
          ),
        ),
      ),
      body: body,
    );
  }
}

/// ListView con márgenes de página que respeta barra superior, inferior y
/// área segura.
class PageScrollView extends StatelessWidget {
  const PageScrollView({
    super.key,
    required this.children,
    this.spacing = 28,
    this.topPadding = 12,
  });

  final List<Widget> children;
  final double spacing;
  final double topPadding;

  /// Espacio tras el elemento [i]: nada entre filas de un mismo grupo
  /// ([GroupedRow]) y el espacio corto tras un [SectionHeader] suelto.
  double _espacio(int i) {
    final actual = children[i];
    if (actual is GroupedRow && !actual.last && children[i + 1] is GroupedRow) {
      return 0;
    }
    if (actual is SectionHeader) return AppSpacing.md;
    return spacing;
  }

  @override
  Widget build(BuildContext context) {
    final insets = MediaQuery.paddingOf(context);
    return ListView.separated(
      padding: EdgeInsets.fromLTRB(
        20 + insets.left,
        insets.top + topPadding,
        20 + insets.right,
        insets.bottom + 24,
      ),
      itemCount: children.length,
      separatorBuilder: (_, i) => SizedBox(height: _espacio(i)),
      itemBuilder: (_, i) => children[i],
    );
  }
}
