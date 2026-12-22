import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';

Future<void> _esperar() async {
  for (var i = 0; i < 20; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<ProviderContainer> _contenedor({
  Duration latencia = Duration.zero,
}) async {
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    retry: reintentoLectura,
    overrides: [
      ...appOverrides(
        prefs: prefs,
        config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
      ),
      apiTransportProvider.overrideWithValue(
        conEquipoAprobado(FakeApiBackend(latency: latencia)),
      ),
      equipoDePrueba(),
      tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
      localNotificationsProvider.overrideWithValue(
        const SilentLocalNotifications(),
      ),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  test('un 401 tardío de otra sesión no cierra la sesión vigente', () async {
    final container = await _contenedor();
    final token = container.read(sessionTokenProvider.notifier);
    token.iniciar('token-a');
    final serieA = container.read(sesionIdProvider);
    token.iniciar('token-b');
    expect(container.read(sesionIdProvider), isNot(serieA));

    token.expirar('token-a');
    expect(container.read(sessionTokenProvider), 'token-b');
    token.expirar('token-b');
    expect(container.read(sessionTokenProvider), isNull);
  });

  test(
    'al salir y volver a entrar no se ven datos de la sesión anterior',
    () async {
      final container = await _contenedor();
      final auth = container.read(authViewModelProvider.notifier);
      await container.read(authViewModelProvider.future);
      await auth.signIn('mgarcia', 'secreto');

      final pantalla = container.listen(vacacionesViewModelProvider, (_, _) {});
      await container.read(vacacionesViewModelProvider.future);
      expect(container.read(vacacionesViewModelProvider).hasValue, isTrue);

      // Cerrar sesión desmonta las pantallas privadas.
      await auth.signOut();
      pantalla.close();
      await _esperar();

      await auth.signIn('mgarcia', 'secreto');
      final nueva = container.listen(vacacionesViewModelProvider, (_, _) {});
      addTearDown(nueva.close);
      final estado = container.read(vacacionesViewModelProvider);
      expect(estado.isLoading, isTrue);
      expect(estado.hasValue, isFalse);
    },
  );

  test('tras guardar se ve la respuesta sin esperar la recarga', () async {
    final container = await _contenedor(
      latencia: const Duration(milliseconds: 30),
    );
    final auth = container.read(authViewModelProvider.notifier);
    await container.read(authViewModelProvider.future);
    await auth.signIn('mgarcia', 'secreto');
    final pantalla = container.listen(vacacionesViewModelProvider, (_, _) {});
    addTearDown(pantalla.close);
    await container.read(vacacionesViewModelProvider.future);

    final nueva = await container
        .read(vacacionesViewModelProvider.notifier)
        .solicitarVacaciones(
          dias: [
            DiaSolicitud(
              fecha: DateTime(2027, 2, 1),
              jornada: JornadaVacacion.completa,
            ),
          ],
        );
    final estado = container.read(vacacionesViewModelProvider);
    // La recarga sigue en curso, pero la solicitud ya está en pantalla.
    expect(estado.isLoading, isTrue);
    expect(estado.value!.porId(nueva.id), isNotNull);
    await container.read(vacacionesViewModelProvider.future);
  });
}
