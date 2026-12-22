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
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/asistencias/presentation/widgets/detalle_jornada_sheet.dart';
import 'package:man_power_app/features/asistencias/presentation/widgets/marca_fila.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';

DateTime _bo(int hora, [int minuto = 0]) =>
    DateTime.utc(2026, 12, 8, hora + 4, minuto);

/// Empleado sin reloj vinculado con marcas del celular de todos los estados,
/// y la vigencia de la marcación móvil todavía no alcanzada.
Future<void> _abrir(
  WidgetTester tester, {
  void Function(FakeApiBackend backend)? preparar,
}) async {
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  addTearDown(BusinessClock.reset);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final backend = FakeApiBackend(
    dispositivoVinculado: false,
    vigenciaMarcacionMovil: DateTime.utc(2026, 12, 9),
  );
  backend.marcacion(1042)
    ..sembrar(_bo(7, 30))
    ..sembrar(_bo(8), estado: 'PENDIENTE', motivos: ['PRECISION_BAJA'])
    ..sembrar(_bo(9), estado: 'RECHAZADA', motivos: ['FUERA_DE_RADIO']);
  preparar?.call(backend);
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
          info: const AppInfo(version: '1.0.5'),
        ),
        apiTransportProvider.overrideWithValue(conEquipoAprobado(backend)),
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
  await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
  await tester.enterText(find.byType(TextField).at(1), 'secreto123');
  await tester.tap(find.text('Iniciar sesión'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Inicio, Asistencias y Perfil muestran la misma jornada con marcas del celular',
    (tester) async {
      await _abrir(tester);

      // Inicio: estimación identificada; la pendiente y la rechazada no suman.
      expect(find.textContaining('3h 30m'), findsOneWidget);
      expect(find.textContaining('estimadas'), findsOneWidget);
      expect(find.text('1 en revisión'), findsOneWidget);
      expect(find.text('1/4 marcas'), findsOneWidget);

      // Asistencias: sin aviso de dispositivo y con el contador de revisión.
      await tester.tap(find.text('Asistencias').last);
      await tester.pumpAndSettle();
      expect(find.textContaining('dispositivo de marcación'), findsNothing);
      expect(find.text('1 en revisión'), findsOneWidget);
      await tester.tap(find.text('Marcaciones'));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byType(MarcaFila),
          matching: find.byIcon(Icons.smartphone_rounded),
        ),
        findsNWidgets(3),
      );
      expect(find.text('En revisión'), findsOneWidget);
      expect(find.text('Rechazada'), findsOneWidget);
      expect(find.text('Válida'), findsOneWidget);
      for (final (estado, motivo) in [
        ('En revisión', 'Precisión GPS insuficiente'),
        ('Rechazada', 'Fuera del radio permitido'),
      ]) {
        expect(find.text(motivo), findsNothing);
        await tester.tap(find.text(estado));
        await tester.pumpAndSettle();
        expect(find.text(motivo), findsOneWidget);
      }

      // Perfil: la misma cuenta de marcas de hoy.
      await tester.tap(find.text('Perfil').last);
      await tester.pumpAndSettle();
      expect(find.text('1 marca'), findsOneWidget);
      expect(find.text('Hoy · 1 en revisión'), findsOneWidget);
    },
  );

  testWidgets('si no se leen los registros, ninguna pantalla afirma un cero', (
    tester,
  ) async {
    await _abrir(
      tester,
      preparar: (backend) {
        for (var i = 0; i < 10; i++) {
          backend.interceptarSiguiente(
            'GET',
            '/mis-asistencias/marcaciones',
            (_) => const ApiResponse(400, '{"message":"Error"}'),
          );
        }
      },
    );
    expect(find.text('No pudimos cargar tus marcas'), findsOneWidget);
    expect(find.textContaining('Sin marcar'), findsNothing);
    expect(find.textContaining('0h 00m'), findsNothing);

    await tester.tap(find.text('Perfil').last);
    await tester.pumpAndSettle();
    expect(find.text('0 marcas'), findsNothing);
  });

  testWidgets('medianoche sin red: ni Inicio ni Perfil muestran lo de ayer', (
    tester,
  ) async {
    late final FakeApiBackend red;
    await _abrir(
      tester,
      preparar: (backend) {
        red = backend;
        // Con lo de ayer oficial: así Perfil también tenía la jornada.
        backend.vigenciaMarcacionMovil = null;
      },
    );
    await tester.tap(find.text('Perfil').last);
    await tester.pumpAndSettle();
    expect(find.text('1 marca'), findsOneWidget);
    expect(find.text('Hoy · 1 en revisión'), findsOneWidget);

    for (final ruta in ['/mis-asistencias', '/mis-asistencias/marcaciones']) {
      for (var i = 0; i < 10; i++) {
        red.interceptarSiguiente(
          'GET',
          ruta,
          (_) => const ApiResponse(400, '{"message":"Error"}'),
        );
      }
    }
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 9, 15);
    ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
        .read(businessDayProvider.notifier)
        .check();
    await tester.pumpAndSettle();
    expect(find.text('1 marca'), findsNothing);
    expect(find.text('0 marcas'), findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
    // Jornada y marcas de hoy: desconocidas.
    expect(find.text('—'), findsNWidgets(2));

    await tester.tap(find.text('Inicio').last);
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsWidgets);
    expect(find.textContaining('3h 30m'), findsNothing);
    expect(find.textContaining('0h 00m'), findsNothing);
    expect(find.textContaining('Sin marcar'), findsNothing);
    expect(find.text('Sin marcas hoy'), findsNothing);
    // La tarjeta conserva su encabezado y su botón, con un aviso corto.
    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Mié 9 dic'), findsOneWidget);
    expect(find.text('—'), findsOneWidget);
    expect(find.text('No pudimos actualizar tu jornada'), findsOneWidget);
    expect(find.text('Marcar asistencia'), findsOneWidget);
  });

  testWidgets('la jornada de una cuenta no llega a la siguiente', (
    tester,
  ) async {
    late final FakeApiBackend red;
    await _abrir(tester, preparar: (backend) => red = backend);
    expect(find.textContaining('3h 30m'), findsOneWidget);
    unawaited(
      ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
          .read(authViewModelProvider.notifier)
          .signOut(),
    );
    await tester.pumpAndSettle();
    for (final ruta in ['/mis-asistencias', '/mis-asistencias/marcaciones']) {
      for (var i = 0; i < 10; i++) {
        red.interceptarSiguiente(
          'GET',
          ruta,
          (_) => const ApiResponse(400, '{"message":"Error"}'),
        );
      }
    }
    red.auth
      ..bloquear('mgarcia', equipoDePruebaId)
      ..aprobar('jperez', equipoDePruebaId);
    await tester.enterText(find.byType(TextField).at(0), 'jperez');
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await tester.tap(find.text('Iniciar sesión'));
    await tester.pumpAndSettle();
    expect(find.text('Inicio'), findsWidgets);
    expect(find.textContaining('3h 30m'), findsNothing);
    expect(find.text('No pudimos actualizar'), findsNothing);
    expect(find.text('Reintentar'), findsWidgets);
  });

  testWidgets('una recarga fallida de hoy lo avisa sin borrar la jornada', (
    tester,
  ) async {
    late final FakeApiBackend red;
    await _abrir(tester, preparar: (backend) => red = backend);
    red.interceptarSiguiente(
      'GET',
      '/mis-asistencias/marcaciones',
      (_) => const ApiResponse(400, '{"message":"Error"}'),
    );
    ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
        .read(refrescarAsistenciasProvider)();
    // Lo de hoy sigue en pantalla: ninguna animación de carga espera la red.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.textContaining('3h 30m'), findsOneWidget);
    expect(find.text('No pudimos actualizar'), findsOneWidget);
  });

  testWidgets('el detalle de hoy muestra la fuente y la marca en revisión', (
    tester,
  ) async {
    await _abrir(
      tester,
      preparar: (backend) => backend.vigenciaMarcacionMovil = null,
    );
    await tester.tap(find.text('1/4 marcas'));
    await tester.pumpAndSettle();
    final hoja = find.byType(DetalleJornadaSheet);
    expect(hoja, findsOneWidget);
    expect(
      find.descendant(of: hoja, matching: find.text('1 en revisión')),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: hoja,
        matching: find.byIcon(Icons.smartphone_rounded),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
