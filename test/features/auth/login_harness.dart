import 'package:flutter_riverpod/misc.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/platform/device_providers.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';
import 'package:man_power_app/core/storage/session_restore_lock.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/shared/presentation/refrescar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_device_channel.dart';

/// Transporte que anota cada petición antes de pasarla al backend falso.
class Registro implements ApiTransport {
  Registro(this.backend);

  final FakeApiBackend backend;
  final peticiones = <ApiRequest>[];

  List<ApiRequest> de(String ruta) =>
      peticiones.where((p) => p.path == ruta).toList();

  @override
  Future<ApiResponse> send(ApiRequest request) {
    peticiones.add(request);
    return backend.send(request);
  }
}

/// Almacén del token que puede fallar al escribir o al borrar.
class AlmacenToken extends MemoryTokenStorage {
  bool fallaEscritura = false;

  /// Si no es `null`, las escrituras esperan a que termine.
  Future<void>? retencion;

  /// Cuántos de los próximos borrados fallan.
  int borradosFallidos = 0;

  @override
  Future<void> clear() async {
    if (borradosFallidos > 0) {
      borradosFallidos--;
      throw StateError('almacén no disponible');
    }
    await super.clear();
  }

  @override
  Future<void> write(String token) async {
    await retencion;
    if (fallaEscritura) throw StateError('almacén no disponible');
    await super.write(token);
  }
}

/// Almacén de la identidad que puede no dejarse leer.
class AlmacenIdentidad extends MemoryInstallationValueStore {
  Object? readError;

  @override
  Future<String?> read(String key) async {
    if (readError case final error?) throw error;
    return super.read(key);
  }
}

/// El celular de la prueba: backend, canal nativo y almacenamientos, que
/// sobreviven a varios contenedores (como al cerrar y abrir la app).
class Celular {
  Celular({Duration latencia = Duration.zero})
    : backend = FakeApiBackend(latency: latencia);

  final FakeApiBackend backend;
  late final red = Registro(backend);
  final canal = FakeDeviceChannel();
  final identidad = AlmacenIdentidad();
  final token = AlmacenToken();

  /// La marca de instalación, solo en iPhone: [MemoryInstallationMarkerStore].
  InstallationMarkerStore? marca;

  bool _usado = false;

  String get installationId => identidad.values['kais-installation-id']!;

  Future<List<Override>> overrides({
    void Function()? recargar,
    SessionRestoreLock? senal,
    LocalNotifications notificaciones = const SilentLocalNotifications(),
    bool tutorialAutomatico = false,
  }) async {
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
    // Al reabrir, las preferencias se releen de lo guardado.
    if (_usado) {
      SharedPreferences.resetStatic();
    } else {
      SharedPreferences.setMockInitialValues({});
      _usado = true;
    }
    final prefs = await SharedPreferences.getInstance();
    final base = appOverrides(
      prefs: prefs,
      config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
      info: const AppInfo(version: '1.0.7'),
      tutorialAutomatico: tutorialAutomatico,
    );
    // La señal de restauración es el segundo override de `appOverrides`.
    if (senal != null) {
      base[1] = sessionRestoreLockProvider.overrideWithValue(senal);
    }
    return [
      // La recarga global es el último override de `appOverrides`.
      ...recargar == null ? base : base.take(base.length - 1),
      if (recargar != null) refrescarDatosProvider.overrideWithValue(recargar),
      apiTransportProvider.overrideWithValue(red),
      tokenStorageProvider.overrideWithValue(token),
      localNotificationsProvider.overrideWithValue(notificaciones),
      deviceChannelProvider.overrideWithValue(canal),
      installationStorageProvider.overrideWithValue(
        InstallationStorage(values: identidad, channel: canal, marker: marca),
      ),
    ];
  }
}
