/// Escenarios del contrato que solo se ven con la app
/// completa sobre el backend falso: el resto está junto a su módulo (tabla en
/// README §13.3).
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../features/auth/login_harness.dart' show Registro;
import '../support/fake_api_backend.dart';
import '../support/fake_device_services.dart';
import '../support/fake_equipo.dart';
import '../support/reloj_negocio.dart';

class _EquipoConGpsSimulado extends FakeDeviceServices {
  @override
  UbicacionMarcacion posicion([Duration edad = Duration.zero]) {
    final real = super.posicion(edad);
    return UbicacionMarcacion(
      latitud: real.latitud,
      longitud: real.longitud,
      precisionMetros: real.precisionMetros,
      recibidaEn: real.recibidaEn,
      edadAlRecibir: edad,
      simulada: true,
    );
  }
}

/// Retiene las respuestas del envío de la marca hasta que la prueba quiera.
class _Retenedor implements ApiTransport {
  _Retenedor(this.backend);

  final ApiTransport backend;
  Completer<void>? marca;

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    final respuesta = await backend.send(request);
    if (request.path == '/movil/marcaciones') await marca?.future;
    return respuesta;
  }
}

/// Cuenta los cambios de estado de cualquier provider.
final class _Cambios extends ProviderObserver {
  final nombres = <String>[];

  @override
  void didUpdateProvider(
    ProviderObserverContext context,
    Object? previousValue,
    Object? newValue,
  ) => nombres.add('${context.provider}');
}

class _App {
  _App({FakeDeviceServices? equipo, Duration adelanto = Duration.zero})
    : equipo = equipo ?? FakeDeviceServices() {
    telefono = RelojDePrueba.instalar(
      telefono: backend.reloj.nowUtc.add(adelanto),
    );
    addTearDown(BusinessClock.reset);
    // El servidor arma la cadena con el cuerpo recibido: si la app firmara otra
    // cosa, ninguna marca de estas pruebas se aceptaría.
    backend.marcacion(1042).firmaValida = (cadena, firma) =>
        firma == FakeDeviceServices.firmaDe(cadena);
  }

  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  late final red = Registro(backend);
  late final retenedor = _Retenedor(red);
  late final RelojDePrueba telefono;
  final token = MemoryTokenStorage();
  final cambios = _Cambios();
  final FakeDeviceServices equipo;

  Future<void> abrir(WidgetTester tester) async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    // Cada apertura es un proceso nuevo: solo sobrevive lo guardado.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(
      ProviderScope(
        key: UniqueKey(),
        retry: reintentoLectura,
        observers: [cambios],
        overrides: [
          ...appOverrides(
            prefs: prefs,
            config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
            info: const AppInfo(version: '1.0.7'),
          ),
          apiTransportProvider.overrideWithValue(retenedor),
          equipoDePrueba(),
          tokenStorageProvider.overrideWithValue(token),
          localNotificationsProvider.overrideWithValue(
            const SilentLocalNotifications(),
          ),
          ...equipo.overrides,
        ],
        child: const KaisApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> entrar(WidgetTester tester) async {
    await abrir(tester);
    await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
  }

  int get envios => red.de('/movil/marcaciones').length;

  Map<String, dynamic> get ultimaMarca =>
      backend.marcacion(1042).registros.last;
}

/// El de la hoja si está abierta (va encima); si no, el de Inicio.
Finder get _boton =>
    find.widgetWithText(PrimaryButton, 'Marcar asistencia').last;

Future<void> _tocarBoton(WidgetTester tester) async {
  await tester.tap(_boton);
  await tester.pumpAndSettle();
}

/// De Inicio a Marcar y pulsar.
Future<void> _marcar(WidgetTester tester) async {
  await _tocarBoton(tester);
  await _tocarBoton(tester);
}

void _ciclo(WidgetTester tester, List<AppLifecycleState> estados) {
  for (final s in estados) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
}

const _ocultar = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const _mostrar = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

void main() {
  testWidgets('escenario 4: el servidor exige integridad → PENDIENTE', (
    tester,
  ) async {
    final app = _App();
    app.backend.marcacion(1042).exigeIntegridad = true;
    await app.entrar(tester);
    await _marcar(tester);
    expect(app.ultimaMarca['estado'], 'PENDIENTE');
    expect(app.ultimaMarca['motivos'], ['INTEGRIDAD_NO_DISPONIBLE']);
    expect(find.textContaining('Marca enviada a revisión'), findsOneWidget);
  });

  testWidgets('el contexto no pide biometría: se exige igual y se declara', (
    tester,
  ) async {
    final app = _App();
    expect(app.backend.marcacion(1042).biometriaRequerida, 'NINGUNA');
    await app.entrar(tester);
    await _marcar(tester);
    expect(app.equipo.biometrias, 1);
    final cuerpo = app.red.de('/movil/marcaciones').single.body! as Map;
    expect(cuerpo['verificacionBiometrica'], 'LOCAL');
    expect(cuerpo, isNot(contains('tokenIntegridad')));
    expect(app.ultimaMarca['estado'], 'VALIDA');
  });

  testWidgets('celular sin huella ni rostro: no se envía nada', (tester) async {
    final app = _App(
      equipo: FakeDeviceServices()
        ..biometriaDa = ResultadoBiometria.noDisponible,
    );
    await app.entrar(tester);
    await _marcar(tester);
    expect(
      find.text('Activa la huella o el rostro en Ajustes para marcar.'),
      findsOneWidget,
    );
    expect(app.envios, 0);
  });

  testWidgets('escenario 5: precisión insuficiente → PENDIENTE', (
    tester,
  ) async {
    final app = _App(equipo: FakeDeviceServices()..precision = 80);
    await app.entrar(tester);
    await _tocarBoton(tester);
    // Se espera un momento a que el GPS mejore; después se puede marcar igual.
    await tester.pump(const Duration(seconds: 5));
    await _tocarBoton(tester);
    expect(app.ultimaMarca['estado'], 'PENDIENTE');
    expect(app.ultimaMarca['motivos'], ['PRECISION_BAJA']);
    expect(find.textContaining('Marca enviada a revisión'), findsOneWidget);
  });

  testWidgets('escenario 6: lejos de la sucursal no se puede enviar', (
    tester,
  ) async {
    // Unos 420 m al norte.
    final app = _App(
      equipo: FakeDeviceServices()..latitud = -17.7833 + 420 / 111195,
    );
    await app.entrar(tester);
    await _marcar(tester);
    expect(find.textContaining('Acércate para marcar'), findsOneWidget);
    expect(app.envios, 0);
  });

  testWidgets('escenario 6: la sucursal cambió entre medias → RECHAZADA', (
    tester,
  ) async {
    final app = _App();
    await app.entrar(tester);
    await _tocarBoton(tester);
    final sucursal = app.backend.marcacion(1042);
    app.backend.interceptarSiguiente('POST', '/movil/marcaciones', (procesar) {
      sucursal.geocercas = [
        {...sucursal.geocercas.single, 'latitud': -17.7833 + 420 / 111195},
      ];
      return procesar();
    });
    await _tocarBoton(tester);
    expect(app.ultimaMarca['estado'], 'RECHAZADA');
    expect(app.ultimaMarca['motivos'], ['FUERA_DE_RADIO']);
    expect(find.textContaining('estás a 420 m'), findsWidgets);
    expect(find.textContaining('Marca registrada a las'), findsNothing);
  });

  testWidgets('escenario 10: dos marcas seguidas → la segunda no se guarda', (
    tester,
  ) async {
    final app = _App();
    await app.entrar(tester);
    await _marcar(tester);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    await _marcar(tester);
    expect(app.envios, 2);
    expect(app.backend.marcacion(1042).registros, hasLength(1));
    expect(
      find.text('Ya registraste una marca hace un momento.'),
      findsOneWidget,
    );
  });

  testWidgets('una noche suspendida con Marcar abierta: lo de ayer no parece '
      'de hoy', (tester) async {
    final app = _App();
    await app.entrar(tester);
    await _marcar(tester);
    expect(find.textContaining('Marca registrada a las'), findsOneWidget);

    _ciclo(tester, _ocultar);
    await tester.pump();
    const noche = Duration(hours: 20);
    app.telefono.suspender(noche);
    app.backend.reloj.avanzar(noche);
    _ciclo(tester, _mostrar);
    await tester.pumpAndSettle();

    expect(find.textContaining('Marca registrada a las'), findsNothing);
    expect(find.text('Sin marcas hoy').hitTestable(), findsOneWidget);
    await _tocarBoton(tester);
    expect(app.backend.marcacion(1042).registros, hasLength(2));
    expect(app.ultimaMarca['motivos'], isEmpty);
  });

  testWidgets('escenario 7: ubicación simulada detectada → RECHAZADA', (
    tester,
  ) async {
    final app = _App(equipo: _EquipoConGpsSimulado());
    await app.entrar(tester);
    await _marcar(tester);
    expect(app.ultimaMarca['estado'], 'RECHAZADA');
    expect(app.ultimaMarca['motivos'], ['UBICACION_SIMULADA']);
    expect(find.textContaining('ubicación simulada'), findsWidgets);
  });

  testWidgets('escenario 9: teléfono adelantado diez minutos → revisión por '
      'desfase', (tester) async {
    final app = _App(adelanto: const Duration(minutes: 10));
    await app.entrar(tester);
    await _marcar(tester);
    // Se envía la hora real del teléfono, sin corregirla con la del servidor.
    final cuerpo = app.red.de('/movil/marcaciones').single.body! as Map;
    expect(
      DateTime.parse(cuerpo['fechaHoraTelefono'] as String),
      app.telefono.telefono,
    );
    expect(app.ultimaMarca['estado'], 'PENDIENTE');
    expect(app.ultimaMarca['motivos'], ['HORA_TELEFONO_DESFASADA']);
  });

  testWidgets('cerrar la app a mitad de un envío no lo repite al volver', (
    tester,
  ) async {
    final app = _App();
    await app.entrar(tester);
    await _tocarBoton(tester);
    app.retenedor.marca = Completer<void>();
    await tester.tap(_boton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(app.envios, 1);

    // El proceso muere sin recibir la respuesta y la app se abre de nuevo.
    await app.abrir(tester);
    await _tocarBoton(tester);
    expect(app.envios, 1);
    expect(app.backend.marcacion(1042).registros, hasLength(1));
    // Se ve la marca que el servidor sí guardó.
    expect(
      find.bySemanticsLabel(RegExp('Última marca.*Celular')),
      findsWidgets,
    );
  });

  testWidgets('renovación durante una marcación: un solo envío', (
    tester,
  ) async {
    final app = _App();
    await app.entrar(tester);
    await _tocarBoton(tester);
    app.retenedor.marca = Completer<void>();
    await tester.tap(_boton);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final anterior = await app.token.read();

    _ciclo(tester, [..._ocultar, ..._mostrar]);
    await tester.pump(const Duration(milliseconds: 50));
    expect(app.red.de('/auth/refresh'), hasLength(1));
    expect(await app.token.read(), isNot(anterior));

    app.retenedor.marca!.complete();
    await tester.pumpAndSettle();
    expect(app.envios, 1);
    expect(find.textContaining('Marca registrada a las'), findsOneWidget);
  });

  testWidgets('en reposo no hay consultas repetidas ni cambios globales cada '
      'segundo', (tester) async {
    final app = _App();
    await app.entrar(tester);
    final peticiones = app.red.peticiones.length;
    app.cambios.nombres.clear();
    for (var i = 0; i < 30; i++) {
      app.telefono.avanzar(const Duration(seconds: 1));
      app.backend.reloj.avanzar(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(app.red.peticiones, hasLength(peticiones));
    expect(app.cambios.nombres, isEmpty);
  });
}
