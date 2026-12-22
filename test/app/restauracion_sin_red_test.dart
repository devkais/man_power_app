import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_api_backend.dart';
import '../support/fake_equipo.dart';

/// Abre la app con una sesión guardada cuyo `GET /auth/me` falla por red.
Future<MemoryTokenStorage> _abrirSinRed(WidgetTester tester) async {
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);

  final backend = FakeApiBackend();
  final almacen = MemoryTokenStorage();
  // Sesión con celular aprobado: al restaurarla la app la renueva, y un
  // token sin celular terminaría con `EQUIPO_REQUERIDO`.
  await almacen.write(backend.auth.iniciarEnEquipo(equipoDePruebaId));
  backend.interceptarSiguiente(
    'GET',
    '/auth/me',
    (_) => throw const SocketException('sin red'),
  );
  await tester.pumpWidget(
    ProviderScope(
      retry: reintentoLectura,
      overrides: [
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
          info: const AppInfo(version: '1.0.7'),
        ),
        apiTransportProvider.overrideWithValue(backend),
        tokenStorageProvider.overrideWithValue(almacen),
        localNotificationsProvider.overrideWithValue(
          const SilentLocalNotifications(),
        ),
      ],
      child: const KaisApp(),
    ),
  );
  await tester.pumpAndSettle();
  return almacen;
}

void main() {
  testWidgets(
    'sin red al abrir: el splash ofrece reintentar y recupera la sesión',
    (tester) async {
      final almacen = await _abrirSinRed(tester);

      // No se muestra el login ni se borra el token guardado.
      expect(find.text('Bienvenido'), findsNothing);
      expect(find.text(const NetworkException().message), findsOneWidget);
      expect(await almacen.read(), isNotNull);

      await tester.tap(find.text('Reintentar'));
      await tester.pumpAndSettle();
      expect(find.text('Hoy'), findsOneWidget);
    },
  );

  testWidgets('sin red al abrir: se puede ir al inicio de sesión', (
    tester,
  ) async {
    final almacen = await _abrirSinRed(tester);
    await tester.tap(find.text('Ir al inicio de sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(await almacen.read(), isNotNull);
  });
}
