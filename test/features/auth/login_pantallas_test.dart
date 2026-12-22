import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/auth/public/providers.dart';

import 'login_harness.dart';

Future<void> _abrirApp(
  WidgetTester tester,
  Celular celular, {
  Brightness brillo = Brightness.light,
  double escala = 1,
  double ancho = 390,
  bool animaciones = false,
}) async {
  tester.view.physicalSize = Size(ancho * 3, 2532);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final sistema = tester.platformDispatcher;
  sistema.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
    disableAnimations: !animaciones,
  );
  sistema.platformBrightnessTestValue = brillo;
  sistema.textScaleFactorTestValue = escala;
  addTearDown(sistema.clearAllTestValues);
  await tester.pumpWidget(
    ProviderScope(
      retry: reintentoLectura,
      overrides: await celular.overrides(),
      child: const KaisApp(),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tocar(WidgetTester tester, String texto) async {
  await tester.ensureVisible(find.text(texto));
  await tester.tap(find.text(texto));
  await tester.pumpAndSettle();
}

Future<void> _enviarCredenciales(WidgetTester tester) async {
  await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
  await tester.enterText(find.byType(TextField).at(1), 'secreto123');
  await _tocar(tester, 'Iniciar sesión');
}

Future<void> _entrarAprobado(WidgetTester tester, Celular celular) async {
  await _enviarCredenciales(tester);
  celular.backend.auth.aprobar('mgarcia', celular.installationId);
  await _tocar(tester, 'Reintentar acceso');
}

/// Segundo plano completo y regreso.
Future<void> _irYVolver(WidgetTester tester, {bool asentar = true}) async {
  for (final estado in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(estado);
  }
  if (asentar) {
    await tester.pumpAndSettle();
  } else {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// Cada consulta GET (ruta y parámetros) hecha desde la petición [desde].
List<String> _consultas(Celular celular, int desde) => [
  for (final p in celular.red.peticiones.skip(desde))
    if (p.method == 'GET') '${p.path} ${p.query}',
];

String _textoDe(WidgetTester tester, int campo) =>
    tester.widget<TextField>(find.byType(TextField).at(campo)).controller!.text;

final _logo = find.bySemanticsLabel('Logo de KAIS');

void main() {
  for (final escala in [1.0, 2.0]) {
    testWidgets('el logo del aviso está donde el de Inicio (texto ×$escala)', (
      tester,
    ) async {
      final celular = Celular();
      await _abrirApp(tester, celular, escala: escala);
      final enLogin = tester.getRect(_logo);
      await _enviarCredenciales(tester);
      final enAviso = tester.getRect(_logo);
      expect(enAviso.width, lessThan(enLogin.width));
      expect(enAviso.bottom, lessThan(enLogin.top));

      celular.backend.auth.aprobar('mgarcia', celular.installationId);
      await _tocar(tester, 'Reintentar acceso');
      expect(tester.getRect(_logo), enAviso);
    });
  }

  testWidgets('el logo viaja al encabezado y vuelve; el reloj no se detiene', (
    tester,
  ) async {
    Rect logo() => tester.getRect(find.byType(Image));
    // Cuadro a cuadro: con el reloj en marcha nunca se asienta.
    Future<List<Rect>> viaje() async => [
      for (var i = 0; i < 80; i++)
        await tester.pump(const Duration(milliseconds: 16)).then((_) => logo()),
    ];
    final celular = Celular();
    await _abrirApp(tester, celular, animaciones: true);
    final centro = logo();
    await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iniciar sesión'));

    final ida = await viaje();
    final encabezado = ida.last;
    expect(encabezado.size, const Size(56, 32));
    // Sale de donde estaba, sin un cuadro suelto en el destino, y solo avanza.
    expect(ida.first.center, offsetMoreOrLessEquals(centro.center, epsilon: 1));
    for (var i = 1; i < ida.length; i++) {
      expect(ida[i].top, lessThanOrEqualTo(ida[i - 1].top + 0.01));
      expect(ida[i].width, lessThanOrEqualTo(ida[i - 1].width + 0.01));
    }
    expect(ida.where((r) => r.width < 239 && r.width > 57), isNotEmpty);
    expect(find.text('Celular pendiente'), findsOneWidget);
    await tester.pump(const Duration(seconds: 10));
    expect(tester.hasRunningAnimations, isTrue);

    await tester.tap(find.text('Cambiar cuenta'));
    final vuelta = await viaje();
    expect(vuelta.first.center.dy, lessThan(centro.top));
    expect(vuelta.last, centro);
    await tester.pumpAndSettle();
  });

  testWidgets('el logo da la vuelta desde donde va, sin saltos', (
    tester,
  ) async {
    Rect logo() => tester.getRect(find.byType(Image));
    final celular = Celular();
    await _abrirApp(tester, celular, animaciones: true);
    final centro = logo();
    await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Iniciar sesión'));

    var ultimo = logo();
    while (ultimo.width > 150) {
      await tester.pump(const Duration(milliseconds: 16));
      ultimo = logo();
    }
    await tester.tap(find.text('Cambiar cuenta'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 16));
    expect((logo().center - ultimo.center).distance, lessThan(12));
    await tester.pumpAndSettle();
    expect(logo(), centro);
  });

  testWidgets('el reintento dice que verifica y que sigue pendiente', (
    tester,
  ) async {
    const sigue = 'Tu celular sigue pendiente de aprobación.';
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _enviarCredenciales(tester);
    expect(find.text(sigue), findsNothing);

    final respuesta = Completer<void>();
    celular.backend.interceptarSiguiente('POST', '/auth/login', (
      procesar,
    ) async {
      await respuesta.future;
      return procesar();
    });
    await tester.tap(find.text('Reintentar acceso'));
    // Sin animaciones el icono no gira: aun así se asienta.
    await tester.pumpAndSettle();
    expect(find.text('Verificando…'), findsOneWidget);
    expect(find.text('Celular pendiente'), findsOneWidget);
    respuesta.complete();
    await tester.pumpAndSettle();
    expect(find.text(sigue), findsOneWidget);
    expect(find.text('Reintentar acceso'), findsOneWidget);

    // Otra cuenta empieza de cero.
    await _tocar(tester, 'Cambiar cuenta');
    await _enviarCredenciales(tester);
    expect(find.text(sigue), findsNothing);
  });

  for (final (nombre, brillo, escala) in [
    ('claro', Brightness.light, 1.0),
    ('oscuro con texto ampliado', Brightness.dark, 2.0),
  ]) {
    testWidgets('pendiente → aprobado → entra ($nombre)', (tester) async {
      final celular = Celular();
      await _abrirApp(tester, celular, brillo: brillo, escala: escala);
      await _enviarCredenciales(tester);

      expect(find.text('Celular pendiente'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      // Texto breve a la vista; el lector de pantalla dice además qué hacer.
      expect(find.text('Espera la aprobación de RRHH.'), findsOneWidget);
      expect(
        find.bySemanticsLabel(RegExp('Cuando te avisen, reintenta el acceso')),
        findsOneWidget,
      );

      // Sin aprobación sigue ahí: nada se reintenta solo.
      await tester.pump(const Duration(minutes: 10));
      expect(celular.red.de('/auth/login'), hasLength(1));
      await _tocar(tester, 'Reintentar acceso');
      expect(find.text('Celular pendiente'), findsOneWidget);

      // Un fallo del reintento se explica en la misma pantalla.
      celular.backend.interceptarSiguiente(
        'POST',
        '/auth/login',
        (_) => throw const NetworkException(),
      );
      await _tocar(tester, 'Reintentar acceso');
      expect(find.text(const NetworkException().message), findsOneWidget);
      expect(find.text('Celular pendiente'), findsOneWidget);

      expect(tester.takeException(), isNull);

      celular.backend.auth.aprobar('mgarcia', celular.installationId);
      await _tocar(tester, 'Reintentar acceso');
      expect(find.text('Hoy'), findsOneWidget);
    });

    testWidgets('bloqueado y cambiar cuenta ($nombre)', (tester) async {
      final celular = Celular();
      await _abrirApp(tester, celular, brillo: brillo, escala: escala);
      await _enviarCredenciales(tester);
      celular.backend.auth.bloquear('mgarcia', celular.installationId);
      await _tocar(tester, 'Reintentar acceso');

      expect(find.text('Celular bloqueado'), findsOneWidget);
      expect(
        find.text('Este celular ya no está habilitado. Contacta a RRHH.'),
        findsOneWidget,
      );
      await _tocar(tester, 'Cambiar cuenta');
      expect(_textoDe(tester, 0), isEmpty);
      expect(_textoDe(tester, 1), isEmpty);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cambiar cuenta desde pendiente limpia las credenciales', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _enviarCredenciales(tester);
    await _tocar(tester, 'Cambiar cuenta');
    expect(_textoDe(tester, 0), isEmpty);
    expect(_textoDe(tester, 1), isEmpty);
  });

  testWidgets('usuario sin empleado: entra con un aviso claro', (tester) async {
    final celular = Celular();
    celular.backend.auth.desvincular('mgarcia');
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);

    expect(
      find.textContaining('no está vinculado a un empleado'),
      findsWidgets,
    );
    for (final pestana in ['Vacaciones', 'Asistencias', 'Perfil', 'Inicio']) {
      await tester.tap(find.bySemanticsLabel(pestana).first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: pestana);
    }
  });

  testWidgets('un formulario de vacaciones abierto conserva su borrador', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Viaje familiar');
    await tester.pumpAndSettle();

    // Perder el foco un momento no renueva.
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();
    expect(celular.red.de('/auth/refresh'), isEmpty);

    final consultas = celular.red.de('/vacaciones/mis-solicitudes').length;
    final token = await celular.token.read();
    await _irYVolver(tester);

    expect(celular.red.de('/auth/refresh'), hasLength(1));
    expect(await celular.token.read(), isNot(token));
    // Se recargaron las consultas en uso, una sola vez.
    expect(
      celular.red.de('/vacaciones/mis-solicitudes'),
      hasLength(consultas + 1),
    );
    expect(find.text('Viaje familiar'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('si al volver el celular está bloqueado, va al login', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    celular.backend.auth.bloquear('mgarcia', celular.installationId);
    await _irYVolver(tester);
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(
      find.text('Este celular ya no está habilitado. Contacta a RRHH.'),
      findsOneWidget,
    );
  });

  testWidgets('al volver al día siguiente ninguna consulta sale dos veces', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    final desde = celular.red.peticiones.length;

    // El teléfono pasó la noche en segundo plano.
    celular.backend.reloj.avanzar(const Duration(days: 1));
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 9, 15);
    await _irYVolver(tester);

    expect(celular.red.peticiones[desde].path, '/auth/refresh');
    expect(celular.red.de('/auth/refresh'), hasLength(1));
    final consultas = _consultas(celular, desde);
    expect(
      consultas.toSet(),
      hasLength(consultas.length),
      reason: '$consultas',
    );
    expect(
      consultas.where((c) => c.contains('fechaFin: 2026-12-09')),
      isNotEmpty,
    );
    expect(consultas.where((c) => c.contains('fechaFin: 2026-12-08')), isEmpty);
  });

  testWidgets('dos regresos seguidos comparten renovación y recarga', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    final desde = celular.red.peticiones.length;
    final respuesta = Completer<void>();
    celular.backend.interceptarSiguiente('POST', '/auth/refresh', (
      procesar,
    ) async {
      await respuesta.future;
      return procesar();
    });
    await _irYVolver(tester, asentar: false);
    await _irYVolver(tester, asentar: false);
    // Mientras se renueva, nada sale con el token anterior.
    expect(_consultas(celular, desde), isEmpty);
    respuesta.complete();
    await tester.pumpAndSettle();
    expect(celular.red.de('/auth/refresh'), hasLength(1));
    final consultas = _consultas(celular, desde);
    expect(consultas, isNotEmpty);
    expect(
      consultas.toSet(),
      hasLength(consultas.length),
      reason: '$consultas',
    );
  });

  testWidgets('renueva al volver aunque otra página tape las pestañas', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    final contexto = tester.element(find.text('Hoy'));
    unawaited(
      Navigator.of(contexto, rootNavigator: true).push(
        MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Encima')),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Hoy'), findsNothing);
    await _irYVolver(tester);
    expect(celular.red.de('/auth/refresh'), hasLength(1));
    expect(find.text('Encima'), findsOneWidget);
  });

  testWidgets('sin red al volver: conserva la sesión y la pantalla', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    final token = await celular.token.read();
    celular.backend.interceptarSiguiente(
      'POST',
      '/auth/refresh',
      (_) => throw const NetworkException(),
    );
    await _irYVolver(tester);
    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Bienvenido'), findsNothing);
    expect(await celular.token.read(), token);
    expect(tester.takeException(), isNull);
  });

  testWidgets('un permiso retirado al renovar bloquea el formulario abierto', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones').first);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Viaje familiar');
    await tester.pumpAndSettle();
    final antes = tester
        .widgetList<PrimaryButton>(find.byType(PrimaryButton))
        .last;
    expect(antes.onPressed, isNotNull);

    celular.backend.auth.cambiarPermisos('mgarcia', [
      'vacaciones.personales.ver',
    ]);
    await _irYVolver(tester);

    expect(find.text('Viaje familiar'), findsOneWidget);
    expect(find.textContaining('permiso'), findsWidgets);
    final despues = tester
        .widgetList<PrimaryButton>(find.byType(PrimaryButton))
        .last;
    expect(despues.onPressed, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('bloqueado al volver con una hoja abierta: solo queda el login', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones').first);
    await tester.pumpAndSettle();
    celular.backend.auth.bloquear('mgarcia', celular.installationId);
    await _irYVolver(tester);
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('salir olvida al usuario y el siguiente nunca ve al anterior', (
    tester,
  ) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _entrarAprobado(tester, celular);
    final c = ProviderScope.containerOf(tester.element(find.byType(KaisApp)));
    expect(c.read(usuarioActualProvider).username, 'mgarcia');
    expect(find.text('Mariana García'), findsWidgets);

    unawaited(c.read(authViewModelProvider.notifier).signOut());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Bienvenido'), findsOneWidget);
    // Sin sesión ni pantallas privadas no queda nadie.
    expect(() => c.read(usuarioActualProvider), throwsA(anything));

    celular.backend.auth
      ..bloquear('mgarcia', celular.installationId)
      ..aprobar('jperez', celular.installationId);
    await tester.enterText(find.byType(TextField).at(0), 'jperez');
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await tester.tap(find.text('Iniciar sesión'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
      expect(find.text('Mariana García'), findsNothing);
    }
    await tester.pumpAndSettle();
    expect(find.text('Juan Pérez'), findsWidgets);
  });

  testWidgets('«Cambiar cuenta» cancela el intento en curso', (tester) async {
    final celular = Celular();
    await _abrirApp(tester, celular);
    await _enviarCredenciales(tester);
    celular.backend.auth.aprobar('mgarcia', celular.installationId);
    final respuesta = Completer<void>();
    celular.backend.interceptarSiguiente('POST', '/auth/login', (
      procesar,
    ) async {
      await respuesta.future;
      return procesar();
    });
    await tester.tap(find.text('Reintentar acceso'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.text('Cambiar cuenta'));
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido'), findsOneWidget);

    respuesta.complete();
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(find.text('Hoy'), findsNothing);
    expect(_textoDe(tester, 1), isEmpty);
    expect(await celular.token.read(), isNull);
  });

  for (final ancho in [360.0, 390.0]) {
    testWidgets('texto ampliado en ${ancho.toInt()} px: nada se desborda', (
      tester,
    ) async {
      final celular = Celular();
      await _abrirApp(tester, celular, escala: 2, ancho: ancho);
      await _entrarAprobado(tester, celular);
      expect(find.text('Hoy'), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'Inicio');
      for (final pestana in ['Vacaciones', 'Asistencias', 'Perfil']) {
        await tester.tap(find.bySemanticsLabel(pestana).first);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: pestana);
      }
    });
  }
}
