import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/core/widgets/widgets.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/asistencias/public/ui.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/envio_marcacion_view_model.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_state.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcar_asistencia_sheet.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/widgets/tarjeta_sucursal.dart';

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

typedef _Variante = ({
  String nombre,
  ThemeMode tema,
  double escala,
  Size pantalla,
});

const _variantes = <_Variante>[
  (nombre: 'claro', tema: ThemeMode.light, escala: 1, pantalla: Size(360, 640)),
  (nombre: 'oscuro', tema: ThemeMode.dark, escala: 1, pantalla: Size(360, 640)),
  (
    nombre: 'texto 1.35×',
    tema: ThemeMode.light,
    escala: 1.35,
    pantalla: Size(360, 640),
  ),
  (
    nombre: '320×568, texto ×2',
    tema: ThemeMode.light,
    escala: 2,
    pantalla: Size(320, 568),
  ),
];

Future<void> _abrir(
  WidgetTester tester,
  _Variante v, {
  required RepositorioDoble repo,
  required FakeDeviceServices equipo,
  Usuario usuario = conEmpleado,
  Registros? historial,
}) => abrirHoja(
  tester,
  repo: repo,
  equipo: equipo,
  usuario: usuario,
  historial: historial,
  tema: v.tema,
  escala: v.escala,
  pantalla: v.pantalla,
);

bool _botonActivo(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed != null;

Future<void> _marcar(WidgetTester tester) async {
  await _ver(tester, find.byType(PrimaryButton));
  await tester.tap(find.byType(PrimaryButton));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
}

Future<void> _ver(WidgetTester tester, Finder finder) async {
  await tester.pump(const Duration(milliseconds: 300));
  await tester.ensureVisible(finder);
  await tester.pump(const Duration(milliseconds: 300));
}

/// La hoja dice [mensaje] y ningún otro de los avisos conocidos.
void _unSoloMensaje(String mensaje) {
  const avisos = [
    'La marcación desde el celular no está habilitada.',
    'No hay sucursales habilitadas para marcar.',
    'Solo usamos tu ubicación precisa mientras marcas.',
    'Activa la ubicación precisa para marcar.',
    'Permite la ubicación precisa en Ajustes.',
    'No encontramos tu ubicación.',
    'Acércate para marcar.',
    'Señal GPS débil. Tu marca podría quedar en revisión.',
    'Necesitas conexión para marcar.',
    'No pudimos actualizar.',
    'Buscando ubicación…',
  ];
  expect(
    [
      for (final a in {...avisos, mensaje})
        if (find.text(a).evaluate().isNotEmpty) a,
    ],
    [mensaje],
  );
}

/// Un envío sin respuesta que la comprobación no puede aclarar.
(RepositorioDoble, Registros) _incierto() {
  final repo = RepositorioDoble(respuestas: [const SinRespuestaConcluyente()]);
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
  return (repo, historial);
}

Future<void> _tocar(WidgetTester tester, String texto) async {
  await _ver(tester, find.text(texto));
  await tester.tap(find.text(texto));
}

Future<void> _verRegistros(WidgetTester tester) async {
  await _ver(tester, find.text('Ver mis registros'));
  await tester.tap(find.text('Ver mis registros'));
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
        _unSoloMensaje('Necesitas conexión para marcar.');
        await _tocar(tester, 'Reintentar');
        await tester.pumpAndSettle();
        expect(find.text('Reintentar'), findsOneWidget);
      });

      testWidgets('deshabilitada, sin sucursales y sin empleado', (
        tester,
      ) async {
        final deshabilitada = FakeDeviceServices();
        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(actual: contexto(habilitada: false)),
          equipo: deshabilitada,
        );
        _unSoloMensaje('La marcación desde el celular no está habilitada.');
        expect(find.text('07:58:00'), findsOneWidget);
        expect(find.text('Sin marcas hoy'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);
        expect(deshabilitada.encendidos + deshabilitada.dialogosPermiso, 0);
        expect(deshabilitada.biometrias, 0);
        await tester.pumpWidget(const SizedBox());

        await _abrir(
          tester,
          v,
          repo: RepositorioDoble(actual: contexto(geocercas: const [])),
          equipo: FakeDeviceServices(),
        );
        _unSoloMensaje('No hay sucursales habilitadas para marcar.');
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
        _unSoloMensaje('Solo usamos tu ubicación precisa mientras marcas.');
        expect(equipo.dialogosPermiso, 0);
        expect(equipo.encendidos, 0);
        await tester.tap(find.text('Permitir ubicación'));
        await tester.pumpAndSettle();
        expect(equipo.dialogosPermiso, 1);
        _unSoloMensaje('Solo usamos tu ubicación precisa mientras marcas.');
        expect(
          find.text('Marcar asistencia'),
          findsOneWidget,
          reason: 'título',
        );

        for (final (causa, titulo, accion) in [
          (
            CausaUbicacion.permisoBloqueado,
            'Permite la ubicación precisa en Ajustes.',
            'Abrir Ajustes',
          ),
          (
            CausaUbicacion.gpsApagado,
            'Activa la ubicación precisa para marcar.',
            'Activar ubicación',
          ),
          (
            CausaUbicacion.soloAproximada,
            'Activa la ubicación precisa para marcar.',
            'Abrir Ajustes',
          ),
        ]) {
          await tester.pumpWidget(const SizedBox());
          equipo.bloqueo = causa;
          await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
          await _ver(tester, find.text(accion));
          _unSoloMensaje(titulo);
          await tester.tap(find.text(accion));
          expect(equipo.ajustesAbiertos.last, causa);
        }

        await tester.pumpWidget(const SizedBox());
        equipo
          ..bloqueo = null
          ..sinSenal = true;
        await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
        _unSoloMensaje('Buscando ubicación…');
        await tester.pump(const Duration(seconds: 21));
        await tester.pump(const Duration(milliseconds: 300));
        _unSoloMensaje('No encontramos tu ubicación.');
        equipo.emitir();
        await tester.pumpAndSettle();
        expect(find.text('A 0 m · Radio 50 m'), findsOneWidget);
      });

      testWidgets('ubicación válida, imprecisa y fuera', (tester) async {
        final equipo = FakeDeviceServices();
        await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
        // Hora, sucursal, última marca y botón, en ese orden.
        final alturas = [
          for (final f in [
            find.text('07:58:00'),
            find.text('Centro'),
            find.text('Sin marcas hoy'),
            find.byType(PrimaryButton),
          ])
            tester.getTopLeft(f).dy,
        ];
        expect(alturas, [...alturas]..sort());
        expect(find.bySemanticsLabel('Dentro del área'), findsOneWidget);
        expect(find.text('Centro'), findsOneWidget);
        expect(_botonActivo(tester), isTrue);

        equipo
          ..precision = 80
          ..emitir();
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Precisión insuficiente'), findsOneWidget);
        _unSoloMensaje('Señal GPS débil. Tu marca podría quedar en revisión.');
        expect(_botonActivo(tester), isTrue);

        equipo
          ..precision = 10
          ..latitud = -17.79
          ..emitir();
        await tester.pumpAndSettle();
        expect(find.bySemanticsLabel('Fuera del área'), findsOneWidget);
        _unSoloMensaje('Acércate para marcar.');
        expect(_botonActivo(tester), isFalse);
      });

      testWidgets('horario y última marca de cualquier origen', (tester) async {
        for (final (ultima, semantica, estado) in [
          (
            Marcacion(instante: inicio, dispositivo: 'ZKTeco Puerta 2'),
            'Última marca a las 07:58. ${FuenteMarca.biometrico.etiqueta}',
            null,
          ),
          (marca(inicio), 'Última marca a las 07:58. Celular. Válida', null),
          (
            marca(inicio, estado: EstadoMarca.pendiente),
            'Última marca a las 07:58. Celular. En revisión',
            'En revisión',
          ),
          (
            marca(inicio, estado: EstadoMarca.rechazada),
            'Última marca a las 07:58. Celular. Rechazada',
            'Rechazada',
          ),
        ]) {
          await _abrir(
            tester,
            v,
            repo: RepositorioDoble(actual: contexto(ultima: ultima)),
            equipo: FakeDeviceServices(),
          );
          expect(find.text('07:58'), findsOneWidget);
          expect(find.bySemanticsLabel(semantica), findsOneWidget);
          expect(find.textContaining('ZKTeco'), findsNothing);
          expect(
            find.byType(EstadoMarcaLabel),
            estado == null ? findsNothing : findsOneWidget,
          );
          expect(find.text('Horario'), findsNothing, reason: 'sin horario');
          await tester.pumpWidget(const SizedBox());
        }
      });

      testWidgets('huella, envío y marca válida', (tester) async {
        final equipo = FakeDeviceServices()
          ..esperaBiometria = Completer<void>()
          ..esperaFirma = Completer<void>();
        await _abrir(tester, v, repo: RepositorioDoble(), equipo: equipo);
        await _marcar(tester);
        expect(find.text('Verificando identidad…'), findsOneWidget);
        expect(_botonActivo(tester), isFalse);
        equipo.esperaBiometria!.complete();
        await tester.pump();
        await tester.pump();
        expect(find.text('Preparando…'), findsOneWidget);
        equipo.esperaFirma!.complete();
        await tester.pumpAndSettle();
        expect(find.text('mensaje del servidor'), findsOneWidget);
        expect(find.text('07:58:00'), findsNothing, reason: 'no se repite');
        await tester.tap(find.text('Listo'));
        await tester.pumpAndSettle();
        expect(find.byType(MarcarAsistenciaSheet), findsNothing);
      });

      for (final (estado, propio) in [
        (EstadoMarca.valida, 'Marca registrada a las 07:58'),
        (EstadoMarca.pendiente, 'Marca de las 07:58 en revisión'),
        (EstadoMarca.rechazada, 'Marca de las 07:58 rechazada'),
      ]) {
        testWidgets('${estado.codigo}: el mensaje de ManPower o, si llega '
            'vacío, uno propio', (tester) async {
          for (final mensaje in ['mensaje del servidor', '']) {
            await _abrir(
              tester,
              v,
              repo: RepositorioDoble(
                respuestas: [
                  ResultadoMarcacion(
                    id: 'id',
                    estado: estado,
                    estadoCodigo: estado.codigo,
                    instante: inicio,
                    mensaje: mensaje,
                  ),
                ],
              ),
              equipo: FakeDeviceServices(),
            );
            await _marcar(tester);
            await tester.pumpAndSettle();
            expect(
              find.text(mensaje.isEmpty ? propio : mensaje),
              findsOneWidget,
            );
            expect(
              find.textContaining('07:58'),
              mensaje.isEmpty ? findsOneWidget : findsNothing,
            );
            await tester.pumpWidget(const SizedBox());
          }
        });
      }

      testWidgets('incierta: salida explícita tras ver los registros', (
        tester,
      ) async {
        final (repo, historial) = _incierto();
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
        final antes = historial.consultas;
        await _verRegistros(tester);
        expect(historial.consultas, antes + 1, reason: 'recién pedidos');
        expect(find.byType(MarcaFila), findsNWidgets(2));
        await _ver(tester, salida);

        await _ver(tester, salida);
        await tester.tap(salida);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Cancelar'));
        await tester.pumpAndSettle();
        expect(find.text('Por confirmar'), findsOneWidget);

        await _ver(tester, salida);
        await tester.tap(salida);
        await tester.pumpAndSettle();
        final consultas = historial.consultas;
        await tester.tap(find.text('No aparece'));
        await tester.pumpAndSettle();
        expect(
          historial.consultas,
          greaterThan(consultas),
          reason: 'se comprueba otra',
        );
        expect(find.text('Ya puedes volver a marcar.'), findsOneWidget);
        expect(_botonActivo(tester), isTrue);
        expect(repo.enviadas, hasLength(1), reason: 'nunca repite solo');
        repo.respuestas.add(resultado(EstadoMarca.valida));
        await _marcar(tester);
        await tester.pumpAndSettle();
        expect(repo.enviadas, hasLength(2));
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
        expect(
          find.text('Marcar asistencia'),
          findsOneWidget,
          reason: 'título',
        );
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
        expect(find.text('Listo'), findsOneWidget, reason: 'hay que esperar');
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
    expect(find.text('Buscando ubicación…'), findsOneWidget);
    expect(_botonActivo(tester), isFalse);
    await tester.pump(const Duration(seconds: 4));
    expect(find.textContaining('Señal GPS débil'), findsOneWidget);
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
    final antes = tester.widget(find.byType(BottomSheetLayout));
    final seccion = tester.widget(find.byType(TarjetaSucursal));
    reloj.avanzar(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('07:58:01'), findsOneWidget);
    expect(tester.widget(find.byType(TarjetaSucursal)), same(seccion));
    equipo
      ..latitud = -17.7834
      ..emitir();
    await tester.pump();
    await tester.pump();
    expect(find.text('A 11 m · Radio 50 m'), findsOneWidget);
    expect(tester.widget(find.byType(BottomSheetLayout)), same(antes));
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
    expect(find.textContaining('Hora provisional'), findsOneWidget);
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
    expect(find.textContaining('Hora provisional'), findsNothing);
    expect(
      find.bySemanticsLabel(RegExp('Hora oficial de Bolivia')),
      findsOneWidget,
    );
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

  group('registros del intento', () {
    final salida = find.text('Mi marca no aparece');

    testWidgets('con error o incompletos no se puede descartar', (
      tester,
    ) async {
      final (repo, historial) = _incierto();
      await _abrir(
        tester,
        _variantes.first,
        repo: repo,
        equipo: FakeDeviceServices(),
        historial: historial,
      );
      await _marcar(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));

      historial.fallo = const SinRespuestaConcluyente.sinRed();
      await _verRegistros(tester);
      expect(find.text('No pudimos cargar tus registros.'), findsOneWidget);
      expect(find.byType(MarcaFila), findsNothing);
      expect(salida, findsNothing);

      historial
        ..fallo = null
        ..completo = false;
      await _tocar(tester, 'Reintentar');
      await tester.pumpAndSettle();
      expect(find.text('Información incompleta.'), findsOneWidget);
      expect(salida, findsNothing);

      historial.completo = true;
      await _tocar(tester, 'Reintentar');
      await tester.pumpAndSettle();
      expect(salida, findsOneWidget);

      // Si después fallan, deja de poderse.
      historial.fallo = const SinRespuestaConcluyente.sinRed();
      await _tocar(tester, 'Comprobar de nuevo');
      await tester.pumpAndSettle();
      expect(salida, findsNothing);
    });

    /// Hoja con «Mi marca no aparece» ya disponible.
    Future<(RepositorioDoble, Registros)> conSalida(WidgetTester tester) async {
      final (repo, historial) = _incierto();
      await _abrir(
        tester,
        _variantes.first,
        repo: repo,
        equipo: FakeDeviceServices(),
        historial: historial,
      );
      await _marcar(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      await _verRegistros(tester);
      expect(salida, findsOneWidget);
      return (repo, historial);
    }

    testWidgets('historial incompleto al descartar: el intento sigue '
        'pendiente y la salida vuelve al completarse', (tester) async {
      final (repo, historial) = await conSalida(tester);
      await _tocar(tester, 'Mi marca no aparece');
      await tester.pumpAndSettle();
      historial.completo = false;
      await tester.tap(find.text('No aparece'));
      await tester.pumpAndSettle();
      expect(find.text('Por confirmar'), findsOneWidget);
      expect(find.text('Faltan registros. Vuelve a comprobar.'), findsOne);
      expect(salida, findsNothing);

      // Completar solo lo mostrado no basta: falta que se compruebe.
      historial.completo = true;
      await _tocar(tester, 'Reintentar');
      await tester.pumpAndSettle();
      expect(find.byType(MarcaFila), findsNWidgets(2));
      expect(salida, findsNothing);

      await _tocar(tester, 'Comprobar de nuevo');
      await tester.pumpAndSettle();
      expect(salida, findsOneWidget);
      await _tocar(tester, 'Mi marca no aparece');
      await tester.pumpAndSettle();
      await tester.tap(find.text('No aparece'));
      await tester.pumpAndSettle();
      expect(find.text('Ya puedes volver a marcar.'), findsOneWidget);
      expect(repo.enviadas, hasLength(1));
    });

    testWidgets('una comprobación fallida retira la salida aunque se vuelvan '
        'a ver los registros', (tester) async {
      final (repo, _) = await conSalida(tester);
      // Falla el contexto: los registros siguen a la vista.
      repo.falloContexto = const SinRespuestaConcluyente.sinRed();
      await _tocar(tester, 'Comprobar de nuevo');
      await tester.pumpAndSettle();
      expect(find.byType(MarcaFila), findsNWidgets(2));
      expect(salida, findsNothing);

      await _tocar(tester, 'Mis registros');
      await tester.pumpAndSettle();
      await _verRegistros(tester);
      expect(find.byType(MarcaFila), findsNWidgets(2));
      expect(salida, findsNothing);

      repo.falloContexto = null;
      await _tocar(tester, 'Comprobar de nuevo');
      await tester.pumpAndSettle();
      expect(salida, findsOneWidget);
    });

    testWidgets('mientras cargan no cuentan como vistos', (tester) async {
      final (repo, historial) = _incierto();
      await _abrir(
        tester,
        _variantes.first,
        repo: repo,
        equipo: FakeDeviceServices(),
        historial: historial,
      );
      await _marcar(tester);
      await tester.pumpAndSettle();
      await tester.pump(const Duration(minutes: 2));
      historial.espera = Completer<void>();
      await _verRegistros(tester);
      expect(salida, findsNothing);
      // Plegarlos antes de que lleguen tampoco.
      await _tocar(tester, 'Mis registros');
      historial.espera!.complete();
      historial.espera = null;
      await tester.pumpAndSettle();
      final envio = ProviderScope.containerOf(
        tester.element(find.byType(MarcarAsistenciaSheet)),
      ).read(envioMarcacionViewModelProvider);
      expect((envio as PorConfirmar).puedeDescartar, isFalse);
    });

    testWidgets('solo del celular, y de los dos días si cruza medianoche', (
      tester,
    ) async {
      // 23:59:50 del 11 en Bolivia.
      final desde = DateTime.utc(2026, 12, 12, 3, 59, 50);
      final reloj = RelojDePrueba.instalar(telefono: desde);
      final repo = RepositorioDoble(
        actual: contexto(hora: desde),
        respuestas: [const SinRespuestaConcluyente()],
      );
      late ProviderContainer contenedor;
      repo.alEnviar = () {
        reloj.avanzar(const Duration(minutes: 1));
        contenedor.read(businessDayProvider.notifier).check();
        repo.actual = contexto(hora: desde.add(const Duration(minutes: 1)));
      };
      final historial = Registros()
        ..marcas = [
          marca(desde.add(const Duration(seconds: 5))),
          marca(desde.add(const Duration(seconds: 15))),
          marca(
            desde.add(const Duration(seconds: 20)),
            fuente: FuenteMarca.biometrico,
          ),
        ];
      await _abrir(
        tester,
        _variantes.first,
        repo: repo,
        equipo: FakeDeviceServices(),
        historial: historial,
      );
      contenedor = ProviderScope.containerOf(
        tester.element(find.byType(MarcarAsistenciaSheet)),
      );
      await _marcar(tester);
      await tester.pumpAndSettle();
      await _verRegistros(tester);
      expect(
        historial.periodos.last,
        PeriodoAsistencia(DateTime(2026, 12, 11), DateTime(2026, 12, 12)),
      );
      expect(find.byType(MarcaFila), findsNWidgets(2));
      expect(find.textContaining('11 dic'), findsOneWidget);
      expect(find.textContaining('12 dic'), findsOneWidget);
    });
  });

  for (final (biometria, mensaje) in [
    (
      ResultadoBiometria.noDisponible,
      'Activa la huella o el rostro en Ajustes para marcar.',
    ),
    (
      ResultadoBiometria.bloqueada,
      'Biometría bloqueada. Desbloquea el celular e inténtalo de nuevo.',
    ),
    (ResultadoBiometria.ocupada, 'Sensor ocupado. Inténtalo de nuevo.'),
    (
      ResultadoBiometria.noReconocida,
      'Confirma tu huella o rostro para marcar.',
    ),
  ]) {
    for (final v in _variantes) {
      testWidgets('biometría ${biometria.name}: «Reintentar» vuelve a pedirla '
          '(${v.nombre})', (tester) async {
        final equipo = FakeDeviceServices()..biometriaDa = biometria;
        final repo = RepositorioDoble();
        await _abrir(tester, v, repo: repo, equipo: equipo);
        await _marcar(tester);
        await tester.pumpAndSettle();
        expect(find.text(mensaje), findsOneWidget);
        expect(repo.enviadas, isEmpty);
        equipo.biometriaDa = ResultadoBiometria.verificada;
        await _tocar(tester, 'Reintentar');
        await tester.pumpAndSettle();
        expect(equipo.biometrias, 2);
        expect(find.text('mensaje del servidor'), findsOneWidget);
      });
    }
  }

  testWidgets('cancelar la huella: la hoja vuelve a como estaba', (
    tester,
  ) async {
    final repo = RepositorioDoble();
    await _abrir(
      tester,
      _variantes.first,
      repo: repo,
      equipo: FakeDeviceServices()..biometriaDa = ResultadoBiometria.cancelada,
    );
    await _marcar(tester);
    await tester.pumpAndSettle();
    expect(find.text('Reintentar'), findsNothing);
    expect(_botonActivo(tester), isTrue);
    expect(repo.enviadas, isEmpty);
  });

  testWidgets('un resultado que llega mientras la hoja se cierra se ve al '
      'reabrir, y solo una vez más', (tester) async {
    final equipo = FakeDeviceServices()..esperaFirma = Completer<void>();
    await _abrir(
      tester,
      _variantes.first,
      repo: RepositorioDoble(),
      equipo: equipo,
    );
    await _marcar(tester);
    await tester.tap(find.bySemanticsLabel('Cerrar'));
    await tester.pump();
    // La hoja sigue bajando cuando llega y se dibuja la respuesta.
    equipo.esperaFirma!.complete();
    for (var i = 0; i < 5; i++) {
      await tester.pump();
    }
    expect(find.text('mensaje del servidor'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.byType(MarcarAsistenciaSheet), findsNothing);

    await reabrirHoja(tester);
    await tester.pumpAndSettle();
    expect(find.text('mensaje del servidor'), findsOneWidget);
    await tester.tap(find.text('Listo'));
    await tester.pumpAndSettle();
    await reabrirHoja(tester);
    await tester.pumpAndSettle();
    expect(find.text('mensaje del servidor'), findsNothing);
    expect(_botonActivo(tester), isTrue);
  });
}
