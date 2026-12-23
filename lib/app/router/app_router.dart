import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/widgets/app_bottom_sheet.dart';
import '../../features/auth/public/providers.dart';
import '../../features/auth/public/ui.dart';
import '../../features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import '../shell/main_shell.dart';
import 'app_destinations.dart';
import 'app_routes.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final appRouterProvider = Provider<GoRouter>((ref) {
  // Notifica al router cuando cambia la sesión para reevaluar `redirect`.
  // `null` = restaurando la sesión guardada o sin poder comprobarla (se
  // muestra el splash, que ofrece reintentar).
  bool? estado(AsyncValue<Object?> s) =>
      (s.isLoading || s.hasError) && !s.hasValue ? null : s.value != null;
  final sesion = ValueNotifier<bool?>(estado(ref.read(authViewModelProvider)));
  ref.listen(authViewModelProvider, (_, s) => sesion.value = estado(s));
  ref.onDispose(sesion.dispose);

  final router = GoRouter(
    navigatorKey: _rootKey,
    initialLocation: AppRoutes.splash,
    debugLogDiagnostics: kDebugMode,
    refreshListenable: sesion,
    redirect: (context, state) {
      final autenticado = sesion.value;
      final ruta = state.matchedLocation;
      if (autenticado == null) {
        return ruta == AppRoutes.splash ? null : AppRoutes.splash;
      }
      final publica = ruta == AppRoutes.login || ruta == AppRoutes.splash;
      if (!autenticado) return ruta == AppRoutes.login ? null : AppRoutes.login;
      if (publica) return AppRoutes.inicio;
      return null;
    },
    routes: [
      GoRoute(path: AppRoutes.splash, builder: (_, _) => const SplashPage()),
      GoRoute(path: AppRoutes.login, builder: (_, _) => const LoginPage()),
      // Protegida por `redirect`, como las pestañas.
      GoRoute(
        path: AppRoutes.marcar,
        parentNavigatorKey: _rootKey,
        pageBuilder: (_, state) => BottomSheetPage<void>(
          key: state.pageKey,
          name: state.name ?? state.path,
          child: const MarcarAsistenciaSheet(),
        ),
      ),
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        branches: [
          for (final d in appDestinations)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: d.path,
                  builder: (context, _) =>
                      KeyedSubtree(key: d.raiz, child: d.builder(context)),
                ),
              ],
            ),
        ],
      ),
    ],
  );

  // Marcar por enlace directo (`go`) queda sola: se rehace sobre Inicio, porque
  // los coordinadores de la sesión viven en el shell. En una microtarea, para
  // no navegar mientras el router está notificando.
  void ponerShellDebajo() => scheduleMicrotask(() {
    if (!ref.mounted) return;
    final rutas = router.routerDelegate.currentConfiguration.matches;
    if (rutas.length != 1 || !router.marcarAbierta) return;
    router.go(AppRoutes.inicio);
    router.abrirMarcar();
  });
  router.routerDelegate.addListener(ponerShellDebajo);
  ref.onDispose(() => router.routerDelegate.removeListener(ponerShellDebajo));
  return router;
});
