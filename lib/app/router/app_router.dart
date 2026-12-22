import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/public/providers.dart';
import '../../features/auth/public/ui.dart';
import '../../features/marcacion_movil/presentation/marcacion_page.dart';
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
      // Protegida por `redirect`, como las pestañas.
      GoRoute(
        path: AppRoutes.marcar,
        parentNavigatorKey: _rootKey,
        builder: (_, _) => _SobreElShell(
          child: MarcacionPage(
            volver: (context) =>
                context.canPop() ? context.pop() : context.go(AppRoutes.inicio),
            verRegistros: (context) => context.go(AppRoutes.asistencias),
          ),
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
                  builder: (context, _) => d.builder(context),
                ),
              ],
            ),
        ],
      ),
    ],
  );
});

/// Garantiza que el shell quede debajo de una ruta secundaria: sus
/// coordinadores (entre ellos la renovación al volver a primer plano) viven en
/// `MainShell`. Con `push` ya lo está; abierta por enlace directo (`go`) se
/// rehace como Inicio con la ruta encima.
class _SobreElShell extends StatefulWidget {
  const _SobreElShell({required this.child});

  final Widget child;

  @override
  State<_SobreElShell> createState() => _SobreElShellState();
}

class _SobreElShellState extends State<_SobreElShell> {
  bool? _conShell;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_conShell != null) return;
    final router = GoRouter.of(context);
    _conShell = router.canPop();
    if (_conShell!) return;
    final ruta = GoRouterState.of(context).uri.toString();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      router.go(AppRoutes.inicio);
      router.push<void>(ruta);
    });
  }

  @override
  Widget build(BuildContext context) =>
      _conShell! ? widget.child : const Scaffold();
}
