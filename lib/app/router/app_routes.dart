import 'dart:async';

import 'package:go_router/go_router.dart';

/// Rutas de la app. Para agregar un módulo nuevo: define su ruta aquí,
/// agrégalo a `appDestinations` (si va en la barra inferior) o a las rutas
/// sueltas de `app_router.dart`.
abstract final class AppRoutes {
  static const splash = '/';
  static const login = '/login';
  static const inicio = '/inicio';
  static const vacaciones = '/vacaciones';
  static const asistencias = '/asistencias';
  static const perfil = '/perfil';

  /// Hoja sobre la barra: se abre con `push` y conserva la pestaña.
  static const marcar = '/marcar';
}

extension RutaMarcar on GoRouter {
  bool get marcarAbierta => routerDelegate.currentConfiguration.matches.any(
    (m) => m.matchedLocation == AppRoutes.marcar,
  );

  /// Abre Marcar sobre lo que haya; si ya está abierta no apila otra.
  void abrirMarcar() {
    if (!marcarAbierta) unawaited(push<void>(AppRoutes.marcar));
  }
}
