/// El tutorial de punta a punta: la mascota recorre las pestañas señalando
/// cada parte, sin que nada de debajo se toque.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/app/shell/main_shell.dart';
import 'package:man_power_app/app/tutorial/capa_tutorial.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/config/app_info.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/platform/device_providers.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/theme/transition/theme_transition.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/avisos/presentation/avisos_providers.dart';
import 'package:man_power_app/features/avisos/presentation/bandeja_sheet.dart';
import 'package:man_power_app/features/avisos/presentation/widgets/mascota_flotante.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import 'package:man_power_app/features/perfil/domain/carga_recordatorio.dart';
import 'package:man_power_app/features/tutorial/data/local_tutorial_repository.dart';
import 'package:man_power_app/features/tutorial/presentation/widgets/foco_tutorial.dart';
import 'package:man_power_app/features/tutorial/presentation/widgets/nube_tutorial.dart';
import 'package:man_power_app/features/tutorial/public/providers.dart';
import 'package:man_power_app/features/vacaciones/public/providers.dart';
import 'package:man_power_app/shared/domain/tutorial/objetivo_tutorial.dart';
import 'package:man_power_app/shared/presentation/mascota/globo_mascota.dart';
import 'package:man_power_app/shared/presentation/mascota/mascota_avatar.dart';
import 'package:man_power_app/shared/presentation/tutorial/ancla_tutorial.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../support/fake_api_backend.dart';
import '../support/fake_device_channel.dart';
import '../support/fake_equipo.dart';
import '../support/letra_real.dart';

class _Notificaciones extends SilentLocalNotifications {
  final pulsadas = StreamController<String>();

  @override
  Stream<String> get pulsaciones => pulsadas.stream;
}

class _App {
  _App(this.tester, this.backend, this.notificaciones);

  final WidgetTester tester;
  final FakeApiBackend backend;
  final _Notificaciones notificaciones;

  ProviderContainer get _c =>
      ProviderScope.containerOf(tester.element(find.byType(MainShell)));
  int get usuarioId => _c.read(authViewModelProvider).value!.id;
  TutorialState get estado => _c.read(tutorialViewModelProvider);
  TutorialViewModel get vm => _c.read(tutorialViewModelProvider.notifier);

  Future<void> repetir() async {
    await vm.repetir();
    await asentar();
  }

  /// Hasta que el foco llega; con datos lentos pasa la espera.
  Future<void> asentar() async {
    await tester.pumpAndSettle();
    await tester.pump(CapaTutorial.espera);
    await tester.pumpAndSettle();
  }

  Future<void> tocar(String texto) async {
    await tester.tap(find.text(texto).hitTestable());
    await asentar();
  }

  FocoTutorial get foco => tester.widget(find.byType(FocoTutorial));
  Rect get nube => tester.getRect(find.byType(NubeTutorial));

  Rect? lugarDe(ObjetivoTutorial o) =>
      _c.read(anclasTutorialProvider).buscar(o)?.rect;

  void visto(String frase, ObjetivoTutorial objetivo) {
    expect(find.text(frase), findsOneWidget);
    final lugar = lugarDe(objetivo);
    expect(lugar, isNotNull, reason: '$objetivo no está a la vista');
    expect(foco.rect.expandToInclude(lugar!), foco.rect, reason: '$objetivo');
    final pantalla = tester.getRect(find.byType(MainShell));
    expect(pantalla.expandToInclude(nube), pantalla, reason: '$objetivo');
    expect(nube.overlaps(foco.rect), isFalse, reason: '$objetivo');
  }
}

Future<_App> _abrir(
  WidgetTester tester, {
  void Function(FakeApiBackend backend)? preparar,
  Map<String, Object> guardado = const {},
  bool liquidGlass = false,
  Size pantalla = const Size(390, 844),
  double texto = 1,
  bool automatico = false,
}) async {
  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  BusinessClock.nowUtc = () => backend.reloj.nowUtc;
  addTearDown(BusinessClock.reset);
  final token = MemoryTokenStorage();
  await token.write(backend.auth.iniciarEnEquipo(equipoDePruebaId));
  preparar?.call(backend);
  SharedPreferences.setMockInitialValues(guardado);
  final prefs = await SharedPreferences.getInstance();
  tester.view.devicePixelRatio = 3;
  tester.view.physicalSize = pantalla * 3;
  addTearDown(tester.view.reset);
  tester.platformDispatcher
    ..textScaleFactorTestValue = texto
    ..accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final notificaciones = _Notificaciones();
  await tester.pumpWidget(
    ProviderScope(
      retry: reintentoLectura,
      overrides: [
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
          info: const AppInfo(version: '1.0.8'),
          tutorialAutomatico: automatico,
        ),
        apiTransportProvider.overrideWithValue(backend),
        equipoDePrueba(),
        tokenStorageProvider.overrideWithValue(token),
        installationStorageProvider.overrideWithValue(
          InstallationStorage(
            values: MemoryInstallationValueStore(),
            channel: FakeDeviceChannel(),
          ),
        ),
        localNotificationsProvider.overrideWithValue(notificaciones),
        if (liquidGlass) liquidGlassProvider.overrideWith((_) async => true),
      ],
      child: const ThemeTransitionHost(child: KaisApp()),
    ),
  );
  if (automatico) {
    // Solo hasta ver Inicio: la calma no ha pasado.
    for (var i = 0; i < 40 && find.text('Hoy').evaluate().isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 10));
    }
  } else {
    await tester.pumpAndSettle();
  }
  return _App(tester, backend, notificaciones);
}

final _bienvenida = find.textContaining('¿Te muestro la app?');

/// Pasa de sobra la calma que se espera antes de ofrecerlo.
Future<void> _esperar(WidgetTester tester) async {
  await tester.pump(CapaTutorial.calma);
  await tester.pump(CapaTutorial.calma);
  await tester.pumpAndSettle();
}

const _guion = [
  ('Aquí ves tus horas y marcas de hoy.', ObjetivoTutorial.tarjetaHoy),
  ('Aquí marcas, con tu huella o rostro.', ObjetivoTutorial.marcarAsistencia),
  ('Estos son tus días de vacaciones.', ObjetivoTutorial.saldoVacaciones),
  ('Con el + pides vacaciones.', ObjetivoTutorial.solicitarVacaciones),
  ('Revisa tu mes día por día.', ObjetivoTutorial.selectorAsistencias),
  (
    'Activa tu huella o rostro y el modo\u00A0oscuro.',
    ObjetivoTutorial.preferencias,
  ),
  ('Tócame para ver tus avisos.', ObjetivoTutorial.mascotaFlotante),
];

Future<void> _recorrer(_App app) async {
  for (final (i, (frase, objetivo)) in _guion.indexed) {
    app.visto(frase, objetivo);
    expect((app.estado as TutorialEnPaso).avance, '${i + 1} de 7');
    await app.tocar(i == 6 ? 'Listo' : 'Siguiente');
  }
  expect(app.estado, isA<TutorialInactivo>());
  expect(find.byType(NubeTutorial), findsNothing);
}

void main() {
  setUpAll(cargarLetraReal);

  testWidgets('«Ver tutorial» recorre los siete pasos y termina en Inicio', (
    tester,
  ) async {
    final app = await _abrir(tester);
    await tester.tap(find.text('Perfil'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Ver tutorial'),
      200,
      scrollable: find
          .ancestor(
            of: find.text('Preferencias'),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await app.tocar('Ver tutorial');
    await _recorrer(app);
    expect(find.text('Hoy').hitTestable(), findsOneWidget);
    expect(find.byType(MascotaAvatar).hitTestable(), findsOneWidget);
  });

  testWidgets('la bienvenida: «Ahora no» la cierra y «Empezar» recorre', (
    tester,
  ) async {
    final app = await _abrir(tester);
    app.vm.ofrecer();
    await app.asentar();
    expect(find.textContaining('¿Te muestro la app?'), findsOneWidget);
    expect(app.estado, isA<TutorialBienvenida>());
    await app.tocar('Empezar');
    app.visto(_guion.first.$1, _guion.first.$2);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.get(LocalTutorialRepository.clave(app.usuarioId)), 1);
    await app.tocar('Saltar');
    expect(app.estado, isA<TutorialInactivo>());
  });

  testWidgets('en ningún paso se puede tocar lo de debajo', (tester) async {
    final app = await _abrir(tester);
    await app.repetir();
    for (final (frase, _) in _guion.take(6)) {
      final pantalla = tester.getRect(find.byType(MainShell));
      final nube = app.nube;
      for (final punto in [
        app.foco.rect.center,
        app.foco.rect.topLeft.translate(8, 8),
        for (var x = 20.0; x < pantalla.width; x += 70)
          for (var y = 20.0; y < pantalla.height; y += 80) Offset(x, y),
      ]) {
        if (nube.contains(punto)) continue;
        await tester.tapAt(punto);
      }
      await tester.dragFrom(const Offset(195, 200), const Offset(0, -300));
      await app.asentar();
      expect(find.text(frase), findsOneWidget);
      expect(find.byType(BottomSheet), findsNothing);
      expect(find.byType(MarcarAsistenciaSheet), findsNothing);
      await app.tocar('Siguiente');
    }
  });

  testWidgets('el lector de pantalla solo lee la nube', (tester) async {
    final semantica = tester.ensureSemantics();
    final app = await _abrir(tester);
    List<String> lee() {
      final leido = <String>[];
      bool visitar(SemanticsNode nodo) {
        if (nodo.label.isNotEmpty) leido.add(nodo.label);
        nodo.visitChildren(visitar);
        return true;
      }

      visitar(tester.getSemantics(find.byType(View)));
      return leido;
    }

    expect(lee(), contains('Marcar asistencia'));
    await app.repetir();
    expect(lee(), [
      'Aquí ves tus horas y marcas de hoy. 1 de 7',
      'Saltar',
      'Siguiente',
    ]);
    await app.tocar('Saltar');
    expect(lee(), contains('Marcar asistencia'));
    semantica.dispose();
  });

  testWidgets('al final, tocar la mascota termina y abre los avisos', (
    tester,
  ) async {
    final app = await _abrir(tester);
    await app.repetir();
    for (var i = 0; i < 6; i++) {
      await app.tocar('Siguiente');
    }
    // Está en su lugar, no repetida junto a la nube.
    expect(find.byType(MascotaAvatar).hitTestable(), findsNothing);
    expect(
      tester.widget<MascotaFlotante>(find.byType(MascotaFlotante)).gesto,
      GestoMascota.carino,
    );
    await tester.tapAt(app.foco.rect.center);
    await tester.pumpAndSettle();
    expect(app.estado, isA<TutorialInactivo>());
    expect(find.byType(BandejaAvisosSheet), findsOneWidget);
  });

  testWidgets('atrás de Android retrocede un paso, y en el primero cierra', (
    tester,
  ) async {
    final app = await _abrir(tester);
    await app.repetir();
    await app.tocar('Siguiente');
    await app.tocar('Siguiente');
    app.visto(_guion[2].$1, _guion[2].$2);
    for (final paso in [1, 0]) {
      expect(await tester.binding.handlePopRoute(), isTrue);
      await app.asentar();
      app.visto(_guion[paso].$1, _guion[paso].$2);
    }
    expect(await tester.binding.handlePopRoute(), isTrue);
    await app.asentar();
    expect(app.estado, isA<TutorialInactivo>());
    expect(find.text('Hoy'), findsOneWidget);
  });

  testWidgets('sin empleado: preferencias y avisos', (tester) async {
    final app = await _abrir(
      tester,
      preparar: (b) => b.auth.desvincular('mgarcia'),
    );
    await app.repetir();
    app.visto(_guion[5].$1, _guion[5].$2);
    expect((app.estado as TutorialEnPaso).avance, '1 de 2');
    await app.tocar('Siguiente');
    app.visto(_guion[6].$1, _guion[6].$2);
    await app.tocar('Listo');
    expect(app.estado, isA<TutorialInactivo>());
  });

  testWidgets('con la mascota apagada termina señalando la campana', (
    tester,
  ) async {
    final app = await _abrir(
      tester,
      guardado: {MostrarMascotaController.clave: false},
    );
    await app.repetir();
    for (var i = 0; i < 6; i++) {
      await app.tocar('Siguiente');
    }
    app.visto('Aquí están tus avisos.', ObjetivoTutorial.campanaAvisos);
  });

  testWidgets('encuentra lo señalado aunque la página quedara abajo', (
    tester,
  ) async {
    final app = await _abrir(tester, pantalla: const Size(360, 480));
    await tester.fling(find.byType(MainShell), const Offset(0, -900), 4000);
    await tester.pumpAndSettle();
    await app.repetir();
    expect(find.text(_guion.first.$1), findsOneWidget);
    expect(app.lugarDe(ObjetivoTutorial.tarjetaHoy), isNotNull);
    expect(
      app.foco.rect.top,
      lessThan(app.lugarDe(ObjetivoTutorial.tarjetaHoy)!.top + 1),
    );
  });

  testWidgets('sin datos señala la pestaña, y va a ellos cuando llegan', (
    tester,
  ) async {
    final app = await _abrir(
      tester,
      preparar: (b) => b.fallarSolicitudes = true,
    );
    await app.repetir();
    await app.tocar('Siguiente');
    await app.tocar('Siguiente');
    expect(find.text(_guion[2].$1), findsOneWidget);
    expect(app.lugarDe(ObjetivoTutorial.saldoVacaciones), isNull);
    expect(
      app.foco.rect.contains(tester.getCenter(find.text('Vacaciones').last)),
      isTrue,
    );
    app.backend.fallarSolicitudes = false;
    app._c.invalidate(vacacionesViewModelProvider);
    await app.asentar();
    app.visto(_guion[2].$1, _guion[2].$2);
  });

  testWidgets('un recordatorio cierra el tutorial y abre Marcar', (
    tester,
  ) async {
    final app = await _abrir(tester);
    await app.repetir();
    await app.tocar('Siguiente');
    await app.tocar('Siguiente');
    app.notificaciones.pulsadas.add(
      CargaRecordatorio(app.usuarioId).codificar(),
    );
    await tester.pumpAndSettle();
    expect(app.estado, isA<TutorialInactivo>());
    expect(find.byType(NubeTutorial), findsNothing);
    expect(find.byType(MarcarAsistenciaSheet), findsOneWidget);
  });

  testWidgets('cerrar la sesión a mitad lo retira', (tester) async {
    final app = await _abrir(tester);
    await app.repetir();
    unawaited(app._c.read(authViewModelProvider.notifier).signOut());
    await tester.pumpAndSettle();
    expect(find.byType(NubeTutorial), findsNothing);
    expect(find.text('Iniciar sesión'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('al girar el celular vuelve a medir', (tester) async {
    final app = await _abrir(tester);
    await app.repetir();
    await app.tocar('Siguiente');
    tester.view.physicalSize = const Size(844, 390) * 3;
    await app.asentar();
    expect(find.text(_guion[1].$1), findsOneWidget);
    final lugar = app.lugarDe(ObjetivoTutorial.marcarAsistencia)!;
    expect(app.foco.rect.overlaps(lugar), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('en un celular pequeño con texto ampliado la nube no tapa lo '
      'señalado', (tester) async {
    final app = await _abrir(tester, pantalla: const Size(320, 640), texto: 2);
    await app.repetir();
    for (var i = 0; i < 7; i++) {
      final pantalla = tester.getRect(find.byType(MainShell));
      expect(find.text(_guion[i].$1), findsOneWidget);
      expect(pantalla.expandToInclude(app.nube), pantalla, reason: '$i');
      expect(
        app.nube.overlaps(app.foco.rect),
        isFalse,
        reason: '$i ${app.nube} ${app.foco.rect}',
      );
      expect(tester.takeException(), isNull);
      await app.tocar(i == 6 ? 'Listo' : 'Siguiente');
    }
  });

  for (final (nombre, pantalla, texto) in [
    ('celular echado', const Size(844, 390), 1.0),
    ('celular pequeño echado, texto grande', const Size(640, 340), 1.3),
    ('tableta', const Size(800, 1280), 1.0),
    ('tableta echada, texto muy grande', const Size(1280, 800), 2.0),
  ]) {
    testWidgets('$nombre: en cada paso la nube cabe y no tapa lo señalado', (
      tester,
    ) async {
      final app = await _abrir(tester, pantalla: pantalla, texto: texto);
      app.vm.ofrecer();
      await app.asentar();
      final todo = tester.getRect(find.byType(MainShell));
      expect(todo.expandToInclude(app.nube), todo);
      await app.tocar('Empezar');
      for (var i = 0; i < 7; i++) {
        expect(todo.expandToInclude(app.nube), todo, reason: '$i ${app.nube}');
        expect(
          app.nube.overlaps(app.foco.rect),
          isFalse,
          reason: '$i ${app.nube} ${app.foco.rect}',
        );
        await app.tocar(i == 6 ? 'Listo' : 'Siguiente');
      }
      expect(tester.takeException(), isNull);
    });
  }

  for (final oscuro in [false, true]) {
    testWidgets('tamaño de los botones y contraste, '
        '${oscuro ? 'oscuro' : 'claro'}', (tester) async {
      final semantica = tester.ensureSemantics();
      tester.platformDispatcher.platformBrightnessTestValue = oscuro
          ? Brightness.dark
          : Brightness.light;
      final app = await _abrir(tester);
      expect(
        Theme.of(tester.element(find.byType(MainShell))).brightness,
        oscuro ? Brightness.dark : Brightness.light,
      );
      app.vm.ofrecer();
      await app.asentar();
      Future<void> cumple() async {
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(iOSTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        await expectLater(tester, meetsGuideline(textContrastGuideline));
      }

      await cumple();
      await app.tocar('Empezar');
      await cumple();
      await app.tocar('Saltar');
      semantica.dispose();
    });
  }

  testWidgets('el globo va encima de la mascota, con la punta hacia su cara, y '
      'los botones a su lado', (tester) async {
    final app = await _abrir(tester);
    await app.repetir();
    // La de Perfil, invisible mientras tanto, también tiene el suyo.
    final globoDelTutorial = find.descendant(
      of: find.byType(NubeTutorial),
      matching: find.byType(GloboMascota),
    );
    for (var i = 0; i < 7; i++) {
      final globo = tester.getRect(globoDelTutorial);
      final cara = tester.getRect(
        i < 6
            ? find.descendant(
                of: find.byType(NubeTutorial),
                matching: find.byType(MascotaAvatar),
              )
            : find.descendant(
                of: find.byType(MascotaFlotante),
                matching: find.byType(MascotaAvatar),
              ),
      );
      expect(globo.bottom, lessThanOrEqualTo(cara.top + 1), reason: '$i');
      final forma =
          tester
                  .widget<Material>(
                    find
                        .descendant(
                          of: globoDelTutorial,
                          matching: find.byType(Material),
                        )
                        .first,
                  )
                  .shape!
              as FormaGlobo;
      final punta = forma.punta < 0
          ? globo.left + forma.margenPunta
          : globo.right - forma.margenPunta;
      expect(punta, inInclusiveRange(cara.left, cara.right), reason: '$i');
      if (i < 6) {
        final boton = tester.getRect(
          find.widgetWithText(TextButton, 'Siguiente'),
        );
        expect(boton.top, greaterThanOrEqualTo(globo.bottom - 1));
        expect(boton.left, greaterThan(cara.right));
      }
      await app.tocar(i == 6 ? 'Listo' : 'Siguiente');
    }
  });

  testWidgets('un teclado solo llega a los botones de la nube', (tester) async {
    final app = await _abrir(tester);
    await app.repetir();
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.tab);
      await tester.pump();
      final foco = FocusManager.instance.primaryFocus?.context;
      if (foco == null || foco.widget is! Focus) continue;
      expect(
        find.descendant(
          of: find.byType(MainShell),
          matching: find.byElementPredicate((e) => e == foco),
        ),
        findsNothing,
        reason: '$foco',
      );
    }
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await app.asentar();
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(MarcarAsistenciaSheet), findsNothing);
  });

  testWidgets('en la barra nativa de iPhone también señala el +', (
    tester,
  ) async {
    final app = await _abrir(tester, liquidGlass: true);
    await app.repetir();
    await _recorrer(app);
  }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

  testWidgets('con animaciones, la mascota viaja sin volver a crearse', (
    tester,
  ) async {
    final app = await _abrir(tester);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    Future<void> cuadros(int n) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
    }

    unawaited(app.vm.repetir());
    await cuadros(60);
    Element mascota() => tester.element(
      find.descendant(
        of: find.byType(NubeTutorial),
        matching: find.byType(MascotaAvatar),
      ),
    );
    final antes = mascota();
    for (var i = 1; i < 6; i++) {
      await tester.tap(find.text('Siguiente'));
      await cuadros(60);
      expect(find.text(_guion[i].$1), findsOneWidget);
      expect(mascota(), same(antes));
    }
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    await app.tocar('Saltar');
    expect(tester.takeException(), isNull);
  });

  group('se ofrece solo', () {
    testWidgets('la primera vez, tras un momento en Inicio; «Ahora no» lo '
        'da por visto', (tester) async {
      final app = await _abrir(tester, automatico: true);
      expect(_bienvenida, findsNothing);
      await _esperar(tester);
      expect(_bienvenida.hitTestable(), findsOneWidget);
      await app.tocar('Ahora no');
      await _esperar(tester);
      expect(_bienvenida, findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get(LocalTutorialRepository.clave(app.usuarioId)), 1);
      // Volver a Inicio tampoco lo repite.
      await app.tocar('Asistencias');
      await app.tocar('Inicio');
      await _esperar(tester);
      expect(_bienvenida, findsNothing);
    });

    testWidgets('no a quien ya lo vio', (tester) async {
      await _abrir(
        tester,
        automatico: true,
        guardado: {
          for (var id = 0; id < 100; id++) LocalTutorialRepository.clave(id): 1,
        },
      );
      await _esperar(tester);
      expect(find.text('Hoy').hitTestable(), findsOneWidget);
      expect(_bienvenida, findsNothing);
    });

    testWidgets('apagado, como en las demás pruebas, no aparece', (
      tester,
    ) async {
      await _abrir(tester);
      await _esperar(tester);
      expect(_bienvenida, findsNothing);
    });

    testWidgets('en otra pestaña espera a volver a Inicio', (tester) async {
      final app = await _abrir(tester, automatico: true);
      await tester.tap(find.text('Asistencias').last);
      await _esperar(tester);
      expect(_bienvenida, findsNothing);
      await app.tocar('Inicio');
      await _esperar(tester);
      expect(_bienvenida, findsOneWidget);
    });

    testWidgets('con una hoja abierta espera a que se cierre', (tester) async {
      await _abrir(tester, automatico: true);
      await tester.tap(find.bySemanticsLabel('Solicitar vacaciones'));
      await _esperar(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      expect(_bienvenida, findsNothing);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      await _esperar(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(_bienvenida, findsOneWidget);
    });

    testWidgets('fuera de primer plano, o con un permiso del sistema encima, '
        'espera', (tester) async {
      await _abrir(tester, automatico: true);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await _esperar(tester);
      expect(_bienvenida, findsNothing);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(_bienvenida, findsNothing);
      await _esperar(tester);
      expect(_bienvenida, findsOneWidget);
    });

    testWidgets('mientras cambia el tema, espera', (tester) async {
      final app = await _abrir(tester, automatico: true);
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      await tester.pump();
      final host = tester.element(find.byType(KaisApp));
      unawaited(ThemeTransition.run(host, origin: Offset.zero, apply: () {}));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 1000));
      await tester.pump();
      expect(ThemeTransition.isRunning(host), isTrue);
      expect(app.estado, isA<TutorialInactivo>());
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      await _esperar(tester);
      expect(_bienvenida, findsOneWidget);
    });

    testWidgets('si se abrió desde un recordatorio, queda para la próxima '
        'apertura', (tester) async {
      final app = await _abrir(tester, automatico: true);
      app.notificaciones.pulsadas.add(
        CargaRecordatorio(app.usuarioId).codificar(),
      );
      await _esperar(tester);
      expect(find.byType(MarcarAsistenciaSheet), findsOneWidget);
      expect(_bienvenida, findsNothing);
      await tester.tap(find.bySemanticsLabel('Cerrar').last);
      await tester.pumpAndSettle();
      await _esperar(tester);
      expect(find.text('Hoy').hitTestable(), findsOneWidget);
      expect(_bienvenida, findsNothing);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.get(LocalTutorialRepository.clave(app.usuarioId)), isNull);
    });

    testWidgets('la mascota no habla de avisos hasta que se responde', (
      tester,
    ) async {
      final app = await _abrir(tester, automatico: true);
      MascotaFlotante flotante() => tester.widget(find.byType(MascotaFlotante));
      expect(flotante().callada, isTrue);
      await _esperar(tester);
      expect(flotante().visible, isFalse);
      await app.tocar('Ahora no');
      expect((flotante().visible, flotante().callada), (true, false));
    });
  });
}
