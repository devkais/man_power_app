import 'package:flutter_riverpod/misc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/app_config.dart';
import '../core/config/app_info.dart';
import '../core/storage/preferences.dart';
import 'avisos/fuentes_de_avisos.dart';
import 'shell/encabezado_y_refresco.dart';

/// Overrides de arranque: preferencias ya cargadas y la configuración del
/// `.env` (`API_BASE_URL`) y los metadatos del `pubspec.yaml`.
List<Override> appOverrides({
  required SharedPreferences prefs,
  AppConfig? config,
  AppInfo? info,
}) {
  return [
    sharedPreferencesProvider.overrideWithValue(prefs),
    appConfigProvider.overrideWithValue(config ?? AppConfig.fromEnvironment()),
    if (info != null) appInfoProvider.overrideWithValue(info),
    ...avisosOverrides(),
    ...encabezadoYRefrescoOverrides(),
  ];
}
