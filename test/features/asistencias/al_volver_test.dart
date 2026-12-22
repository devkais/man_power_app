/// Asistencias al volver a mostrarse, y su diseño, con la app completa.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/theme/theme_mode_controller.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_page.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/asistencias/presentation/widgets/marca_fila.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/inicio/presentation/inicio_page.dart';
import 'package:man_power_app/features/perfil/presentation/perfil_page.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';
import '../../support/reloj_negocio.dart';
import '../auth/login_harness.dart' show Registro;

const _reporte = '/mis-asistencias';
const _marcas = '/mis-asistencias/marcaciones';

ApiResponse _error(ApiResponse Function() _) =>
    const ApiResponse(400, '{"message":"Error"}');

class _App {
  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  late final red = Registro(backend);
  late final telefono = RelojDePrueba.instalar(telefono: backend.reloj.nowUtc);
  late String pendiente;

  Future<void> entrar(
    WidgetTester tester, {
    Size tamano = const Size(390, 844),
    double texto = 1,
  }) async {
    telefono;
    pendiente = backend
        .marcacion(1042)
        .sembrar(
          DateTime.utc(2026, 12, 8, 12),
          estado: 'PENDIENTE',
          motivos: ['PRECISION_BAJA'],
        );
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    tester.view.physicalSize = tamano;
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = texto;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await tester.pumpWidget(
      ProviderScope(
        retry: (_, _) => null,
        overrides: [
          ...appOverrides(
            prefs: prefs,
            config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
            info: const AppInfo(version: '1.0.7'),
          ),
          apiTransportProvider.overrideWithValue(red),
          equipoDePrueba(),
          tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
          localNotificationsProvider.overrideWithValue(
            const SilentLocalNotifications(),
          ),
        ],
        child: const KaisApp(),
      ),
    );
    await tester.pumpAndSettle();
    await login(tester, 'mgarcia');
  }

  Future<void> login(WidgetTester tester, String usuario) async {
    await tester.enterText(find.byType(TextField).at(0), usuario);
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await tester.ensureVisible(find.text('Iniciar sesión'));
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
  }

  void avanzar(Duration d) {
    telefono.avanzar(d);
    backend.reloj.avanzar(d);
  }

  void fallar(String ruta, {int veces = 10}) {
    for (var i = 0; i < veces; i++) {
      backend.interceptarSiguiente('GET', ruta, _error);
    }
  }

  /// Reportes pedidos del mes que empieza en [inicio].
  int delMes([String inicio = '2026-12-01']) =>
      red.de(_reporte).where((r) => r.query['fechaInicio'] == inicio).length;

  int get historial =>
      red.de(_marcas).where((r) => r.query['limit'] == '30').length;
}

ProviderContainer _c(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(KaisApp)));

/// Pestaña de la barra inferior.
Future<void> _ir(WidgetTester tester, String pestana) async {
  await tester.tap(find.text(pestana).last);
  await tester.pumpAndSettle();
}

/// Sale de Asistencias, pasa [d] y vuelve.
Future<void> _volverTras(WidgetTester tester, _App app, Duration d) async {
  await _ir(tester, 'Perfil');
  app.avanzar(d);
  await _ir(tester, 'Asistencias');
}

const _minuto = Duration(seconds: 60);
final _pagina = find.byType(AsistenciasPage);
Finder _en(Type pagina, Finder f) =>
    find.descendant(of: find.byType(pagina), matching: f);
final _boton = _en(
  AsistenciasPage,
  find.widgetWithText(PrimaryButton, 'Marcar asistencia'),
);

void main() {
  group('al volver a Asistencias', () {
    testWidgets('a los 59 s no consulta; a los 60 s sí', (tester) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      expect(app.delMes(), 1);
      await _volverTras(tester, app, const Duration(seconds: 59));
      expect(app.delMes(), 1);
      await _volverTras(tester, app, const Duration(seconds: 1));
      expect(app.delMes(), 2);
      // No se renueva la sesión por cambiar de pestaña.
      expect(app.red.de('/auth/refresh'), isEmpty);
    });

    testWidgets('una reconstrucción visual no consulta', (tester) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      app.avanzar(const Duration(minutes: 5));
      final antes = app.red.peticiones.length;
      _c(tester).read(themeModeProvider.notifier).setDark(true);
      await tester.pumpAndSettle();
      expect(app.red.peticiones, hasLength(antes));
    });

    testWidgets('la pendiente que RRHH aprobó se ve al volver, sin parpadeo', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      expect(find.text('1 en revisión'), findsOneWidget);
      await _ir(tester, 'Asistencias');
      await tester.tap(find.text('Marcaciones'));
      await tester.pumpAndSettle();
      expect(find.text('1 en revisión'), findsOneWidget);
      expect(find.text('En revisión'), findsOneWidget);

      await _ir(tester, 'Perfil');
      app.backend.marcacion(1042).resolver(app.pendiente, 'APROBADA');
      app.avanzar(_minuto);
      final espera = Completer<void>();
      app.backend.interceptarSiguiente('GET', _reporte, (procesar) async {
        await espera.future;
        return procesar();
      });
      await tester.tap(find.text('Asistencias').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(find.byType(MarcaFila), findsWidgets);
      espera.complete();
      await tester.pumpAndSettle();
      // Sigue en Marcaciones, ya resuelta.
      expect(find.text('1 en revisión'), findsNothing);
      expect(find.text('Aprobada por RRHH'), findsOneWidget);
      // Inicio no se contradice.
      await _ir(tester, 'Inicio');
      expect(find.text('1 en revisión'), findsNothing);
    });

    testWidgets('si la última falló se vuelve a pedir, sin borrar lo leído', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      app.fallar(_reporte, veces: 2);
      await _volverTras(tester, app, _minuto);
      expect(app.delMes(), 2);
      expect(find.text('Exigibles'), findsOneWidget);
      expect(find.text('No pudimos actualizar'), findsOneWidget);

      await _volverTras(tester, app, const Duration(seconds: 1));
      expect(app.delMes(), 3);
      expect(find.text('No pudimos actualizar'), findsNothing);
    });

    testWidgets('un 429 se respeta hasta que pasa su espera', (tester) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      for (var i = 0; i < 2; i++) {
        app.backend.interceptarSiguiente(
          'GET',
          _reporte,
          (_) =>
              const ApiResponse(429, '{"message":"x"}', {'retry-after': '120'}),
        );
      }
      await _volverTras(tester, app, _minuto);
      expect(app.delMes(), 2);
      await _volverTras(tester, app, const Duration(seconds: 90));
      expect(app.delMes(), 2);
      // Tampoco la recarga general sale a la red mientras tanto.
      _c(tester).read(refrescarAsistenciasProvider)();
      await tester.pumpAndSettle();
      expect(app.delMes(), 2);
      expect(find.text('Exigibles'), findsOneWidget);
      await _volverTras(tester, app, const Duration(seconds: 30));
      expect(app.delMes(), 3);
      expect(find.text('No pudimos actualizar'), findsNothing);
    });

    for (final (nombre, fallo, espera) in [
      ('sin red, 5xx…', const ApiResponse(500, '{}'), Duration.zero),
      (
        '429',
        const ApiResponse(429, '{}', {'retry-after': '40'}),
        const Duration(seconds: 40),
      ),
    ]) {
      testWidgets(
        'los registros de hoy incompletos ($nombre) se repiten al volver',
        (tester) async {
          final app = _App();
          for (var i = 0; i < 100; i++) {
            app.backend
                .marcacion(1042)
                .sembrar(DateTime.utc(2026, 12, 8, 4, i));
          }
          app.backend
            ..interceptarSiguiente('GET', _marcas, (procesar) => procesar())
            ..interceptarSiguiente('GET', _marcas, (_) => fallo);
          await app.entrar(tester);
          await _ir(tester, 'Asistencias');
          int deHoy() => app.red
              .de(_marcas)
              .where((r) => r.query['limit'] == '100')
              .length;
          expect(deHoy(), 2);
          if (espera > Duration.zero) {
            await _volverTras(tester, app, espera - const Duration(seconds: 1));
            await _ir(tester, 'Inicio');
            expect(deHoy(), 2);
          }
          await _volverTras(tester, app, const Duration(seconds: 1));
          // Los usa Inicio: oculta, su consulta espera a que se muestre.
          await _ir(tester, 'Inicio');
          expect(deHoy(), 4);
          // El mes, ya al día, no se vuelve a pedir.
          expect(app.delMes(), 1);
          await _volverTras(tester, app, const Duration(seconds: 1));
          expect(deHoy(), 4);
        },
      );
    }

    testWidgets('con la consulta aún en curso no se pide otra', (tester) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      await _ir(tester, 'Perfil');
      app.avanzar(_minuto);
      final espera = Completer<void>();
      for (var i = 0; i < 2; i++) {
        app.backend.interceptarSiguiente('GET', _reporte, (procesar) async {
          await espera.future;
          return procesar();
        });
      }
      await _ir(tester, 'Asistencias');
      expect(app.delMes(), 2);
      await _volverTras(tester, app, _minuto);
      expect(app.delMes(), 2);
      espera.complete();
      await tester.pumpAndSettle();
      expect(app.delMes(), 2);
    });

    testWidgets('volver del segundo plano recarga una sola vez', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      await _ir(tester, 'Perfil');
      app.avanzar(_minuto);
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
      await _ir(tester, 'Asistencias');
      expect(app.delMes(), 2);
      expect(app.red.de('/auth/refresh'), hasLength(1));
    });

    testWidgets('conserva el mes, la vista y la página del historial', (
      tester,
    ) async {
      final app = _App();
      for (var i = 0; i < 40; i++) {
        app.backend
            .marcacion(1042)
            .sembrar(DateTime.utc(2026, 11, 3 + i ~/ 4, 12 + i % 4));
      }
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      _c(tester)
          .read(mesAsistenciasProvider.notifier)
          .elegir(DateTime(2026, 11));
      await tester.pumpAndSettle();
      expect(app.delMes('2026-11-01'), 1);
      await tester.tap(find.text('Marcaciones'));
      await tester.pumpAndSettle();
      final siguiente = find.text('Siguiente');
      await tester.scrollUntilVisible(
        siguiente,
        300,
        scrollable: find
            .descendant(of: _pagina, matching: find.byType(Scrollable))
            .first,
      );
      await tester.ensureVisible(siguiente);
      await tester.pumpAndSettle();
      await tester.tap(siguiente);
      await tester.pumpAndSettle();
      expect(find.textContaining('Página 2 de'), findsOneWidget);
      final (reportes, historial) = (app.delMes('2026-11-01'), app.historial);

      await _volverTras(tester, app, _minuto);
      expect(app.delMes('2026-11-01'), reportes + 1);
      expect(app.historial, historial + 1);
      expect(app.red.de(_marcas).last.query['page'], '2');
      expect(find.textContaining('Página 2 de'), findsOneWidget);
    });

    testWidgets('otra cuenta empieza de cero', (tester) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      expect(find.text('Exigibles'), findsOneWidget);
      unawaited(_c(tester).read(authViewModelProvider.notifier).signOut());
      await tester.pumpAndSettle();
      app.fallar(_reporte);
      app.backend.auth
        ..bloquear('mgarcia', equipoDePruebaId)
        ..aprobar('jperez', equipoDePruebaId);
      await app.login(tester, 'jperez');
      // Ni Inicio ni Asistencias enseñan lo de la cuenta anterior.
      expect(find.text('Sin jornadas recientes'), findsNothing);
      expect(
        _en(InicioPage, find.text('Asistencias recientes')),
        findsOneWidget,
      );
      expect(find.text('No pudimos actualizar tu jornada'), findsOneWidget);
      await _ir(tester, 'Asistencias');
      expect(find.text('Exigibles'), findsNothing);
      expect(find.text('No pudimos actualizar'), findsNothing);
    });
  });

  group('diseño', () {
    testWidgets('el botón va bajo el resumen y sobre los segmentos', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      await _ir(tester, 'Asistencias');
      final boton = tester.getRect(_boton);
      for (final texto in ['Exigibles', '1 en revisión']) {
        expect(tester.getRect(find.text(texto)).bottom, lessThan(boton.top));
      }
      expect(
        tester.getRect(find.text('Marcaciones')).top,
        greaterThan(boton.bottom),
      );
      expect(find.byIcon(Icons.fingerprint_rounded), findsNothing);
      expect(
        find.descendant(
          of: _boton,
          matching: find.byIcon(Icons.smartphone_rounded),
        ),
        findsOneWidget,
      );
    });

    testWidgets('el botón está mientras carga y si el reporte falla', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      final espera = Completer<void>();
      app.backend.interceptarSiguiente('GET', _reporte, (procesar) async {
        await espera.future;
        return _error(procesar);
      });
      await tester.tap(find.text('Asistencias').last);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      final carga = find.byType(CircularProgressIndicator);
      expect(carga, findsOneWidget);
      expect(
        tester.getRect(carga).bottom,
        lessThan(tester.getRect(_boton).top),
      );
      espera.complete();
      await tester.pumpAndSettle();
      // El error se dice una sola vez, encima del botón.
      final reintentar = _en(AsistenciasPage, find.text('Reintentar'));
      expect(reintentar, findsOneWidget);
      expect(
        tester.getRect(reintentar).bottom,
        lessThan(tester.getRect(_boton).top),
      );
      // Reintentar con otro fallo no lanza nada; después se recupera.
      app.fallar(_reporte, veces: 2);
      await tester.tap(reintentar);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(reintentar);
      await tester.pumpAndSettle();
      expect(find.text('Exigibles'), findsOneWidget);
    });

    testWidgets('un registro repetido por ManPower se muestra dos veces', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      app.backend.interceptarSiguiente('GET', _marcas, (procesar) {
        final cuerpo = jsonDecode(procesar().body) as Map<String, dynamic>;
        final data = cuerpo['data'] as List<dynamic>;
        return ApiResponse(
          200,
          jsonEncode({
            ...cuerpo,
            'data': [data.first, data.first],
          }),
        );
      });
      await _ir(tester, 'Asistencias');
      await tester.tap(find.text('Marcaciones'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(MarcaFila), findsNWidgets(2));
    });

    testWidgets('sin marcas pendientes no aparece «en revisión»', (
      tester,
    ) async {
      final app = _App();
      await app.entrar(tester);
      app.backend.marcacion(1042).resolver(app.pendiente, 'RECHAZADA');
      await _ir(tester, 'Asistencias');
      expect(
        _en(AsistenciasPage, find.textContaining('en revisión')),
        findsNothing,
      );
    });

    testWidgets('Inicio: el botón cierra la tarjeta de Hoy y las recientes '
        'sobreviven a una recarga fallida', (tester) async {
      final app = _App();
      await app.entrar(tester);
      final boton = tester.getRect(
        find.widgetWithText(PrimaryButton, 'Marcar asistencia'),
      );
      expect(tester.getRect(find.text('Hoy')).bottom, lessThan(boton.top));
      expect(
        tester.getRect(find.text('Asistencias recientes')).top,
        greaterThan(boton.bottom),
      );
      final ayer = _en(InicioPage, find.textContaining('7 dic'));
      expect(ayer, findsWidgets);
      app.fallar(_reporte, veces: 1);
      _c(tester).read(refrescarAsistenciasProvider)();
      await tester.pumpAndSettle();
      expect(ayer, findsWidgets);
      expect(find.text('No pudimos actualizar'), findsOneWidget);
    });

    for (final (nombre, oscuro) in [('claro', false), ('oscuro', true)]) {
      testWidgets('320×568 con texto ×2 en modo $nombre: sin desbordes', (
        tester,
      ) async {
        final app = _App();
        await app.entrar(tester, tamano: const Size(320, 568), texto: 2);
        _c(tester).read(themeModeProvider.notifier).setDark(oscuro);
        await tester.pumpAndSettle();
        Future<void> recorrer(Type pagina) async {
          final lista = _en(pagina, find.byType(Scrollable)).first;
          for (var i = 0; i < 6; i++) {
            await tester.drag(lista, const Offset(0, -300));
            await tester.pumpAndSettle();
          }
          expect(tester.takeException(), isNull);
        }

        await recorrer(InicioPage);
        await _ir(tester, 'Asistencias');
        await recorrer(AsistenciasPage);
        await tester.drag(
          _en(AsistenciasPage, find.byType(Scrollable)).first,
          const Offset(0, 5000),
        );
        await tester.pumpAndSettle();
        await tester.scrollUntilVisible(
          find.text('Marcaciones'),
          100,
          scrollable: _en(AsistenciasPage, find.byType(Scrollable)).first,
        );
        // Por encima de la barra inferior.
        await Scrollable.ensureVisible(
          tester.element(find.text('Marcaciones')),
          alignment: 0.5,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Marcaciones'));
        await tester.pumpAndSettle();
        expect(find.byType(MarcaFila), findsWidgets);
        await recorrer(AsistenciasPage);
        await _ir(tester, 'Perfil');
        await recorrer(PerfilPage);

        // Y a medianoche sin red.
        app
          ..fallar(_reporte)
          ..fallar(_marcas)
          ..avanzar(const Duration(days: 1));
        _c(tester).read(businessDayProvider.notifier).check();
        await _ir(tester, 'Inicio');
        await recorrer(InicioPage);
      });
    }
  });
}
