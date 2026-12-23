import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:man_power_app/app/app.dart';
import 'package:man_power_app/app/tutorial/capa_tutorial.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/platform/device_providers.dart';
import 'package:man_power_app/core/platform/local_biometrics.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/momento_telefono.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/auth/presentation/acceso_biometrico_view_model.dart';
import 'package:man_power_app/features/auth/public/ui.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/envio_marcacion_view_model.dart';
import 'package:man_power_app/features/perfil/domain/carga_recordatorio.dart';
import 'package:man_power_app/features/tutorial/public/providers.dart';

import '../features/auth/login_harness.dart';
import '../support/fake_device_services.dart';
import '../support/fake_local_auth.dart';
import '../support/reloj_negocio.dart';

class _Notificaciones extends SilentLocalNotifications {
  final pulsadas = StreamController<String>();

  @override
  Stream<String> get pulsaciones => pulsadas.stream;
}

/// Marcación con el mismo teléfono que el acceso.
class _RelojMarcacion implements RelojMarcacion {
  const _RelojMarcacion(this._telefono);
  final RelojDePrueba _telefono;

  @override
  MomentoTelefono momento() => MomentoTelefono(
    utc: _telefono.telefono,
    monotonico: _telefono.monotonico,
  );

  @override
  DateTime servidorUtc() => BusinessClock.nowUtc();

  @override
  bool get sincronizado => false;
}

class _App {
  final celular = Celular();
  final sensor = FakeLocalAuth();
  final reloj = RelojDePrueba();
  late final equipo = FakeDeviceServices()..reloj = _RelojMarcacion(reloj);
  _Notificaciones notificaciones = _Notificaciones();
  bool marcaPorConfirmar = false;
  bool tutorialAutomatico = false;

  /// Abre la app de cero, con lo que quedó guardado.
  Future<void> abrir(WidgetTester tester) async {
    addTearDown(BusinessClock.reset);
    tester.view.physicalSize = const Size(1170, 2532);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    notificaciones = _Notificaciones();
    // El proceso anterior terminó.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(
      ProviderScope(
        retry: reintentoLectura,
        overrides: [
          ...await celular.overrides(
            notificaciones: notificaciones,
            tutorialAutomatico: tutorialAutomatico,
          ),
          localBiometricsProvider.overrideWithValue(LocalBiometrics(sensor)),
          relojAccesoProvider.overrideWithValue(
            () => MomentoTelefono(
              utc: reloj.telefono,
              monotonico: reloj.monotonico,
            ),
          ),
          if (marcaPorConfirmar)
            marcaPorConfirmarProvider.overrideWithValue(true),
          ...equipo.overrides,
        ],
        child: const KaisApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Primer ingreso: pendiente, aprobado y dentro.
  Future<void> ingresar(WidgetTester tester) async {
    await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
    await tester.enterText(find.byType(TextField).at(1), 'secreto123');
    await _tocar(tester, 'Iniciar sesión');
    celular.backend.auth.aprobar('mgarcia', celular.installationId);
    // Un celular pendiente no recibe la oferta.
    expect(find.text('Ahora no'), findsNothing);
    await _tocar(tester, 'Reintentar acceso');
  }

  Future<void> activado(WidgetTester tester) async {
    await abrir(tester);
    await ingresar(tester);
    await _tocar(tester, 'Activar acceso biométrico', ultimo: true);
    sensor.dialogos = 0;
  }

  int get marcas => celular.red.de('/movil/marcaciones').length;
}

Future<void> _tocar(
  WidgetTester tester,
  String texto, {
  bool ultimo = false,
}) async {
  final f = ultimo ? find.text(texto).last : find.text(texto);
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> _ciclo(
  WidgetTester tester,
  List<AppLifecycleState> estados,
) async {
  for (final e in estados) {
    tester.binding.handleAppLifecycleStateChanged(e);
  }
  await tester.pumpAndSettle();
}

const _salir = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused,
];
const _volver = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed,
];

/// Hasta el final de Perfil, y «Cerrar sesión».
Future<void> _pedirSalir(WidgetTester tester) async {
  await _tocar(tester, 'Perfil', ultimo: true);
  await tester.drag(find.text('Preferencias'), const Offset(0, -2000));
  await tester.pumpAndSettle();
  await _tocar(tester, 'Cerrar sesión');
}

Future<void> _bloquearDesdePerfil(WidgetTester tester) async {
  await _pedirSalir(tester);
  await _tocar(tester, 'Bloquear KAIS');
}

final _desbloqueo = find.byType(DesbloqueoPage);
const _cancelado = LocalAuthException(
  code: LocalAuthExceptionCode.userCanceled,
);

void main() {
  testWidgets('tras el login se ofrece; activar pide la verificación', (
    tester,
  ) async {
    final app = _App();
    await app.abrir(tester);
    await app.ingresar(tester);
    expect(find.text('Ahora no'), findsOneWidget);
    expect(app.sensor.dialogos, 0);

    // Cancelar el diálogo deja la hoja para decidir otra vez.
    app.sensor.respuesta = _cancelado;
    await _tocar(tester, 'Activar acceso biométrico', ultimo: true);
    expect(find.text('Ahora no'), findsOneWidget);
    app.sensor.respuesta = true;
    await _tocar(tester, 'Activar acceso biométrico', ultimo: true);
    expect(find.text('Ahora no'), findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
  });

  testWidgets('cerrar la oferta no es «Ahora no»: se ofrece otra vez', (
    tester,
  ) async {
    final app = _App();
    await app.abrir(tester);
    await app.ingresar(tester);
    Future<void> reingresar() async {
      await _pedirSalir(tester);
      await _tocar(tester, 'Cerrar sesión', ultimo: true);
      await tester.enterText(find.byType(TextField).at(0), 'mgarcia');
      await tester.enterText(find.byType(TextField).at(1), 'secreto123');
      await _tocar(tester, 'Iniciar sesión');
    }

    await tester.tap(find.bySemanticsLabel('Cerrar'));
    await tester.pumpAndSettle();
    await reingresar();
    await _tocar(tester, 'Ahora no');
    await reingresar();
    expect(find.text('Hoy'), findsOneWidget);
    expect(find.text('Ahora no'), findsNothing);
  });

  testWidgets('cerrar la oferta mientras activa: termina bien y no se '
      'guarda un rechazo', (tester) async {
    final app = _App();
    await app.abrir(tester);
    await app.ingresar(tester);
    final dialogo = Completer<void>();
    app.sensor.espera = dialogo;
    await tester.tap(find.text('Activar acceso biométrico').last);
    await tester.pump();
    await tester.binding.handlePopRoute();
    await tester.pump(const Duration(seconds: 1));
    dialogo.complete();
    await tester.pumpAndSettle();
    expect(find.text('Ahora no'), findsNothing);
    expect(find.text('Hoy'), findsOneWidget);
    // Quedó activado: al abrir otra vez, pide.
    app.sensor
      ..espera = null
      ..respuesta = _cancelado;
    await app.abrir(tester);
    expect(_desbloqueo, findsOneWidget);
  });

  testWidgets('en iPhone los textos dicen Face ID', (tester) async {
    final app = _App()..sensor.registradas = [BiometricType.face];
    await app.abrir(tester);
    await app.ingresar(tester);
    expect(find.text('Activar Face ID'), findsNWidgets(2));
    expect(find.text('Usa Face ID para entrar a KAIS.'), findsOneWidget);
    await _tocar(tester, 'Activar Face ID', ultimo: true);
    app.sensor.respuesta = _cancelado;
    await app.abrir(tester);
    expect(find.text('Entrar con Face ID'), findsOneWidget);
    expect(find.text('Cambiar cuenta'), findsNothing);
  });

  testWidgets('abrir desde cero: pide, y sin red queda el splash de siempre', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    app.sensor.respuesta = _cancelado;
    await app.abrir(tester);
    expect(_desbloqueo, findsOneWidget);
    expect(app.sensor.dialogos, 1);
    expect(find.text('Hoy'), findsNothing);

    app.celular.backend.interceptarSiguiente(
      'GET',
      '/auth/me',
      (_) => throw const NetworkException(),
    );
    app.sensor.respuesta = true;
    await _tocar(tester, 'Entrar con huella o rostro');
    expect(_desbloqueo, findsNothing);
    await _tocar(tester, 'Reintentar');
    expect(find.text('Hoy'), findsOneWidget);
    expect(app.sensor.dialogos, 2);
  });

  testWidgets('un formulario abierto queda tapado y conserva el borrador', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    await tester.tap(find.bySemanticsLabel('Solicitar vacaciones'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Viaje familiar');
    app.sensor.respuesta = _cancelado;
    await _ciclo(tester, _salir);
    app.reloj.suspender(const Duration(hours: 1));
    await _ciclo(tester, _volver);

    expect(_desbloqueo, findsOneWidget);
    expect(find.text('Viaje familiar').hitTestable(), findsNothing);
    expect(find.bySemanticsLabel('Viaje familiar'), findsNothing);
    // «Atrás» no cierra lo que hay debajo ni lo descubre.
    expect(await tester.binding.handlePopRoute(), isTrue);
    await tester.pumpAndSettle();
    expect(_desbloqueo, findsOneWidget);

    app.sensor.respuesta = true;
    await _tocar(tester, 'Entrar con huella o rostro');
    expect(_desbloqueo, findsNothing);
    expect(find.text('Viaje familiar'), findsOneWidget);
  });

  testWidgets('fuera de primer plano solo se ve el logo, y vuelve sin pedir', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    // El cuadro que el sistema guarda para las apps recientes.
    await tester.pump();
    expect(find.text('Hoy').hitTestable(), findsNothing);
    expect(_desbloqueo, findsNothing);
    await _ciclo(tester, _salir.sublist(1));
    app.reloj.avanzar(const Duration(minutes: 14, seconds: 59));
    await _ciclo(tester, _volver);
    expect(find.text('Hoy').hitTestable(), findsOneWidget);
    expect(app.sensor.dialogos, 0);
  });

  group('el tutorial se ofrece solo', () {
    final bienvenida = find.textContaining('¿Te muestro la app?');
    Future<void> esperar(WidgetTester tester) async {
      await tester.pump(CapaTutorial.calma);
      await tester.pump(CapaTutorial.calma);
      await tester.pumpAndSettle();
    }

    testWidgets('después de decidir sobre la huella o el rostro', (
      tester,
    ) async {
      final app = _App()..tutorialAutomatico = true;
      await app.abrir(tester);
      await app.ingresar(tester);
      await esperar(tester);
      expect(find.text('Ahora no'), findsOneWidget);
      expect(bienvenida, findsNothing);
      await _tocar(tester, 'Ahora no');
      await esperar(tester);
      expect(bienvenida.hitTestable(), findsOneWidget);
    });

    testWidgets('bloqueada espera al desbloqueo, también al abrir', (
      tester,
    ) async {
      // Lo activó antes de que existiera el tutorial.
      final app = _App();
      await app.activado(tester);
      app
        ..tutorialAutomatico = true
        ..sensor.respuesta = _cancelado;
      await app.abrir(tester);
      await esperar(tester);
      expect(_desbloqueo, findsOneWidget);
      expect(bienvenida, findsNothing);

      app.sensor.respuesta = true;
      await tester.tap(find.text('Entrar con huella o rostro'));
      for (var i = 0; i < 40 && find.text('Hoy').evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      app.sensor.respuesta = _cancelado;
      ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
          .read(accesoBiometricoProvider.notifier)
          .bloquear();
      await esperar(tester);
      expect(_desbloqueo, findsOneWidget);
      expect(bienvenida, findsNothing);

      app.sensor.respuesta = true;
      await _tocar(tester, 'Entrar con huella o rostro');
      await esperar(tester);
      expect(bienvenida.hitTestable(), findsOneWidget);
    });
  });

  testWidgets('bloqueada a mitad del tutorial: se tapa y sigue en el mismo '
      'paso', (tester) async {
    final app = _App();
    await app.activado(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(KaisApp)));
    unawaited(c.read(tutorialViewModelProvider.notifier).repetir());
    await tester.pumpAndSettle();
    await _tocar(tester, 'Siguiente');
    final frase = find.text('Aquí marcas, con tu huella o rostro.');
    expect(frase.hitTestable(), findsOneWidget);

    app.sensor.respuesta = _cancelado;
    c.read(accesoBiometricoProvider.notifier).bloquear();
    await tester.pumpAndSettle();
    expect(_desbloqueo.hitTestable(), findsOneWidget);
    expect(frase.hitTestable(), findsNothing);
    expect(await tester.binding.handlePopRoute(), isTrue);

    app.sensor.respuesta = true;
    await _tocar(tester, 'Entrar con huella o rostro');
    expect(_desbloqueo, findsNothing);
    expect(frase.hitTestable(), findsOneWidget);
    await _tocar(tester, 'Saltar');
    expect(frase, findsNothing);
  });

  testWidgets('salir ofrece bloquear, sin cerrar la sesión', (tester) async {
    final app = _App();
    await app.activado(tester);
    await _bloquearDesdePerfil(tester);
    expect(_desbloqueo, findsOneWidget);
    expect(app.sensor.dialogos, 0);
    expect(app.celular.red.de('/auth/logout'), isEmpty);
    await _tocar(tester, 'Entrar con huella o rostro');
    // Donde estaba.
    expect(find.text('Cerrar sesión').hitTestable(), findsOneWidget);
  });

  testWidgets('salir: cerrar sesión lleva al login y al reabrir no pide', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    await _pedirSalir(tester);
    await _tocar(tester, 'Cerrar sesión', ultimo: true);
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(await app.celular.token.read(), isNull);
    await app.abrir(tester);
    expect(find.text('Bienvenido'), findsOneWidget);
    expect(app.sensor.dialogos, 0);
  });

  testWidgets('sin el acceso activo se cierra con el diálogo de siempre', (
    tester,
  ) async {
    final app = _App();
    await app.abrir(tester);
    await app.ingresar(tester);
    await _tocar(tester, 'Ahora no');
    await _pedirSalir(tester);
    expect(find.text('¿Cerrar sesión?'), findsOneWidget);
    expect(find.text('Bloquear KAIS'), findsNothing);
  });

  testWidgets('Perfil: desactivar pide verificar y conserva la sesión', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    await _tocar(tester, 'Perfil', ultimo: true);
    final interruptor = find.bySemanticsLabel('Acceso biométrico').last;
    await tester.ensureVisible(interruptor);
    await tester.tap(interruptor);
    await tester.pumpAndSettle();
    expect(app.sensor.dialogos, 1);
    await _ciclo(tester, _salir);
    app.reloj.suspender(const Duration(hours: 1));
    await _ciclo(tester, _volver);
    expect(_desbloqueo, findsNothing);
    expect(find.text('Modo oscuro').hitTestable(), findsOneWidget);
  });

  testWidgets('«Usar contraseña»: el contenido privado no asoma al ir al '
      'login', (tester) async {
    final app = _App();
    await app.activado(tester);
    await _bloquearDesdePerfil(tester);
    // Con la transición de la ruta a su velocidad normal.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pump();
    final privado = find.text('Cerrar sesión');
    expect(privado, findsOneWidget);
    await tester.tap(find.text('Usar contraseña'));
    // La cubierta se retira cuando el login ya ocupa el lugar de Perfil.
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 25));
      expect(privado, findsNothing, reason: 'cuadro $i');
    }
    expect(find.text('Bienvenido').hitTestable(), findsOneWidget);
    expect(_desbloqueo, findsNothing);
  });

  testWidgets('con una marca por confirmar, la contraseña avisa antes', (
    tester,
  ) async {
    final app = _App()..marcaPorConfirmar = true;
    await app.activado(tester);
    await _bloquearDesdePerfil(tester);
    await _tocar(tester, 'Usar contraseña');
    expect(find.textContaining('marca por confirmar'), findsOneWidget);
    await _tocar(tester, 'Volver');
    expect(find.text('Entrar con huella o rostro'), findsOneWidget);
    await _tocar(tester, 'Usar contraseña');
    await _tocar(tester, 'Continuar');
    expect(find.text('Bienvenido'), findsOneWidget);
  });

  group('«Usar contraseña» avisa de los cambios sin guardar', () {
    Future<void> bloquearYElegir(WidgetTester tester, _App app) async {
      app.sensor.respuesta = _cancelado;
      await _ciclo(tester, _salir);
      app.reloj.suspender(const Duration(hours: 1));
      await _ciclo(tester, _volver);
      await _tocar(tester, 'Usar contraseña');
    }

    Future<void> solicitar(WidgetTester tester) async {
      await tester.tap(find.bySemanticsLabel('Solicitar vacaciones'));
      await tester.pumpAndSettle();
    }

    const perderas = 'Se perderán los cambios sin guardar.';

    testWidgets('formulario abierto sin tocar: no avisa', (tester) async {
      final app = _App();
      await app.activado(tester);
      await solicitar(tester);
      await bloquearYElegir(tester, app);
      expect(find.text('Bienvenido'), findsOneWidget);
    });

    testWidgets('solo el motivo escrito: avisa, y volver lo conserva', (
      tester,
    ) async {
      final app = _App();
      await app.activado(tester);
      await solicitar(tester);
      await tester.enterText(find.byType(TextField).last, 'Viaje familiar');
      await bloquearYElegir(tester, app);
      expect(find.text(perderas), findsOneWidget);
      // No se enseña lo escrito.
      expect(find.text('Viaje familiar').hitTestable(), findsNothing);
      await _tocar(tester, 'Volver');
      app.sensor.respuesta = true;
      await _tocar(tester, 'Entrar con huella o rostro');
      expect(find.text('Viaje familiar'), findsOneWidget);
    });

    testWidgets('con una marca por confirmar, un solo aviso', (tester) async {
      final app = _App()..marcaPorConfirmar = true;
      await app.activado(tester);
      await solicitar(tester);
      await tester.enterText(find.byType(TextField).last, 'Viaje familiar');
      await bloquearYElegir(tester, app);
      expect(find.textContaining(perderas), findsOneWidget);
      expect(find.textContaining('por confirmar'), findsOneWidget);
      await _tocar(tester, 'Continuar');
      expect(find.text('Bienvenido'), findsOneWidget);
    });
  });

  group('recordatorio con la app bloqueada', () {
    testWidgets('espera al desbloqueo, abre Marcar y no marca', (tester) async {
      final app = _App();
      await app.activado(tester);
      await _bloquearDesdePerfil(tester);
      app.notificaciones.pulsadas.add(const CargaRecordatorio(3).codificar());
      await tester.pumpAndSettle();
      expect(find.byType(MarcarAsistenciaSheet), findsNothing);
      await _tocar(tester, 'Entrar con huella o rostro');
      expect(find.byType(MarcarAsistenciaSheet), findsOneWidget);
      expect(app.marcas, 0);
      // Marcar tiene su propia verificación: la del acceso no la sustituye.
      expect(app.equipo.biometrias, 0);
    });

    testWidgets('de otra cuenta se descarta', (tester) async {
      final app = _App();
      await app.activado(tester);
      await _bloquearDesdePerfil(tester);
      app.notificaciones.pulsadas.add(const CargaRecordatorio(4).codificar());
      await tester.pumpAndSettle();
      await _tocar(tester, 'Entrar con huella o rostro');
      expect(find.byType(MarcarAsistenciaSheet), findsNothing);
    });
  });

  testWidgets('Marcar bloqueada: sin ubicación hasta desbloquear', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    app.notificaciones.pulsadas.add(const CargaRecordatorio(3).codificar());
    await tester.pumpAndSettle();
    expect(app.equipo.escuchas, 1);
    app.sensor.respuesta = _cancelado;
    await _ciclo(tester, _salir);
    app.reloj.suspender(const Duration(hours: 1));
    await _ciclo(tester, _volver);
    expect(_desbloqueo, findsOneWidget);
    expect(app.equipo.escuchas, 0);
    app.sensor.respuesta = true;
    await _tocar(tester, 'Entrar con huella o rostro');
    expect(app.equipo.escuchas, 1);
    expect(find.byType(MarcarAsistenciaSheet), findsOneWidget);
  });

  testWidgets('la sesión vence bloqueada con Marcar abierta: al login', (
    tester,
  ) async {
    final app = _App();
    await app.activado(tester);
    app.notificaciones.pulsadas.add(const CargaRecordatorio(3).codificar());
    await tester.pumpAndSettle();
    app.sensor.respuesta = _cancelado;
    await _ciclo(tester, _salir);
    app.reloj.suspender(const Duration(hours: 1));
    await _ciclo(tester, _volver);
    expect(_desbloqueo, findsOneWidget);
    final c = ProviderScope.containerOf(tester.element(find.byType(KaisApp)));
    unawaited(
      c
          .read(sessionTokenProvider.notifier)
          .expirar(c.read(sessionTokenProvider)!),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido').hitTestable(), findsOneWidget);
    expect(find.byType(MarcarAsistenciaSheet), findsNothing);
    expect(app.equipo.escuchas, 0);
  });

  group('marca autorizada antes del bloqueo', () {
    late _App app;

    /// Sesión con el acceso activo y Marcar abierta; pulsa el botón.
    Future<void> marcar(WidgetTester tester) async {
      await app.activado(tester);
      app.equipo.instalacion = app.celular.installationId;
      app.notificaciones.pulsadas.add(const CargaRecordatorio(3).codificar());
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PrimaryButton, 'Marcar asistencia').last,
      );
      await tester.pump();
      app.sensor.respuesta = _cancelado;
    }

    void bloquear(WidgetTester tester) =>
        ProviderScope.containerOf(tester.element(find.byType(KaisApp)))
            .read(accesoBiometricoProvider.notifier)
            .bloquear();

    Finder visible(String texto) => find.textContaining(texto).hitTestable();

    Future<void> desbloquear(WidgetTester tester) async {
      app.sensor.respuesta = true;
      await _tocar(tester, 'Entrar con huella o rostro');
    }

    setUp(() => app = _App());

    testWidgets('ya enviada: la respuesta llega bloqueada y se ve al '
        'desbloquear', (tester) async {
      final respuesta = Completer<void>();
      app.celular.backend.interceptarSiguiente('POST', '/movil/marcaciones', (
        procesar,
      ) async {
        await respuesta.future;
        return procesar();
      });
      await marcar(tester);
      for (var i = 0; i < 20 && app.marcas == 0; i++) {
        await tester.pump(const Duration(milliseconds: 10));
      }
      expect(app.marcas, 1);
      for (final e in _salir) {
        tester.binding.handleAppLifecycleStateChanged(e);
      }
      app.reloj.suspender(const Duration(hours: 1));
      for (final e in _volver) {
        tester.binding.handleAppLifecycleStateChanged(e);
      }
      await tester.pump();
      respuesta.complete();
      await tester.pumpAndSettle();
      expect(_desbloqueo, findsOneWidget);
      expect(visible('Marca registrada'), findsNothing);

      await desbloquear(tester);
      expect(visible('Marca registrada'), findsOneWidget);
      expect(app.marcas, 1);
      // La verificación del acceso no cuenta para la marca, ni al revés.
      expect(app.equipo.biometrias, 1);
    });

    testWidgets('aún firmando: bloquear enseguida no la cancela', (
      tester,
    ) async {
      app.equipo.esperaFirma = Completer();
      await marcar(tester);
      bloquear(tester);
      app.equipo.esperaFirma!.complete();
      await tester.pumpAndSettle();
      expect(app.marcas, 1);
      await desbloquear(tester);
      expect(visible('Marca registrada'), findsOneWidget);
    });

    testWidgets('sin posición reciente no enciende el GPS bloqueada', (
      tester,
    ) async {
      app.equipo.esperaBiometria = Completer();
      await marcar(tester);
      bloquear(tester);
      app.reloj.avanzar(const Duration(seconds: 31));
      app.equipo.esperaBiometria!.complete();
      await tester.pumpAndSettle();
      expect(app.equipo.posicionesPedidas, 0);
      expect(app.marcas, 0);
      await desbloquear(tester);
      expect(visible('No encontramos tu ubicación.'), findsOneWidget);
    });
  });

  testWidgets('la sesión vence bloqueada: al login', (tester) async {
    final app = _App();
    await app.activado(tester);
    await _bloquearDesdePerfil(tester);
    final c = ProviderScope.containerOf(tester.element(find.byType(KaisApp)));
    unawaited(
      c
          .read(sessionTokenProvider.notifier)
          .expirar(c.read(sessionTokenProvider)!),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bienvenido').hitTestable(), findsOneWidget);
    expect(_desbloqueo, findsNothing);
  });
}
