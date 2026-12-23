import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/config/app_info.dart';
import '../core/platform/native_appearance.dart';
import '../core/theme/app_theme.dart';
import '../core/theme/theme_mode_controller.dart';
import '../core/theme/transition/theme_transition.dart';
import 'acceso/cubierta_acceso.dart';
import 'notifications/notification_navigation.dart';
import 'router/app_router.dart';

class KaisApp extends ConsumerWidget {
  const KaisApp({super.key});

  /// Límite de escalado de texto: respeta la preferencia del sistema sin
  /// romper el diseño con tamaños extremos.
  static const _maxTextScale = 1.35;

  /// Barras de estado y de navegación (atrás / inicio / recientes)
  /// transparentes sobre el fondo de la app, con íconos que siguen el tema.
  /// Sin el velo de contraste que Android pone sobre la navegación de 3
  /// botones, que en modo oscuro se veía como una franja blanca.
  static SystemUiOverlayStyle _barrasDelSistema(Brightness tema) {
    final oscuro = tema == Brightness.dark;
    final iconos = oscuro ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: iconos,
      statusBarBrightness: tema,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness: iconos,
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final modo = ref.watch(themeModeProvider);
    // Las vistas nativas de iOS (barra Liquid Glass) siguen el modo de la app.
    NativeAppearance.sync(modo);
    // Abre Marcar al pulsar un recordatorio, con la app en cualquier pantalla.
    ref.watch(notificationNavigationProvider);
    return MaterialApp.router(
      title: AppInfo.name,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light,
      darkTheme: AppTheme.dark,
      themeMode: modo,
      // Durante la transición líquida el cambio debe ser instantáneo debajo de
      // la mancha; el resto del tiempo se interpola suavemente.
      themeAnimationDuration: ThemeTransition.isRunning(context)
          ? Duration.zero
          : const Duration(milliseconds: 150),
      routerConfig: ref.watch(appRouterProvider),
      locale: const Locale('es'),
      supportedLocales: const [Locale('es'), Locale('es', 'MX'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      builder: (context, child) => AnnotatedRegion<SystemUiOverlayStyle>(
        value: _barrasDelSistema(Theme.of(context).brightness),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: _maxTextScale,
          child: CubiertaAcceso(child: child!),
        ),
      ),
    );
  }
}
