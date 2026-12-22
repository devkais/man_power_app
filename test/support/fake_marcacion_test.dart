import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_transport.dart';

import 'fake_api_backend.dart';

void main() {
  const equipo = '0f8fad5b-d9cb-469f-a165-70867728950e';
  late FakeApiBackend backend;
  var headers = <String, String>{};

  Future<ApiResponse> pedir(String method, String path, [Object? body]) =>
      backend.send(
        ApiRequest(method: method, path: path, headers: headers, body: body),
      );

  Map<String, dynamic> datos(ApiResponse r) =>
      jsonDecode(r.body) as Map<String, dynamic>;

  Future<String> desafio() async {
    final r = await pedir('POST', '/movil/marcacion/desafio');
    expect(r.statusCode, 201);
    return datos(r)['nonce'] as String;
  }

  Map<String, dynamic> marca(String nonce) => {
    'nonce': nonce,
    'installationId': equipo,
    'latitud': -17.7833,
    'longitud': -63.1821,
    'precisionMetros': 10,
    'fechaHoraTelefono': backend.reloj.nowUtc.toIso8601String(),
    'ubicacionSimulada': false,
    'tokenIntegridad': 'simulado-ok',
    'verificacionBiometrica': 'NINGUNA',
    'firma': 'ZmlybWEtZGUtcHJ1ZWJh',
  };

  setUp(() async {
    backend = FakeApiBackend(latency: Duration.zero);
    headers = {};
    final login = {
      'username': 'mgarcia',
      'password': 'clave123',
      'installationId': equipo,
      'plataforma': 'android',
      'appVersion': '1.0.0',
      'clavePublica': 'c2ltdWxhZG8=',
    };
    final pendiente = await pedir('POST', '/auth/login', login);
    expect(pendiente.statusCode, 403);
    expect(datos(pendiente)['code'], 'EQUIPO_PENDIENTE');
    backend.auth.aprobar('mgarcia', equipo);
    final acceso = await pedir('POST', '/auth/login', login);
    expect(acceso.statusCode, 200);
    final sesion = datos(acceso);
    expect((sesion['user'] as Map)['empleadoId'], 1042);
    headers = {'Authorization': 'Bearer ${sesion['accessToken']}'};
  });

  test('contexto y marcas programadas sin datos sensibles', () async {
    final contexto = await pedir('GET', '/movil/marcacion/contexto');
    expect(contexto.statusCode, 200);
    expect(datos(contexto)['ultimaMarca']['fuente'], 'BIOMETRICO');
    await desafio();
    final nonce = await desafio();
    final r = await pedir(
      'POST',
      '/movil/marcaciones',
      {...marca(nonce)}..remove('tokenIntegridad'),
    );
    expect(r.statusCode, 201);
    expect(datos(r)['estado'], 'PENDIENTE');
    backend.marcacion(1042).resolver(datos(r)['id'] as String, 'APROBADA');
    final registro = backend.marcacion(1042).registros.single;
    expect(registro['estado'], 'APROBADA');
    expect(registro.containsKey('firma'), isFalse);
    expect(registro.containsKey('latitud'), isFalse);
  });

  test('valida campos, equipo, frecuencia y vencimiento', () async {
    final nonce = await desafio();
    final body = marca(nonce);
    expect(
      (await pedir('POST', '/movil/marcaciones', {
        ...body,
        'empleadoId': 99,
      })).statusCode,
      400,
    );
    final distinto = await pedir('POST', '/movil/marcaciones', {
      ...body,
      'installationId': '0f8fad5b-d9cb-469f-a165-70867728950f',
    });
    expect(distinto.statusCode, 409);
    expect((await pedir('POST', '/movil/marcaciones', body)).statusCode, 201);
    expect((await pedir('POST', '/movil/marcaciones', body)).statusCode, 429);
    backend.reloj.avanzar(const Duration(seconds: 61));
    final usado = await pedir('POST', '/movil/marcaciones', body);
    expect(usado.statusCode, 409);
    expect(datos(usado)['code'], 'NONCE_USADO_O_VENCIDO');
    final vencido = await desafio();
    backend.reloj.avanzar(const Duration(seconds: 61));
    expect(
      (await pedir('POST', '/movil/marcaciones', marca(vencido))).statusCode,
      409,
    );
  });

  test('respeta el interruptor y conserva rechazos', () async {
    final sim = backend.marcacion(1042);
    sim.habilitada = false;
    expect(
      datos(await pedir('GET', '/movil/marcacion/contexto'))['habilitada'],
      false,
    );
    final body = marca(await desafio());
    expect((await pedir('POST', '/movil/marcaciones', body)).statusCode, 403);
    sim.habilitada = true;
    final r = await pedir('POST', '/movil/marcaciones', {
      ...body,
      'tokenIntegridad': 'simulado-falla',
    });
    expect(r.statusCode, 201);
    expect(datos(r)['estado'], 'RECHAZADA');
    expect(sim.registros.single['estado'], 'RECHAZADA');
  });

  test(
    'mezcla reloj y celular y refleja la aprobación en el reporte',
    () async {
      final r = await pedir('POST', '/movil/marcaciones', {
        ...marca(await desafio()),
        'tokenIntegridad': 'otro',
      });
      expect(r.statusCode, 201);
      final id = datos(r)['id'] as String;
      final query = {'fechaInicio': '2026-12-08', 'fechaFin': '2026-12-08'};
      Future<Map<String, dynamic>> consultar(
        String path, [
        Map<String, String> extras = const {},
      ]) async {
        final respuesta = await backend.send(
          ApiRequest(
            method: 'GET',
            path: path,
            headers: headers,
            query: {...query, ...extras},
          ),
        );
        expect(respuesta.statusCode, 200);
        return datos(respuesta);
      }

      final historial = await consultar('/mis-asistencias/marcaciones', {
        'limit': '1',
      });
      expect(historial['total'], greaterThan(1));
      expect(historial['totalPages'], historial['total']);
      expect((historial['data'] as List).single['fuente'], 'MOVIL');
      final segunda = await consultar('/mis-asistencias/marcaciones', {
        'limit': '1',
        'page': '2',
      });
      expect((segunda['data'] as List).single['fuente'], 'BIOMETRICO');
      expect((await consultar('/mis-asistencias'))['marcasPendientes'], 1);
      backend.marcacion(1042).resolver(id, 'APROBADA');
      expect((await consultar('/mis-asistencias'))['marcasPendientes'], 0);
      final contexto = datos(await pedir('GET', '/movil/marcacion/contexto'));
      expect(contexto['ultimaMarca']['estado'], 'APROBADA');
    },
  );

  group('evaluación de ubicación', () {
    const latBase = -17.7833;
    // Un grado de latitud con radio terrestre de 6371000 m.
    const metrosPorGrado = 6371000 * 3.141592653589793 / 180;

    Future<Map<String, dynamic>> marcar({
      required double metros,
      required num precision,
      Map<String, dynamic> extras = const {},
    }) async {
      backend.reloj.avanzar(const Duration(minutes: 2));
      final r = await pedir('POST', '/movil/marcaciones', {
        ...marca(await desafio()),
        'latitud': latBase + metros / metrosPorGrado,
        'precisionMetros': precision,
        'fechaHoraTelefono': backend.reloj.nowUtc.toIso8601String(),
        ...extras,
      });
      expect(r.statusCode, 201);
      return datos(r);
    }

    const ubicacion = {
      'FUERA_DE_RADIO',
      'PRECISION_BAJA',
      'SUCURSAL_SIN_GEOCERCA',
    };
    Set<Object?> motivosUbicacion(Map<String, dynamic> r) =>
        (r['motivos'] as List).where(ubicacion.contains).toSet();

    test('a 20 m con precisión 5 es válida', () async {
      final r = await marcar(metros: 20, precision: 5);
      expect(r['estado'], 'VALIDA');
      expect(r['motivos'], isEmpty);
      expect(r['distanciaMetros'], 20);
      expect(r['sucursal'], 'Sucursal Centro');
      expect(r['mensaje'], startsWith('Marca registrada a las '));
    });

    test('en el borde del radio no agrega motivos de ubicación', () async {
      final r = await marcar(metros: 49.9, precision: 10);
      expect(motivosUbicacion(r), isEmpty);
    });

    test('fuera del radio pero dentro del margen de precisión', () async {
      final a = await marcar(metros: 55, precision: 10);
      expect(a['motivos'], ['PRECISION_BAJA']);
      expect(a['estado'], 'PENDIENTE');
      final b = await marcar(metros: 69.9, precision: 20);
      expect(b['motivos'], ['PRECISION_BAJA']);
    });

    test('distancia menos precisión mayor al radio rechaza', () async {
      final r = await marcar(metros: 71, precision: 20);
      expect(r['motivos'], ['FUERA_DE_RADIO']);
      expect(r['estado'], 'RECHAZADA');
    });

    test('precisión peor que la máxima dentro del radio', () async {
      final r = await marcar(metros: 30, precision: 80);
      expect(r['motivos'], ['PRECISION_BAJA']);
      expect(r['estado'], 'PENDIENTE');
    });

    test('a 420 m rechaza e informa la distancia', () async {
      final r = await marcar(metros: 420, precision: 15);
      expect(r['motivos'], ['FUERA_DE_RADIO']);
      expect(r['estado'], 'RECHAZADA');
      expect(r['mensaje'], contains('420 m de Sucursal Centro'));
      expect(backend.marcacion(1042).registros.last['estado'], 'RECHAZADA');
    });

    test('elige la geocerca más cercana', () async {
      backend.marcacion(1042).geocercas = [
        {
          'sucursalId': 9,
          'nombre': 'Sucursal Lejana',
          'latitud': latBase + 1,
          'longitud': -63.1821,
          'radioMetros': 50,
          'precisionMaximaMetros': 50,
        },
        ...backend.marcacion(1042).geocercas,
      ];
      final r = await marcar(metros: 10, precision: 5);
      expect(r['sucursalId'], 3);
      expect(r['sucursal'], 'Sucursal Centro');
      expect(r['estado'], 'VALIDA');
      expect(
        backend.marcacion(1042).registros.last['sucursal'],
        'Sucursal Centro',
      );
    });

    test('sin geocercas rechaza con SUCURSAL_SIN_GEOCERCA', () async {
      backend.marcacion(1042).geocercas = [];
      final contexto = datos(await pedir('GET', '/movil/marcacion/contexto'));
      expect(contexto['geocercas'], isEmpty);
      final r = await marcar(metros: 10, precision: 5);
      expect(r['motivos'], ['SUCURSAL_SIN_GEOCERCA']);
      expect(r['estado'], 'RECHAZADA');
      expect(r['sucursal'], isNull);
      expect(r['sucursalId'], isNull);
      expect(r['mensaje'], contains('no hay sucursales habilitadas'));
    });

    test('biometría LOCAL exigida sin verificación va a revisión', () async {
      backend.marcacion(1042).biometriaRequerida = 'LOCAL';
      expect(
        datos(
          await pedir('GET', '/movil/marcacion/contexto'),
        )['biometriaRequerida'],
        'LOCAL',
      );
      final r = await marcar(metros: 10, precision: 5);
      expect(r['motivos'], ['BIOMETRIA_FALTANTE']);
      expect(r['estado'], 'PENDIENTE');
      final ok = await marcar(
        metros: 10,
        precision: 5,
        extras: {'verificacionBiometrica': 'LOCAL'},
      );
      expect(ok['estado'], 'VALIDA');
    });
  });
}
