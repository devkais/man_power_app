/// Cuenta sin empleado vinculado: un solo aviso (la franja del shell) y nada
/// que marcar, solicitar ni reintentar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/app/shell/main_shell.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/platform/device_providers.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/ui.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/login_harness.dart' show Registro;
import '../support/fake_api_backend.dart';
import '../support/fake_device_channel.dart';
import '../support/fake_equipo.dart';

/// La app en Inicio con la sesión de `mgarcia` ya guardada.
Future<Registro> _abrir(
  WidgetTester tester, {
  void Function(FakeApiBackend backend)? preparar,
  bool liquidGlass = false,
}) async {
  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  BusinessClock.nowUtc = () => backend.reloj.nowUtc;
  addTearDown(BusinessClock.reset);
  final token = MemoryTokenStorage();
  await token.write(backend.auth.iniciarEnEquipo(equipoDePruebaId));
  preparar?.call(backend);
  final red = Registro(backend);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  tester.view.physicalSize = const Size(1170, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: reintentoLectura,
      overrides: [
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
          info: const AppInfo(version: '1.0.7'),
        ),
        apiTransportProvider.overrideWithValue(red),
        equipoDePrueba(),
        tokenStorageProvider.overrideWithValue(token),
        // En iOS se consulta antes de restaurar la sesión.
        installationStorageProvider.overrideWithValue(
          InstallationStorage(
            values: MemoryInstallationValueStore(),
            channel: FakeDeviceChannel(),
          ),
        ),
        localNotificationsProvider.overrideWithValue(
          const SilentLocalNotifications(),
        ),
        if (liquidGlass) liquidGlassProvider.overrideWith((_) async => true),
      ],
      child: const KaisApp(),
    ),
  );
  await tester.pumpAndSettle();
  return red;
}

void _desvincular(FakeApiBackend backend) =>
    backend.auth.desvincular('mgarcia');

final _marcar = find.text('Marcar asistencia');
final _solicitar = find.bySemanticsLabel('Solicitar vacaciones');

void main() {
  testWidgets('Inicio y Asistencias: un aviso, sin acciones ni reintentos', (
    tester,
  ) async {
    final red = await _abrir(tester, preparar: _desvincular);

    void soloElAviso() {
      expect(find.byType(AvisoSinEmpleado), findsOneWidget);
      expect(find.textContaining('no está vinculado'), findsOneWidget);
      expect(find.text('Sin registros'), findsOneWidget);
      expect(_marcar, findsNothing);
      expect(find.text('Reintentar'), findsNothing);
      expect(find.text('Solicitar'), findsNothing);
      expect(_solicitar, findsNothing);
    }

    expect(find.text('Hoy'), findsOneWidget);
    soloElAviso();
    // Ni la jornada de hoy ni sus registros se piden desde Inicio.
    expect(red.de('/mis-asistencias/marcaciones'), isEmpty);

    final reportes = red.de('/mis-asistencias').length;
    await tester.tap(find.text('Asistencias').last);
    await tester.pumpAndSettle();
    soloElAviso();
    expect(red.de('/mis-asistencias'), hasLength(reportes));

    await tester.tap(find.text('Vacaciones').last);
    await tester.pumpAndSettle();
    soloElAviso();
    expect(red.peticiones.where((p) => p.path.contains('vacaciones')), isEmpty);
  });

  testWidgets('marcación deshabilitada por RRHH: el botón sigue', (
    tester,
  ) async {
    await _abrir(
      tester,
      preparar: (backend) => backend.marcacion(1042).habilitada = false,
    );
    expect(_marcar, findsOneWidget);
    expect(_solicitar, findsOneWidget);
    await tester.tap(find.text('Asistencias').last);
    await tester.pumpAndSettle();
    expect(_marcar, findsOneWidget);
  });

  testWidgets('barra nativa: sin empleado no lleva «Solicitar»', (
    tester,
  ) async {
    List<String> pestanas() => [
      for (final t
          in tester
              .widget<NativeGlassNavBar>(find.byType(NativeGlassNavBar))
              .tabs)
        t.label,
    ];

    await _abrir(tester, liquidGlass: true);
    expect(pestanas(), hasLength(5));
    await tester.pumpWidget(const SizedBox());

    await _abrir(tester, preparar: _desvincular, liquidGlass: true);
    expect(pestanas(), ['Inicio', 'Vacaciones', 'Asistencias', 'Perfil']);
    tester.widget<NativeGlassNavBar>(find.byType(NativeGlassNavBar)).onTap(2);
    await tester.pumpAndSettle();
    expect(find.text('Asistencias'), findsOneWidget);
    expect(find.text('Hoy'), findsNothing);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
}
