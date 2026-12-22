import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/theme/app_theme.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_page.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/widgets/estado_ubicacion.dart';

import '../../../support/fake_device_services.dart';
import '../../../support/reloj_negocio.dart';
import '../dobles.dart';
import 'harness.dart';

/// Repositorio cuyo contexto se puede dejar sin responder.
class _Lento extends RepositorioDoble {
  Completer<void>? espera;

  @override
  Future<ContextoMarcacion> obtenerContexto() async {
    await espera?.future;
    return super.obtenerContexto();
  }
}

typedef _Variante = ({String nombre, ThemeMode tema, double escala});

const _variantes = <_Variante>[
  (nombre: 'claro', tema: ThemeMode.light, escala: 1),
  (nombre: 'oscuro', tema: ThemeMode.dark, escala: 1),
  (nombre: 'texto 1.35×', tema: ThemeMode.light, escala: 1.35),
];

Future<void> _abrir(
  WidgetTester tester,
  _Variante v, {
  required RepositorioDoble repo,
  required FakeDeviceServices equipo,
  Usuario usuario = conEmpleado,
  Registros? historial,
}) async {
  tester.view.physicalSize = const Size(360, 640);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
  await tester.pumpWidget(
    ProviderScope(
      retry: (_, _) => null,
      overrides: await overridesMarcacion(
        repositorio: repo,
        equipo: equipo,
        usuario: usuario,
        historial: historial,
      ),
      child: MaterialApp(
        theme: AppTheme.light,
        darkTheme: AppTheme.dark,
        themeMode: v.tema,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(v.escala)),
          child: child!,
        ),
        home: MarcacionPage(volver: (_) {}, verRegistros: (_) {}),
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

bool _botonActivo(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed != null;

Future<void> _marcar(WidgetTester tester) async {
  await tester.tap(find.byType(PrimaryButton));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

/// Recorre la lista hasta que [finder] esté construido y visible.
Future<void> _ver(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    100,
    scrollable: find.byType(Scrollable).first,
  );
  // Al centro: ni bajo la barra superior ni bajo el botón.
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.5);
  await tester.pumpAndSettle();
}

void main() {
  setUp(() => RelojDePrueba.instalar(telefono: inicio));

  for (final v in _variantes) {
    group(v.nombre, () {
      testWidgets('cargando y sin conexión', (tester) async {
        final repo = _Lento()..espera = Completer<void>();
        repo.falloContexto = const SinRespuestaConcluyente.sinRed();
        await _abrir(tester, v, repo: repo, equipo: FakeDeviceServices());
        expect(find.text('Cargando…'), findsOneWidget);
        repo.espera!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Necesitas conexión para marcar.'), findsOneWidget);
        expect(find.text('Reintentar'), findsOneWidget);
      });

      testWidgets('deshabilitada, sin sucursales y sin empleado', (
        tester,
      ) async {
        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(actual: contexto(habilitada: false)),
          equipo: FakeDeviceServices(),
        );
        expect(find.textContaining('no está habilitada'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);
        await tester.pumpWidget(const SizedBox());

        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(actual: contexto(geocercas: const [])),
          equipo: FakeDeviceServices(),
        );
        expect(find.textContaining('No hay sucursales'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);
        await tester.pumpWidget(const SizedBox());

        final equipo = FakeDeviceServices();
        final repo = RepositorioDoble();
        await _abrir(
          tester,
          v,
          repo: repo,
          equipo: equipo,
          usuario: sinEmpleado,
        );
        expect(find.textContaining('no está vinculado'), findsOneWidget);
        expect(repo.llamadas, isEmpty);
        expect(equipo.encendidos, 0);
      });

      testWidgets('permisos, GPS apagado y sin señal', (tester) async {
        final equipo = FakeDeviceServices()
          ..bloqueo = CausaUbicacion.permisoDenegado
          ..respuestaPermiso = CausaUbicacion.permisoDenegado;
        await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
        await _ver(tester, find.text('Permitir ubicación'));
        expect(find.textContaining('nunca en segundo plano'), findsOneWidget);
        expect(equipo.dialogosPermiso, 0);
        expect(equipo.encendidos, 0);
        await tester.tap(find.text('Permitir ubicación'));
        await tester.pumpAndSettle();
        expect(equipo.dialogosPermiso, 1);
        expect(find.text('Permiso de ubicación denegado'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);

        for (final (causa, titulo, accion) in [
          (
            CausaUbicacion.permisoBloqueado,
            'Permiso de ubicación bloqueado',
            'Abrir Ajustes',
          ),
          (
            CausaUbicacion.gpsApagado,
            'Ubicación desactivada',
            'Activar ubicación',
          ),
          (
            CausaUbicacion.soloAproximada,
            'Falta la ubicación precisa',
            'Abrir Ajustes',
          ),
        ]) {
          await tester.pumpWidget(const SizedBox());
          equipo.bloqueo = causa;
          await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
          await _ver(tester, find.text(accion));
          expect(find.text(titulo), findsOneWidget);
          await tester.tap(find.text(accion));
          expect(equipo.ajustesAbiertos.last, causa);
        }

        await tester.pumpWidget(const SizedBox());
        equipo
          ..bloqueo = null
          ..sinSenal = true;
        await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
        expect(find.text('Buscando tu posición…'), findsOneWidget);
        await tester.pump(const Duration(seconds: 21));
        expect(find.text('Sin señal de ubicación'), findsOneWidget);
        equipo.emitir();
        await tester.pump();
        expect(find.text('Dentro del área'), findsOneWidget);
      });

      testWidgets('ubicación válida, imprecisa y fuera', (tester) async {
        final equipo = FakeDeviceServices();
        await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
        // La hora completa queda bajo la cabecera, no detrás.
        expect(
          tester.getTopLeft(find.text('07:58:00')).dy,
          greaterThan(tester.getBottomLeft(find.byType(CircleIconButton)).dy),
        );
        await _ver(tester, find.text('Dentro del área'));
        expect(find.text('Centro'), findsOneWidget);
        expect(_botonActivo(tester), isTrue);

        equipo
          ..precision = 80
          ..emitir();
        await tester.pumpAndSettle();
        expect(find.text('Precisión insuficiente'), findsOneWidget);
        expect(find.textContaining('Señal GPS débil'), findsOneWidget);
        expect(_botonActivo(tester), isTrue);

        equipo
          ..precision = 10
          ..latitud = -17.79
          ..emitir();
        await tester.pumpAndSettle();
        expect(find.text('Fuera del área'), findsOneWidget);
        expect(
          find.textContaining('m de Centro. Acércate para marcar.'),
          findsOneWidget,
        );
        expect(_botonActivo(tester), isFalse);
      });

      testWidgets('horario y última marcación', (tester) async {
        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(actual: contexto(ultima: marca(inicio))),
          equipo: FakeDeviceServices(),
        );
        await _ver(tester, find.textContaining('07:58 · Celular'));
        expect(find.text('Sin horario para hoy.'), findsOneWidget);
      });

      testWidgets('huella, envío y marca válida', (tester) async {
        final equipo = FakeDeviceServices()
          ..esperaBiometria = Completer<void>()
          ..esperaFirma = Completer<void>();
        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(
            actual: contexto(biometria: BiometriaRequerida.local),
          ),
          equipo: equipo,
        );
        await _marcar(tester);
        expect(find.text('Confirma tu huella o rostro…'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);
        equipo.esperaBiometria!.complete();
        await tester.pump();
        await tester.pump();
        expect(find.text('Preparando tu marca…'), findsOneWidget);
        equipo.esperaFirma!.complete();
        await tester.pumpAndSettle();
        expect(find.text('Marca registrada'), findsOneWidget);
        expect(find.text('mensaje del servidor'), findsOneWidget);
      });

      for (final (estado, titulo) in [
        (EstadoMarca.pendiente, 'Marca en revisión'),
        (EstadoMarca.rechazada, 'Marca rechazada'),
      ]) {
        testWidgets(titulo, (tester) async {
          await _abrir(
            tester,
            v,
            repo: RepositorioDoble(respuestas: [resultado(estado)]),
            equipo: FakeDeviceServices(),
          );
          await _marcar(tester);
          await tester.pumpAndSettle();
          expect(find.text(titulo), findsOneWidget);
        });
      }

      testWidgets('incierta: salida explícita tras ver los registros', (
        tester,
      ) async {
        final repo = RepositorioDoble(
          respuestas: [const SinRespuestaConcluyente()],
        );
        repo.alEnviar = () => repo.actual = contexto(
          ultima: marca(
            inicio.add(const Duration(seconds: 30)),
            fuente: FuenteMarca.biometrico,
          ),
        );
        final historial = Registros()
          ..marcas = [
            marca(inicio.add(const Duration(seconds: 1))),
            marca(inicio.add(const Duration(seconds: 3))),
          ];
        await _abrir(
          tester,
          v,
          repo: repo,
          equipo: FakeDeviceServices(),
          historial: historial,
        );
        await _marcar(tester);
        await tester.pumpAndSettle();
        final salida = find.text('Mi marca no aparece');
        expect(find.text('Por confirmar'), findsOneWidget);
        expect(salida, findsNothing);
        await tester.pump(const Duration(minutes: 2));
        expect(salida, findsNothing, reason: 'aún no vio sus registros');
        await _ver(tester, find.text('Ver mis registros'));
        await tester.tap(find.text('Ver mis registros'));
        await tester.pumpAndSettle();
        await _ver(tester, salida);

        await tester.tap(salida);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(find.text('Por confirmar'), findsOneWidget);

        await tester.tap(salida);
        await tester.pumpAndSettle();
        final consultas = historial.consultas;
        await tester.tap(find.text('No aparece'));
        await tester.pumpAndSettle();
        expect(historial.consultas, consultas + 1, reason: 'se comprueba otra');
        expect(find.text('Ya puedes volver a marcar.'), findsOneWidget);
        expect(_botonActivo(tester), isTrue);
        expect(repo.enviadas, hasLength(1), reason: 'nunca repite solo');
      });

      testWidgets('por confirmar y error recuperable', (tester) async {
        final repo = RepositorioDoble(
          respuestas: [const SinRespuestaConcluyente()],
        );
        repo.alEnviar = () =>
            repo.falloContexto = const SinRespuestaConcluyente.sinRed();
        await _abrir(tester, v, repo: repo, equipo: FakeDeviceServices());
        await _marcar(tester);
        await tester.pumpAndSettle();
        expect(find.text('Por confirmar'), findsOneWidget);
        expect(find.text('Comprobar de nuevo'), findsOneWidget);
        expect(find.text('Ver mis registros'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);
        await tester.pumpWidget(const SizedBox());

        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(respuestas: [const MarcaMuySeguida()]),
          equipo: FakeDeviceServices(),
        );
        await _marcar(tester);
        await tester.pumpAndSettle();
        expect(find.textContaining('hace un momento'), findsOneWidget);
        expect(_botonActivo(tester), isTrue);
      });
    });
  }

  testWidgets('una primera posición dudosa espera a mejorar', (tester) async {
    final equipo = FakeDeviceServices()..precision = 80;
    await _abrir(
      tester,
      _variantes.first,
      repo: RepositorioDoble(),
      equipo: equipo,
    );
    expect(find.text('Buscando tu posición…'), findsOneWidget);
    expect(_botonActivo(tester), isFalse);
    await tester.pump(const Duration(seconds: 4));
    expect(find.text('Precisión insuficiente'), findsOneWidget);
    expect(_botonActivo(tester), isTrue);
  });

  testWidgets('ni el reloj ni las posiciones reconstruyen la pantalla', (
    tester,
  ) async {
    final reloj = RelojDePrueba.instalar(telefono: inicio);
    final equipo = FakeDeviceServices();
    await _abrir(
      tester,
      _variantes.first,
      repo: RepositorioDoble(),
      equipo: equipo,
    );
    final antes = tester.widget(find.byType(PageScaffold));
    final seccion = tester.widget(find.byType(SeccionUbicacion));
    reloj.avanzar(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('07:58:01'), findsOneWidget);
    expect(tester.widget(find.byType(SeccionUbicacion)), same(seccion));
    equipo
      ..precision = 12
      ..emitir();
    await tester.pump();
    await tester.pump();
    expect(find.textContaining('precisión de 12 m'), findsOneWidget);
    expect(tester.widget(find.byType(PageScaffold)), same(antes));
  });

  testWidgets('el reloj avanza y solo es oficial si está sincronizado', (
    tester,
  ) async {
    final reloj = RelojDePrueba.instalar(telefono: inicio);
    await _abrir(
      tester,
      _variantes.first,
      repo: RepositorioDoble(),
      equipo: FakeDeviceServices(),
    );
    expect(find.text('07:58:00'), findsOneWidget);
    expect(find.text('Hora oficial de Bolivia'), findsNothing);
    reloj.avanzar(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('07:58:01'), findsOneWidget);

    BusinessClock.serverClock.acceptSample(
      serverUtc: inicio.add(const Duration(seconds: 1)),
      latency: Duration.zero,
      source: .context,
    );
    reloj.avanzar(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Hora oficial de Bolivia'), findsOneWidget);
  });

  testWidgets('segundo plano y salida: ni GPS ni temporizadores', (
    tester,
  ) async {
    final equipo = FakeDeviceServices()..sinSenal = true;
    await _abrir(
      tester,
      _variantes.first,
      repo: RepositorioDoble(),
      equipo: equipo,
    );
    expect(equipo.escuchas, 1);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    expect(equipo.escuchas, 0);
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await tester.pump();
    await tester.pump();
    expect(equipo.escuchas, 1);
    // flutter_test falla si queda algún temporizador tras desmontar.
    await tester.pumpWidget(const SizedBox());
    await tester.pump();
    expect(equipo.escuchas, 0);
  });
}
