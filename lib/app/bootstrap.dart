import 'package:flutter_riverpod/misc.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/config/app_config.dart';
import '../core/config/app_info.dart';
import '../core/network/network_providers.dart';
import '../core/platform/device_integrity.dart';
import '../core/platform/device_providers.dart';
import '../core/utils/business_clock.dart';
import '../core/utils/server_clock.dart';
import '../core/storage/preferences.dart';
import '../core/storage/session_restore_lock.dart';
import 'avisos/fuentes_de_avisos.dart';
import 'sesion/politica_de_sesion.dart';
import 'shell/encabezado_y_refresco.dart';
import 'tutorial/capa_tutorial.dart';

/// Overrides de arranque: preferencias ya cargadas y la configuración del
/// `.env` (`API_BASE_URL`) y los metadatos del `pubspec.yaml`. Con
/// [tutorialAutomatico], el tutorial se ofrece solo a quien no lo ha visto.
List<Override> appOverrides({
  required SharedPreferences prefs,
  AppConfig? config,
  AppInfo? info,
  IntegrityConfig Function(String apiBaseUrl)? integridad,
  bool tutorialAutomatico = false,
}) {
  final configuracion = (config ?? AppConfig.fromEnvironment())
    ..exigirCifrado();
  // Se resuelve al abrir la app: una simulación de integridad incompatible
  // (`IntegrityConfigException`) no espera a la primera marca para fallar.
  final integrityConfig =
      integridad?.call(configuracion.apiBaseUrl) ??
      IntegrityConfig.fromEnvironment(apiBaseUrl: configuracion.apiBaseUrl);
  return [
    sharedPreferencesProvider.overrideWithValue(prefs),
    sessionRestoreLockProvider.overrideWithValue(PreferencesRestoreLock(prefs)),
    appConfigProvider.overrideWithValue(configuracion),
    integrityConfigProvider.overrideWithValue(integrityConfig),
    if (info != null) appInfoProvider.overrideWithValue(info),
    tutorialAutomaticoProvider.overrideWithValue(tutorialAutomatico),
    // Cada cabecera `Date` válida alimenta el reloj sincronizado. Las
    // pruebas que no usan `appOverrides` no tocan el reloj global.
    serverDateHandlerProvider.overrideWithValue(
      (m) => BusinessClock.serverClock.acceptSample(
        serverUtc: m.serverUtc,
        latency: m.latency,
        // Descarta la muestra si la petición atravesó una suspensión.
        wallLatency: m.receivedAt.difference(m.sentAt),
        source: ServerTimeSource.httpDate,
      ),
    ),
    ...politicaDeSesionOverrides(),
    ...avisosOverrides(),
    ...encabezadoYRefrescoOverrides(),
  ];
}
