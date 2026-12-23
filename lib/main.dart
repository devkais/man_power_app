import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app/app.dart';
import 'app/bootstrap.dart';
import 'core/config/app_info.dart';
import 'core/network/api_exception.dart';
import 'core/theme/transition/theme_transition.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // La app dibuja detrás de las barras del sistema; sus colores los fija
  // KaisApp según el tema.
  unawaited(SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge));
  // Preferencias y versión se leen a la vez (el token se lee después, al
  // restaurar la sesión, sin retrasar el primer cuadro).
  final (prefs, info) = await (
    SharedPreferences.getInstance(),
    AppInfo.load(),
  ).wait;

  runApp(
    ProviderScope(
      overrides: appOverrides(
        prefs: prefs,
        info: info,
        tutorialAutomatico: true,
      ),
      retry: reintentoLectura,
      child: const ThemeTransitionHost(child: KaisApp()),
    ),
  );
}
