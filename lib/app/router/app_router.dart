import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/auth_view_model.dart';
import '../../features/auth/presentation/login_page.dart';
import '../../features/auth/presentation/splash_page.dart';
import '../shell/main_shell.dart';
import 'app_destinations.dart';
import 'app_routes.dart';

final _rootKey = GlobalKey<NavigatorState>(debugLabel: 'root');

final appRouterProvider = Provider<GoRouter>((ref) {
  // Notifica al router cuando cambia la sesión para reevaluar `redirect`.
  // `null` = restaurando la sesión guardada (se muestra el splash).
  bool? estado(AsyncValue<Object?> s) =>
      s.isLoading && !s.hasValue ? null : s.value != null;
  final sesion = ValueNotifier<bool?>(estado(ref.read(authViewModelProvider)));
  ref.listen(authViewModelProvider, (_, s) => sesion.value = estado(s));
  ref.onDispose(sesion.dispose);

  return GoRouter(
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
      StatefulShellRoute.indexedStack(
        builder: (_, _, navigationShell) =>
            MainShell(navigationShell: navigationShell),
        branches: [
          for (final d in appDestinations)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: d.path,
                  builder: (context, _) => d.builder(context),
                ),
              ],
            ),
        ],
      ),
    ],
  );
});
