import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/marcacion_movil/data/ubicacion_equipo.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';

import '../dobles.dart';

Map<String, Object> _lectura({
  double precision = 10,
  int edadMs = 500,
  bool simulada = false,
  double latitud = -17.7833,
}) => {
  'latitud': latitud,
  'longitud': -63.1821,
  'precisionMetros': precision,
  'edadMs': edadMs,
  'simulada': simulada,
};

Matcher _causa(CausaUbicacion causa) =>
    isA<UbicacionNoDisponible>().having((e) => e.causa, 'causa', causa);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final mensajero =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  const metodos = MethodChannel(UbicacionEquipo.canalMetodos);
  const posiciones = EventChannel(UbicacionEquipo.canalPosiciones);

  late String estado;
  late List<MethodCall> llamadas;
  MockStreamHandlerEventSink? gps;
  void Function()? alEncender;
  var encendidos = 0;
  var apagados = 0;

  setUp(() {
    estado = 'ok';
    llamadas = [];
    gps = null;
    alEncender = null;
    encendidos = 0;
    apagados = 0;
    mensajero.setMockMethodCallHandler(metodos, (llamada) async {
      llamadas.add(llamada);
      return llamada.method == 'abrirAjustes' ? true : estado;
    });
    mensajero.setMockStreamHandler(
      posiciones,
      MockStreamHandler.inline(
        onListen: (_, eventos) {
          if (estado != 'ok') {
            eventos.error(code: estado);
            return;
          }
          encendidos++;
          gps = eventos;
          alEncender?.call();
        },
        onCancel: (_) {
          apagados++;
          gps = null;
        },
      ),
    );
  });

  tearDown(() {
    mensajero.setMockMethodCallHandler(metodos, null);
    mensajero.setMockStreamHandler(posiciones, null);
  });

  // Los plazos normales no llegan a cumplirse; la prueba que necesita uno
  // vencido lo pone a cero. Así nada depende de lo rápida que vaya la máquina.
  UbicacionEquipo equipo({
    Duration limite = const Duration(seconds: 15),
    Duration esperaPrecision = const Duration(seconds: 4),
  }) => UbicacionEquipo(
    reloj: TelefonoDoble(),
    limite: limite,
    esperaPrecision: esperaPrecision,
  );

  test(
    'entrega lo que informa el sistema y apaga el GPS al cancelar',
    () async {
      final recibidas = <UbicacionMarcacion>[];
      final escucha = equipo().observar().listen(recibidas.add);
      await pumpEventQueue();
      expect(encendidos, 1);
      gps!.success(_lectura(simulada: true, edadMs: 1200));
      await pumpEventQueue();
      expect(recibidas.single.simulada, isTrue);
      expect(
        recibidas.single.edadAlRecibir,
        const Duration(milliseconds: 1200),
      );
      expect(recibidas.single.recibidaEn.utc, inicio);
      await escucha.cancel();
      await pumpEventQueue();
      expect(apagados, 1);
    },
  );

  test('una lectura incompleta se descarta: nada se supone', () async {
    final recibidas = <UbicacionMarcacion>[];
    final escucha = equipo().observar().listen(recibidas.add);
    await pumpEventQueue();
    gps!.success(_lectura()..remove('simulada'));
    await pumpEventQueue();
    expect(recibidas, isEmpty);
    await escucha.cancel();
  });

  test('la precisión desconocida llega negativa', () async {
    final futura = equipo().obtenerPosicion();
    await pumpEventQueue();
    gps!.success(_lectura(precision: -1));
    final posicion = await futura;
    expect(posicion.defectos, [ProblemaUbicacion.precisionInvalida]);
  });

  test('una lectura peor no tapa a una precisa reciente', () async {
    final recibidas = <double>[];
    final escucha = equipo().observar().listen(
      (p) => recibidas.add(p.precisionMetros),
    );
    await pumpEventQueue();
    gps!.success(_lectura(precision: 8));
    gps!.success(_lectura(precision: 90));
    gps!.success(_lectura(precision: 12));
    await pumpEventQueue();
    expect(recibidas, [8, 12]);
    await escucha.cancel();
  });

  test('espera a que mejore la precisión y apaga el GPS', () async {
    final futura = equipo().obtenerPosicion();
    await pumpEventQueue();
    gps!.success(_lectura(precision: 60));
    await pumpEventQueue();
    gps!.success(_lectura(precision: 15));
    expect((await futura).precisionMetros, 15);
    await pumpEventQueue();
    expect(apagados, 1);
  });

  test('sin mejora devuelve la mejor tras la espera', () async {
    final futura = equipo(esperaPrecision: Duration.zero).obtenerPosicion();
    await pumpEventQueue();
    gps!.success(_lectura(precision: 40));
    expect((await futura).precisionMetros, 40);
  });

  test('una posición antigua no vale como nueva', () async {
    // Llega nada más encender: antes de que venza el plazo.
    alEncender = () => gps!.success(_lectura(edadMs: 60000));
    await expectLater(
      equipo(limite: Duration.zero).obtenerPosicion(),
      throwsA(
        isA<UbicacionNoDisponible>().having((e) => e.problemas, 'problemas', [
          ProblemaUbicacion.antigua,
        ]),
      ),
    );
    await pumpEventQueue();
    expect(apagados, 1);
  });

  test('sin señal termina por su propio límite', () async {
    await expectLater(
      equipo(limite: Duration.zero).obtenerPosicion(),
      throwsA(_causa(CausaUbicacion.sinPosicion)),
    );
    await pumpEventQueue();
    expect(apagados, 1);
  });

  test('obtener mientras se observa comparte la escucha nativa', () async {
    final servicio = equipo();
    final escucha = servicio.observar().listen((_) {});
    await pumpEventQueue();
    final futura = servicio.obtenerPosicion();
    await pumpEventQueue();
    gps!.success(_lectura());
    await futura;
    await pumpEventQueue();
    expect(encendidos, 1);
    expect(apagados, 0, reason: 'la pantalla sigue observando');
    await escucha.cancel();
    await pumpEventQueue();
    expect(apagados, 1);
  });

  for (final causa in [
    CausaUbicacion.permisoDenegado,
    CausaUbicacion.permisoBloqueado,
    CausaUbicacion.gpsApagado,
    CausaUbicacion.soloAproximada,
  ]) {
    test('falla con la causa ${causa.name} sin encender el GPS', () async {
      estado = causa.name;
      expect(await equipo().estadoPermiso(), causa);
      final observada = equipo().observar();
      await expectLater(observada, emitsError(_causa(causa)));
      await expectLater(equipo().obtenerPosicion(), throwsA(_causa(causa)));
      expect(encendidos, 0);
      expect(llamadas.map((l) => l.method), isNot(contains('pedirPermiso')));
    });
  }

  test('solo pedirPermiso pregunta, también justo tras una negativa', () async {
    estado = 'permisoDenegado';
    final servicio = equipo();
    expect(await servicio.pedirPermiso(), CausaUbicacion.permisoDenegado);
    estado = 'ok';
    expect(await servicio.pedirPermiso(), isNull);
    expect(await servicio.estadoPermiso(), isNull);
    expect(llamadas.map((l) => l.method), [
      'pedirPermiso',
      'pedirPermiso',
      'estadoPermiso',
    ]);
  });

  test('la app se oculta con una marca a medias: termina y se apaga', () async {
    final futura = equipo().obtenerPosicion();
    final esperado = expectLater(
      futura,
      throwsA(_causa(CausaUbicacion.sinPosicion)),
    );
    await pumpEventQueue();
    gps!.error(code: 'sinPosicion');
    await esperado;
    await pumpEventQueue();
    expect(apagados, 1);
  });

  test('un error nativo durante la escucha llega con su causa', () async {
    final errores = <Object>[];
    final escucha = equipo().observar().listen((_) {}, onError: errores.add);
    await pumpEventQueue();
    gps!.error(code: 'gpsApagado');
    await pumpEventQueue();
    expect(errores.single, _causa(CausaUbicacion.gpsApagado));
    await escucha.cancel();
  });

  test('abre los ajustes que corresponden a la causa', () async {
    final servicio = equipo();
    await servicio.abrirAjustes(CausaUbicacion.gpsApagado);
    await servicio.abrirAjustes(CausaUbicacion.permisoBloqueado);
    expect(llamadas.map((l) => (l.arguments as Map)['destino']), [
      'ubicacion',
      'app',
    ]);
  });
}
