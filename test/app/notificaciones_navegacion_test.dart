import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/app/router/app_router.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/ui.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_providers.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import 'package:man_power_app/features/perfil/domain/carga_recordatorio.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/login_harness.dart' show Registro;
import '../support/fake_api_backend.dart';
import '../support/fake_device_services.dart';
import '../support/fake_equipo.dart';

/// Id de `mgarcia` en el backend falso y el de otra cuenta.
final _propia = const CargaRecordatorio(3).codificar();
final _ajena = const CargaRecordatorio(4).codificar();

class _Notificaciones extends SilentLocalNotifications {
  /// Como el plugin: lo pulsado antes de escuchar se conserva.
  final pulsadas = StreamController<String>();

  @override
  Stream<String> get pulsaciones => pulsadas.stream;
}

class _App {
  _App({Duration latencia = Duration.zero})
    : backend = conEquipoAprobado(FakeApiBackend(latency: latencia));

  final FakeApiBackend backend;
  late final red = Registro(backend);
  final notificaciones = _Notificaciones();
  final token = MemoryTokenStorage();
  final equipo = FakeDeviceServices();

  /// Sesión guardada de `mgarcia` en el celular de las pruebas.
  Future<void> guardarSesion() =>
      token.write(backend.auth.iniciarEnEquipo(equipoDePruebaId));

  void pulsar([String? carga]) => notificaciones.pulsadas.add(carga ?? _propia);

  Future<void> abrir(WidgetTester tester) async {
    BusinessClock.nowUtc = () => backend.reloj.nowUtc;
    addTearDown(BusinessClock.reset);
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
          localNotificationsProvider.overrideWithValue(notificaciones),
          ...equipo.overrides,
        ],
        child: const KaisApp(),
      ),
    );
  }

  int get marcas => red.de('/movil/marcaciones').length;
}

Future<void> _entrar(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
  await tester.enterText(find.byType(TextField).at(1), 'secreto123');
  await tester.tap(find.text('Iniciar sesión'));
  await tester.pumpAndSettle();
}

Future<void> _volver(WidgetTester tester) async {
  await tester.tap(find.bySemanticsLabel('Cerrar').last);
  await tester.pumpAndSettle();
}

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
        .read(appRouterProvider);

final _marcar = find.byType(MarcarAsistenciaSheet);

void main() {
  testWidgets('app abierta: Marcar sobre Inicio, «atrás» vuelve a Inicio y no '
      'se apila', (tester) async {
    final app = _App();
    await app.guardarSesion();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Asistencias').last);
    await tester.pumpAndSettle();

    app.pulsar();
    await tester.pumpAndSettle();
    expect(_marcar, findsOneWidget);
    app.pulsar();
    await tester.pumpAndSettle();
    expect(_marcar, findsOneWidget);

    await _volver(tester);
    expect(_marcar, findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
    expect(_router(tester).canPop(), isFalse);
    // Pulsar el aviso nunca registra una marca.
    expect(app.marcas, 0);
  });

  testWidgets('con un formulario abierto: Marcar encima y el borrador sigue', (
    tester,
  ) async {
    final app = _App();
    await app.guardarSesion();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Viaje familiar');

    app.pulsar();
    await tester.pumpAndSettle();
    expect(_marcar.hitTestable(), findsOneWidget);
    await _volver(tester);
    expect(find.text('Viaje familiar'), findsOneWidget);
  });

  testWidgets('la sesión termina con Marcar sobre un formulario: solo queda '
      'el login y la otra sesión empieza limpia', (tester) async {
    final app = _App();
    await app.guardarSesion();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Viaje familiar');
    app.pulsar();
    await tester.pumpAndSettle();
    expect(_marcar.hitTestable(), findsOneWidget);

    app.backend.auth.bloquear('mgarcia', equipoDePruebaId);
    ProviderScope.containerOf(tester.element(_marcar))
        .invalidate(contextoMarcacionProvider);
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(_marcar, findsNothing);
    expect(find.text('Viaje familiar', skipOffstage: false), findsNothing);
    expect(app.equipo.escuchas, 0);

    app.backend.auth.aprobar('mgarcia', equipoDePruebaId);
    await _entrar(tester);
    expect(find.text('Hoy'), findsOneWidget);
    expect(_marcar, findsNothing);
    expect(find.text('Viaje familiar', skipOffstage: false), findsNothing);
  });

  testWidgets('en segundo plano: al pulsar abre Marcar', (tester) async {
    final app = _App();
    await app.guardarSesion();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    app.pulsar();
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pumpAndSettle();
    expect(_marcar, findsOneWidget);
    expect(app.marcas, 0);
  });

  testWidgets('arranque en frío: conserva el destino mientras restaura', (
    tester,
  ) async {
    final app = _App(latencia: const Duration(milliseconds: 500));
    await app.guardarSesion();
    app.pulsar();
    await app.abrir(tester);
    await tester.pump(const Duration(milliseconds: 100));
    expect(_marcar, findsNothing);

    await tester.pumpAndSettle();
    expect(_marcar, findsOneWidget);
    await _volver(tester);
    expect(find.text('Hoy'), findsOneWidget);
    expect(app.marcas, 0);
  });

  testWidgets('sin red al restaurar: se abre tras «Reintentar»', (
    tester,
  ) async {
    final app = _App();
    await app.guardarSesion();
    app.backend.interceptarSiguiente(
      'GET',
      '/auth/me',
      (_) => throw const SocketException('sin red'),
    );
    app.pulsar();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    expect(_marcar, findsNothing);

    await tester.tap(find.text('Reintentar'));
    await tester.pumpAndSettle();
    expect(_marcar, findsOneWidget);
  });

  testWidgets('sin red al restaurar e ir al login: se descarta', (
    tester,
  ) async {
    final app = _App();
    await app.guardarSesion();
    app.backend.interceptarSiguiente(
      'GET',
      '/auth/me',
      (_) => throw const SocketException('sin red'),
    );
    app.pulsar();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ir al inicio de sesión'));
    await tester.pumpAndSettle();
    await _entrar(tester);
    expect(find.text('Hoy'), findsOneWidget);
    expect(_marcar, findsNothing);
  });

  testWidgets('sesión vencida: va al login y no abre Marcar al entrar', (
    tester,
  ) async {
    final app = _App();
    await app.token.write('token-vencido');
    app.pulsar();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido'), findsOneWidget);

    await _entrar(tester);
    expect(find.text('Hoy'), findsOneWidget);
    expect(_marcar, findsNothing);
  });

  testWidgets('equipo bloqueado: va al login y no abre Marcar', (tester) async {
    final app = _App();
    await app.guardarSesion();
    app.backend.auth.bloquear('mgarcia', equipoDePruebaId);
    app.pulsar();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(_marcar, findsNothing);
    expect(app.marcas, 0);
  });

  testWidgets('empleado sin vínculo: se queda en Inicio', (tester) async {
    final app = _App();
    await app.guardarSesion();
    app.backend.auth.desvincular('mgarcia');
    app.pulsar();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    expect(find.byType(AvisoSinEmpleado), findsOneWidget);
    expect(_marcar, findsNothing);
  });

  testWidgets('notificación de otra cuenta u otro tipo: no abre nada', (
    tester,
  ) async {
    final app = _App();
    await app.guardarSesion();
    app.pulsar(_ajena);
    await app.abrir(tester);
    await tester.pumpAndSettle();
    for (final carga in [_ajena, 'otra-cosa', 'asistencia:abc']) {
      app.pulsar(carga);
      await tester.pumpAndSettle();
    }
    expect(find.text('Hoy'), findsOneWidget);
    expect(_marcar, findsNothing);
  });

  testWidgets('pulsada en el login: se descarta', (tester) async {
    final app = _App();
    await app.abrir(tester);
    await tester.pumpAndSettle();
    app.pulsar();
    await tester.pumpAndSettle();
    await _entrar(tester);
    expect(_marcar, findsNothing);
  });
}
