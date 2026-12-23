import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/notifications/local_notifications.dart';
import '../../features/auth/public/providers.dart';
import '../../features/perfil/domain/carga_recordatorio.dart';
import '../../features/tutorial/public/providers.dart';
import '../router/app_router.dart';
import '../router/app_routes.dart';

/// Abre Marcar cuando la persona pulsa un recordatorio de asistencia (entrada o
/// almuerzo). Los avisos de vacaciones y de versión nueva no llevan carga y
/// solo abren la app. Pulsar una notificación **nunca** registra una marca.
///
/// - Con la sesión restaurándose (o sin poder comprobarla), el destino se
///   conserva y se abre al terminar.
/// - Sin sesión (vencida, equipo bloqueado, login), con otra cuenta o sin
///   empleado vinculado, se descarta.
/// - Con KAIS bloqueada con huella o rostro, espera al desbloqueo.
/// - Marcar queda sobre Inicio; si ya está abierta no se apila otra. Si estaba
///   el tutorial, se cierra.
final notificationNavigationProvider = Provider<void>((ref) {
  final router = ref.watch(appRouterProvider);
  CargaRecordatorio? pendiente;

  void intentar() {
    final destino = pendiente;
    if (destino == null || !ref.mounted) return;
    final sesion = ref.read(authViewModelProvider);
    if (!sesion.hasValue && (sesion.isLoading || sesion.hasError)) return;
    final usuario = sesion.value;
    if (usuario == null ||
        usuario.id != destino.usuarioId ||
        !usuario.tieneEmpleado) {
      pendiente = null;
      return;
    }
    if (ref.read(coberturaAccesoProvider) != CoberturaAcceso.ninguna) return;
    // Con sesión, se espera a que el router haya dejado el splash o el login.
    final actual = router.routerDelegate.currentConfiguration;
    final ruta = actual.uri.path;
    if (actual.isEmpty || ruta == AppRoutes.splash || ruta == AppRoutes.login) {
      return;
    }
    pendiente = null;
    if (router.marcarAbierta) return;
    // Marcar es más urgente: el tutorial se cierra, no queda encima.
    unawaited(ref.read(tutorialViewModelProvider.notifier).interrumpir());
    router.go(AppRoutes.inicio);
    router.abrirMarcar();
  }

  // Fuera del aviso en curso: ni la sesión ni el router se cambian mientras
  // están notificando.
  void revisar() => scheduleMicrotask(intentar);

  final pulsaciones = ref.watch(localNotificationsProvider).pulsaciones.listen((
    carga,
  ) {
    final destino = CargaRecordatorio.leer(carga);
    if (destino == null) return;
    pendiente = destino;
    revisar();
  });
  ref.listen(authViewModelProvider, (_, _) => revisar());
  ref.listen(coberturaAccesoProvider, (_, _) => revisar());
  router.routerDelegate.addListener(revisar);
  ref.onDispose(() {
    router.routerDelegate.removeListener(revisar);
    unawaited(pulsaciones.cancel());
  });
});
