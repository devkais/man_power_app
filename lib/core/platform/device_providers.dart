import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../storage/installation_storage.dart';
import '../storage/preferences.dart';
import 'device_channel.dart';
import 'device_integrity.dart';
import 'local_biometrics.dart';

/// Canal nativo `kais/device`. Las pruebas lo reemplazan por un doble.
final deviceChannelProvider = Provider<DeviceChannel>(
  (ref) => PlatformDeviceChannel(),
);

/// Huella o rostro del teléfono, para los adaptadores de cada módulo.
final localBiometricsProvider = Provider<LocalBiometrics>(
  (ref) => LocalBiometrics(),
);

/// Identidad de la instalación (id + llave). Independiente de la sesión.
final installationStorageProvider = Provider<InstallationStorage>(
  (ref) => InstallationStorage(
    values: SecureInstallationValueStore(),
    // Solo iOS: el Keychain sobrevive a la desinstalación.
    marker: defaultTargetPlatform == TargetPlatform.iOS
        ? PreferencesInstallationMarkerStore(
            ref.watch(sharedPreferencesProvider),
          )
        : null,
    channel: ref.watch(deviceChannelProvider),
  ),
);

/// Integración real por defecto; la simulada solo con las opciones de
/// compilación explícitas (ver [IntegrityConfig]).
final integrityConfigProvider = Provider<IntegrityConfig>(
  (ref) => IntegrityConfig.fromEnvironment(
    apiBaseUrl: ref.watch(appConfigProvider).apiBaseUrl,
  ),
);

final deviceIntegrityProvider = Provider<DeviceIntegrity>(
  (ref) => DeviceIntegrity(
    channel: ref.watch(deviceChannelProvider),
    storage: ref.watch(installationStorageProvider),
    config: ref.watch(integrityConfigProvider),
    platform: defaultTargetPlatform,
  ),
);
