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
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../support/fake_api_backend.dart';
import '../../../support/fake_device_services.dart';
import '../../../support/fake_equipo.dart';
import '../../../support/reloj_negocio.dart';
import '../../auth/login_harness.dart' show Registro;

late Registro _red;
late RelojDePrueba _telefono;
late FakeDeviceServices _equipo;

int _pedidas(String ruta) => _red.de(ruta).length;

/// La app completa con el backend falso, ya dentro de Inicio.
Future<void> _entrar(WidgetTester tester) async {
  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  // La hora del teléfono coincide con la del servidor de pruebas.
  _telefono = RelojDePrueba.instalar(telefono: backend.reloj.nowUtc);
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

/// El de la hoja si está abierta (va encima); si no, el de la pestaña.
Finder get _boton =>
    find.widgetWithText(PrimaryButton, 'Marcar asistencia').last;

final _hoja = find.byType(MarcarAsistenciaSheet);

GoRouter _router(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
        .read(appRouterProvider);

void main() {
  testWidgets('marca desde Inicio de punta a punta', (tester) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.byType(MarcarAsistenciaSheet), findsOneWidget);
    expect(find.bySemanticsLabel('Dentro del área'), findsOneWidget);
    expect(find.textContaining('Hora provisional'), findsNothing);
    expect(_pedidas('/movil/marcaciones'), 0, reason: 'abrir no marca');
    final contextos = _pedidas('/movil/marcacion/contexto');
    final reportes = _pedidas('/mis-asistencias');

    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.textContaining('Marca registrada a las'), findsOneWidget);
    expect(_pedidas('/movil/marcaciones'), 1);
    expect(_pedidas('/movil/marcacion/contexto'), greaterThan(contextos));
    expect(
      _pedidas('/mis-asistencias'),
      greaterThan(reportes),
      reason: 'Inicio se actualiza sin esperar al minuto de vigencia',
    );

    await tester.tap(find.bySemanticsLabel('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(MarcarAsistenciaSheet), findsNothing);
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
    expect(find.textContaining('Marca registrada a las'), findsOneWidget);
    expect(_pedidas('/movil/marcaciones'), 1);
  });

  testWidgets('por confirmar: los registros se ven en la hoja', (tester) async {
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
    expect(_hoja, findsOneWidget);
    expect(find.text('Mis registros'), findsOneWidget);
    expect(find.text('Sin marcas del celular'), findsOneWidget);
    expect(find.text('Registros'), findsNothing, reason: 'sigue en Inicio');
  });

  testWidgets('429 al comprobar: respeta la espera y luego se aclara', (
    tester,
  ) async {
    await _entrar(tester);
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    const registros = '/mis-asistencias/marcaciones';
    // La última marca de hoy es de otro origen: hay que mirar el historial.
    _red.backend.interceptarSiguiente('POST', '/movil/marcaciones', (_) {
      _red.backend.interceptarSiguiente(
        'GET',
        registros,
        (_) => const ApiResponse(429, '{"message":"x"}', {'retry-after': '90'}),
      );
      throw StateError('respuesta perdida');
    });
    await tester.tap(_boton);
    await tester.pumpAndSettle();
    expect(find.text('Por confirmar'), findsOneWidget);
    final pedidas = _pedidas(registros);

    await tester.tap(find.text('Ver mis registros'));
    await tester.pumpAndSettle();
    expect(find.text('No pudimos cargar tus registros.'), findsOneWidget);
    await tester.tap(find.text('Comprobar de nuevo'));
    await tester.pumpAndSettle();
    expect(find.text('Comprobar de nuevo'), findsOneWidget);
    expect(_pedidas(registros), pedidas, reason: 'dura la espera del 429');

    _telefono.avanzar(const Duration(seconds: 90));
    _red.backend.reloj.avanzar(const Duration(seconds: 90));
    await tester.tap(find.text('Comprobar de nuevo'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Tu marca no se registró'), findsOneWidget);
    expect(_pedidas('/movil/marcaciones'), 1);
  });

  testWidgets('se cierra con la X, atrás, la barrera y arrastrando', (
    tester,
  ) async {
    await _entrar(tester);
    final cierres = <String, Future<void> Function()>{
      'X': () => tester.tap(find.bySemanticsLabel('Cerrar')),
      'atrás': () => tester.binding.handlePopRoute(),
      'barrera': () => tester.tapAt(const Offset(195, 60)),
      'arrastre': () => tester.fling(_hoja, const Offset(0, 500), 2000),
    };
    for (final MapEntry(key: forma, value: cerrar) in cierres.entries) {
      await tester.tap(_boton);
      await tester.pumpAndSettle();
      expect(_hoja, findsOneWidget, reason: forma);
      await cerrar();
      await tester.pumpAndSettle();
      expect(_hoja, findsNothing, reason: forma);
      expect(_router(tester).canPop(), isFalse, reason: forma);
      expect(find.text('Hoy'), findsOneWidget, reason: forma);
      expect(_equipo.escuchas, 0, reason: forma);
    }
  });

  testWidgets('doble pulsación: una sola hoja, igual que las demás', (
    tester,
  ) async {
    await _entrar(tester);
    final boton = tester.widget<PrimaryButton>(_boton);
    boton.onPressed!();
    await tester.pump();
    boton.onPressed!();
    await tester.pumpAndSettle();
    expect(_hoja, findsOneWidget);
    final ruta =
        ModalRoute.of(tester.element(_hoja))! as ModalBottomSheetRoute<void>;
    final tema = Theme.of(tester.element(_hoja)).bottomSheetTheme;
    expect(ruta.barrierColor, tema.modalBarrierColor);
    expect(ruta.useSafeArea && ruta.isScrollControlled, isTrue);
    expect(ruta.isDismissible && ruta.enableDrag, isTrue);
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
    expect(find.byType(MarcarAsistenciaSheet), findsNothing);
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
      await tester.tap(find.bySemanticsLabel('Cerrar'));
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
    expect(find.byType(MarcarAsistenciaSheet), findsOneWidget);
    expect(find.byType(MainShell, skipOffstage: false), findsOneWidget);
    final antes = _pedidas('/auth/refresh');
    await _segundoPlanoYVuelta(tester);
    expect(_pedidas('/auth/refresh'), antes + 1);

    await tester.tap(find.bySemanticsLabel('Cerrar'));
    await tester.pumpAndSettle();
    expect(find.byType(MarcarAsistenciaSheet), findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
  });
}
