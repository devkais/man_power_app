import 'package:flutter/widgets.dart';

/// Escala de espaciado (base 4/8 px) del sistema de diseño.
abstract final class AppSpacing {
  static const double xs = 4; // gutter-xs
  static const double sm = 8; // gutter-sm
  static const double md = 12; // gutter-md
  static const double lg = 16; // gutter-lg
  static const double xl = 24; // gutter-xl
  static const double section = 28;
  static const double pageMargin = 20;

  /// Espacio inferior reservado para que el contenido no quede bajo la
  /// barra de navegación flotante.
  static const double bottomNavClearance = 112;

  static const EdgeInsets page = EdgeInsets.symmetric(horizontal: pageMargin);

  /// Relleno estándar de una fila dentro de una lista agrupada.
  static const EdgeInsets groupedRow = EdgeInsets.symmetric(
    horizontal: lg,
    vertical: md,
  );
}

/// Radios de esquina del sistema de diseño.
abstract final class AppRadius {
  static const double sm = 6;
  static const double base = 10;
  static const double md = 12; // campos de texto
  static const double lg = 16; // listas agrupadas
  static const double xl = 24; // bottom sheets / contenedor de jornada
  static const double full = 9999;

  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlTop = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
  static const BorderRadius fullAll = BorderRadius.all(Radius.circular(full));
}

/// Duraciones y curvas de animación.
abstract final class AppMotion {
  static const Duration press = Duration(milliseconds: 100);
  static const Duration stateChange = Duration(milliseconds: 150);
  static const Duration surfaceEnter = Duration(milliseconds: 240);
  static const Duration surfaceExit = Duration(milliseconds: 150);

  /// Entrada del contenido que sustituye a otro dentro de la misma pantalla.
  static const Duration stageEnter = Duration(milliseconds: 420);

  static const Curve stateCurve = Curves.easeOut;
  static const Curve enterCurve = Cubic(0.2, 0, 0, 1);
  static const Curve exitCurve = Cubic(0.3, 0, 1, 1);

  static const double pressedScale = 0.97;
}
