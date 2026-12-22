/// Regresión de navegación, Perfil y accesibilidad: las cuatro pestañas en un
/// teléfono pequeño con el texto al máximo que permite la app.
library;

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

void main() {
  for (final tema in ['light', 'dark']) {
    testWidgets('pestañas en 360 px con texto ampliado, tema $tema', (
      tester,
    ) async {
      BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
      addTearDown(BusinessClock.reset);
      SharedPreferences.setMockInitialValues({'kais-theme': tema});
      final prefs = await SharedPreferences.getInstance();
      tester.view.physicalSize = const Size(1080, 1920);
      tester.view.devicePixelRatio = 3;
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      final semantica = tester.ensureSemantics();

      final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
      final token = MemoryTokenStorage();
      await token.write(backend.auth.iniciarEnEquipo(equipoDePruebaId));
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
            equipoDePrueba(),
            tokenStorageProvider.overrideWithValue(token),
            localNotificationsProvider.overrideWithValue(
              const SilentLocalNotifications(),
            ),
          ],
          child: const KaisApp(),
        ),
      );
      await tester.pumpAndSettle();

      for (final pestana in [
        'Inicio',
        'Vacaciones',
        'Asistencias',
        'Perfil',
        'Inicio',
      ]) {
        await tester.tap(find.bySemanticsLabel(pestana).last);
        await tester.pumpAndSettle();
        // Sin desbordes ni errores, y todo lo pulsable tiene nombre.
        expect(tester.takeException(), isNull, reason: pestana);
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
      }
      semantica.dispose();
    });
  }
}
