import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/app/router/app_router.dart';
import 'package:man_power_app/app/router/app_routes.dart';
import 'package:man_power_app/app/shell/main_shell.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/fake_api_backend.dart';
import '../../../support/fake_device_services.dart';
import '../../../support/fake_equipo.dart';
import '../../../support/reloj_negocio.dart';
import '../../auth/login_harness.dart' show Registro;

late Registro _red;
late FakeDeviceServices _equipo;

int _pedidas(String ruta) => _red.de(ruta).length;

/// La app completa con el backend falso, ya dentro de Inicio.
Future<void> _entrar(WidgetTester tester) async {
  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  // La hora del teléfono coincide con la del servidor de pruebas.
  RelojDePrueba.instalar(telefono: backend.reloj.nowUtc);
  addTearDown(BusinessClock.reset);
  _red = Registro(backend);
  _equipo = FakeDeviceServices();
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
        apiTransportProvider.overrideWithValue(_red),
        equipoDePrueba(),
        tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
        localNotificationsProvider.overrideWithValue(
          const SilentLocalNotifications(),
        ),
        ..._equipo.overrides,
      ],
      child: const KaisApp(),
    ),
  );
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
  await tester.enterText(find.byType(TextField).at(1), 'secreto123');
  await tester.tap(find.text('Iniciar sesión'));
  await tester.pumpAndSettle();
}

Future<void> _segundoPlanoYVuelta(WidgetTester tester) async {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pumpAndSettle();
}

final _boton = find.widgetWithText(PrimaryButton, 'Marcar asistencia');

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
        .read(appRouterProvider);

void main() {
  testWidgets('marca desde Inicio de punta a punta', (tester) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.byType(MarcacionPage), findsOneWidget);
    expect(find.text('Dentro del área'), findsOneWidget);
    expect(find.text('Hora oficial de Bolivia'), findsOneWidget);
    final contextos = _pedidas('/movil/marcacion/contexto');

    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.text('Marca registrada'), findsOneWidget);
    expect(_pedidas('/movil/marcaciones'), 1);
    expect(_pedidas('/movil/marcacion/contexto'), greaterThan(contextos));

    await tester.tap(find.bySemanticsLabel('Volver'));
    await tester.pumpAndSettle();
    expect(find.byType(MarcacionPage), findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
    expect(_equipo.escuchas, 0);
  });

  testWidgets('respuesta perdida: se recupera sin reenviar', (tester) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    // El servidor guarda la marca, pero la respuesta no llega.
    _red.backend.interceptarSiguiente('POST', '/movil/marcaciones', (procesar) {
      procesar();
      throw StateError('respuesta perdida');
    });

    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.text('Tu marca sí se registró'), findsOneWidget);
    expect(_pedidas('/movil/marcaciones'), 1);
  });

  testWidgets('por confirmar: «Ver mis registros» abre Asistencias', (
    tester,
  ) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    _red.backend.interceptarSiguiente('POST', '/movil/marcaciones', (_) {
      _red.backend.interceptarSiguiente(
        'GET',
        '/movil/marcacion/contexto',
        (_) => throw StateError('sin red'),
      );
      throw StateError('respuesta perdida');
    });

    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.text('Por confirmar'), findsOneWidget);
    await tester.tap(find.text('Ver mis registros'));
    await tester.pumpAndSettle();
    expect(find.byType(MarcacionPage), findsNothing);
    expect(find.text('Registros'), findsOneWidget);
    expect(_equipo.escuchas, 0);
  });

  testWidgets('cerrar sesión con Marcar abierta: apaga todo y no pide más', (
    tester,
  ) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    final contextos = _pedidas('/movil/marcacion/contexto');
    final contenedor = ProviderScope.containerOf(
      tester.element(find.byType(KaisApp)),
    );
    await contenedor.read(sessionTokenProvider.notifier).cerrar();
    await tester.pumpAndSettle();
    expect(find.byType(MarcacionPage), findsNothing);
    expect(find.text('Iniciar sesión'), findsOneWidget);
    expect(_equipo.escuchas, 0);
    expect(_pedidas('/movil/marcacion/contexto'), contextos);
  });

  testWidgets('desde Asistencias se conserva la pestaña', (tester) async {
    await _entrar(tester);
    await tester.tap(find.text('Asistencias').last);
    await tester.pumpAndSettle();
    for (var i = 0; i < 3; i++) {
      await tester.tap(_boton);
      await tester.pumpAndSettle();
      expect(_equipo.escuchas, 1);
      await tester.tap(find.bySemanticsLabel('Volver'));
      await tester.pumpAndSettle();
      expect(_equipo.escuchas, 0);
      expect(find.text('Registros'), findsOneWidget);
    }
  });

  testWidgets('con Marcar abierta, volver renueva una vez y luego refresca', (
    tester,
  ) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.byType(MainShell, skipOffstage: false), findsOneWidget);
    final antes = _red.peticiones.length;

    await _segundoPlanoYVuelta(tester);

    final nuevas = [for (final p in _red.peticiones.skip(antes)) p.path];
    expect(nuevas.where((r) => r == '/auth/refresh'), hasLength(1));
    expect(nuevas, contains('/movil/marcacion/contexto'));
    expect(
      nuevas.indexOf('/auth/refresh'),
      lessThan(nuevas.indexOf('/movil/marcacion/contexto')),
    );
    expect(_equipo.escuchas, 1);
  });

  testWidgets('por enlace directo el shell queda debajo', (tester) async {
    await _entrar(tester);
    _router(tester).go(AppRoutes.marcar);
    await tester.pumpAndSettle();
    expect(find.byType(MarcacionPage), findsOneWidget);
    expect(find.byType(MainShell, skipOffstage: false), findsOneWidget);
    final antes = _pedidas('/auth/refresh');
    await _segundoPlanoYVuelta(tester);
    expect(_pedidas('/auth/refresh'), antes + 1);

    await tester.tap(find.bySemanticsLabel('Volver'));
    await tester.pumpAndSettle();
    expect(find.byType(MarcacionPage), findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
  });
}
