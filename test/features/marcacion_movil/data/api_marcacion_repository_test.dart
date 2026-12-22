import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/features/marcacion_movil/data/api_marcacion_repository.dart';
import 'package:man_power_app/features/marcacion_movil/domain/intento_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/registrar_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';

import '../../../support/fake_api_backend.dart';
import '../../../support/reloj_negocio.dart';
import '../dobles.dart';

const _equipo = '0f8fad5b-d9cb-469f-a165-70867728950e';
const _contexto = '/movil/marcacion/contexto';
const _desafio = '/movil/marcacion/desafio';
const _marcar = '/movil/marcaciones';

class _Sesion implements SessionGate {
  @override
  int serie = 1;

  @override
  Future<void>? get renovacionEnCurso => null;
}

ApiResponse _error(int estado, String? codigo, [String mensaje = 'detalle']) =>
    ApiResponse(
      estado,
      jsonEncode({'statusCode': estado, 'code': ?codigo, 'message': mensaje}),
    );

void main() {
  late FakeApiBackend backend;
  late ApiMarcacionRepository repositorio;
  late _Sesion sesion;
  final horas = <(DateTime, Duration, Duration)>[];

  setUp(() {
    horas.clear();
    sesion = _Sesion();
    backend = FakeApiBackend(
      latency: Duration.zero,
      reloj: FakeServerClock(inicio),
    );
    final token = backend.auth.iniciarEnEquipo(_equipo);
    repositorio = ApiMarcacionRepository(
      api: ApiClient(transport: backend, token: () => token, session: sesion),
      alRecibirHoraServidor: (hora, {required latency, required wallLatency}) =>
          horas.add((hora, latency, wallLatency)),
    );
  });

  SolicitudMarcacion solicitud(String nonce) => SolicitudMarcacion(
    peticion: PeticionMarcacion.preparar(
      nonce: nonce,
      installationId: _equipo,
      ubicacion: TelefonoDoble().posicion(),
      fechaHoraDispositivo: backend.reloj.nowUtc,
      biometriaVerificada: false,
    ),
    firma: 'ZmlybWE=',
    tokenIntegridad: 'simulado-ok',
  );

  Future<RegistrarMarcacion> caso() async {
    final telefono = TelefonoDoble();
    return RegistrarMarcacion(
      repositorio: repositorio,
      firma: telefono,
      integridad: telefono,
      biometria: telefono,
      ubicacion: telefono,
      reloj: telefono,
      sesionActual: () => 1,
    );
  }

  Future<DesenlaceMarcacion> marcarEnPantalla() async {
    final registrar = await caso();
    final pantalla = await repositorio.obtenerContexto();
    return registrar(contexto: pantalla);
  }

  test('contexto, desafío y marca contra el contrato', () async {
    final contexto = await repositorio.obtenerContexto();
    expect(contexto.habilitada, isTrue);
    expect(contexto.geocercas.single.nombre, 'Sucursal Centro');
    expect(horas.single.$1, inicio);
    expect(horas.single.$2, greaterThanOrEqualTo(Duration.zero));

    final desafio = await repositorio.solicitarDesafio();
    final resultado = await repositorio.registrar(solicitud(desafio.nonce));
    expect(resultado.estadoCodigo, 'VALIDA');
    expect(backend.marcacion(1042).registros, hasLength(1));
  });

  test('el teléfono durmió durante el contexto: esa hora no sirve', () async {
    final reloj = RelojDePrueba.instalar(telefono: inicio);
    backend.interceptarSiguiente('GET', '/movil/marcacion/contexto', (
      procesar,
    ) {
      reloj.suspender(const Duration(minutes: 5));
      return procesar();
    });
    await repositorio.obtenerContexto();
    final (hora, latencia, pared) = horas.single;
    expect(pared, const Duration(minutes: 5));
    expect(
      reloj.reloj.acceptSample(
        serverUtc: hora,
        latency: latencia,
        wallLatency: pared,
        source: .context,
      ),
      isFalse,
    );
  });

  group('errores del contrato', () {
    final casos = <(int, String?, Matcher)>[
      (400, null, isA<MarcacionRechazadaPorServidor>()),
      (401, 'EQUIPO_BLOQUEADO', _equipoCon(MotivoEquipo.bloqueado)),
      (403, 'EQUIPO_REQUERIDO', _equipoCon(MotivoEquipo.requerido)),
      (409, 'EQUIPO_NO_COINCIDE', _equipoCon(MotivoEquipo.noCoincide)),
      (403, 'EMPLEADO_NO_VINCULADO', isA<MarcacionRechazadaPorServidor>()),
      (403, 'FIRMA_INVALIDA', isA<FirmaInvalida>()),
      (403, 'MARCACION_DESHABILITADA', isA<MarcacionDeshabilitada>()),
      (429, 'MARCA_MUY_SEGUIDA', isA<MarcaMuySeguida>()),
      (409, 'NONCE_USADO_O_VENCIDO', isA<NonceUsadoOVencido>()),
      (401, null, isA<MarcacionRechazadaPorServidor>()),
      (408, null, isA<SinRespuestaConcluyente>()),
      (500, null, isA<SinRespuestaConcluyente>()),
      (502, null, isA<SinRespuestaConcluyente>()),
      (503, null, isA<SinRespuestaConcluyente>()),
    ];
    for (final (estado, codigo, esperado) in casos) {
      test('$estado ${codigo ?? 'sin código'}', () async {
        backend.interceptarSiguiente(
          'POST',
          _marcar,
          (_) => _error(estado, codigo),
        );
        await expectLater(
          repositorio.registrar(solicitud('n')),
          throwsA(esperado),
        );
        expect(backend.marcacion(1042).registros, isEmpty);
      });
    }

    test('el backend falso responde sus propios códigos', () async {
      await expectLater(
        repositorio.registrar(solicitud('no-existe')),
        throwsA(isA<NonceUsadoOVencido>()),
      );
      backend.marcacion(1042).habilitada = false;
      await expectLater(
        repositorio.registrar(solicitud('n')),
        throwsA(isA<MarcacionDeshabilitada>()),
      );
    });
  });

  group('201 ilegible: incierto, nunca un error concluyente', () {
    const cuerpos = [
      '',
      'no es json',
      '[]',
      '{}',
      '{"id":"1","estado":"VALIDA","fechaMarcacion":"ayer"}',
      '{"id":"1","estado":7,"fechaMarcacion":"2026-12-11T11:58:00Z"}',
    ];
    for (final cuerpo in cuerpos) {
      test('cuerpo «$cuerpo»', () async {
        backend.interceptarSiguiente(
          'POST',
          _marcar,
          (_) => ApiResponse(201, cuerpo),
        );
        await expectLater(
          repositorio.registrar(solicitud('n')),
          throwsA(isA<SinRespuestaConcluyente>()),
        );
      });
    }
  });

  group('cortes de red', () {
    for (final (nombre, ruta, metodo) in [
      ('contexto', _contexto, 'GET'),
      ('desafío', _desafio, 'POST'),
    ]) {
      test('en el $nombre no se envió nada: no es «por confirmar»', () async {
        final registrar = await caso();
        final pantalla = await repositorio.obtenerContexto();
        backend.interceptarSiguiente(
          metodo,
          ruta,
          (_) => throw const SocketException('corte'),
        );
        final desenlace = await registrar(contexto: pantalla);
        expect(
          desenlace,
          isA<MarcacionNoRealizada>().having(
            (d) => d.error.message,
            'mensaje',
            'Necesitas conexión para marcar.',
          ),
        );
        expect(backend.marcacion(1042).registros, isEmpty);
      });
    }

    test('antes de guardar: por confirmar y no hay marca', () async {
      backend.interceptarSiguiente(
        'POST',
        _marcar,
        (_) => throw const SocketException('corte'),
      );
      expect(await marcarEnPantalla(), isA<MarcacionPorConfirmar>());
      expect(backend.marcacion(1042).registros, isEmpty);
    });

    test('después de guardar: por confirmar, sin reenviar', () async {
      var envios = 0;
      backend.interceptarSiguiente('POST', _marcar, (procesar) {
        envios++;
        procesar();
        throw const SocketException('corte');
      });
      expect(await marcarEnPantalla(), isA<MarcacionPorConfirmar>());
      expect(envios, 1);
      expect(backend.marcacion(1042).registros, hasLength(1));
    });
  });

  test('un cambio de sesión se propaga sin traducir', () async {
    backend.interceptarSiguiente('POST', _marcar, (procesar) {
      sesion.serie = 2;
      return procesar();
    });
    await expectLater(
      repositorio.registrar(solicitud('n')),
      throwsA(isA<SessionChangedException>()),
    );
  });
}

Matcher _equipoCon(MotivoEquipo motivo) =>
    isA<EquipoNoAutorizado>().having((e) => e.motivo, 'motivo', motivo);
