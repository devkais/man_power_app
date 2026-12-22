import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_transport.dart';

import 'fake_api_backend.dart';

void main() {
  late FakeApiBackend backend;
  const equipo = '0f8fad5b-d9cb-469f-a165-70867728950e';
  const otroEquipo = '1f8fad5b-d9cb-469f-a165-70867728950e';

  setUp(() => backend = FakeApiBackend(latency: Duration.zero));

  Future<ApiResponse> login(String username, [String? id]) => backend.send(
    ApiRequest(
      method: 'POST',
      path: '/auth/login',
      body: {
        'username': username,
        'password': 'prueba',
        if (id != null) ...{
          'installationId': id,
          'plataforma': 'android',
          'appVersion': '1.0.0',
          'clavePublica': 'a2V5',
        },
      },
    ),
  );

  Future<ApiResponse> pedir(
    String path,
    String token, [
    String method = 'GET',
  ]) => backend.send(
    ApiRequest(
      method: method,
      path: path,
      headers: {'Authorization': 'Bearer $token'},
    ),
  );

  String token(ApiResponse r) =>
      (jsonDecode(r.body) as Map)['accessToken'] as String;
  String code(ApiResponse r) => (jsonDecode(r.body) as Map)['code'] as String;

  test('sesiones clásicas independientes y permisos actualizados', () async {
    final a = await login('mgarcia');
    final b = await login('jperez');
    expect((jsonDecode(a.body) as Map)['message'], 'Sesión iniciada');
    expect(token(a), isNot(token(b)));
    expect((jsonDecode(a.body) as Map)['usuario']['empleadoId'], 1042);
    backend.auth.cambiarPermisos('mgarcia', []);
    final me = await pedir('/auth/me', token(a));
    expect((jsonDecode(me.body) as Map)['permisos'], isEmpty);
    expect(
      (jsonDecode((await pedir('/auth/me', token(b))).body) as Map)['permisos'],
      isNotEmpty,
    );
    expect(
      code(await pedir('/auth/refresh', token(a), 'POST')),
      'EQUIPO_REQUERIDO',
    );
  });

  test('aprobación, rotación, bloqueo y cierre conservan el equipo', () async {
    final pendiente = await login('mgarcia', equipo);
    expect(pendiente.statusCode, 403);
    expect(code(pendiente), 'EQUIPO_PENDIENTE');
    backend.auth.aprobar('mgarcia', equipo);
    final inicial = token(await login('mgarcia', equipo));
    final respuesta = await pedir('/auth/refresh', inicial, 'POST');
    expect((jsonDecode(respuesta.body) as Map).containsKey('message'), isFalse);
    final renovado = token(respuesta);
    expect(renovado, isNot(inicial));
    expect((await pedir('/auth/me', inicial)).statusCode, 401);
    expect((await pedir('/auth/logout', renovado, 'POST')).statusCode, 204);
    final siguiente = token(await login('mgarcia', equipo));
    backend.auth.bloquear('mgarcia', equipo);
    expect(code(await pedir('/auth/me', siguiente)), 'EQUIPO_BLOQUEADO');
    expect(code(await login('mgarcia', equipo)), 'EQUIPO_BLOQUEADO');
  });

  test('equipo compartido exige bloqueo previo', () async {
    await login('mgarcia', equipo);
    backend.auth.aprobar('mgarcia', equipo);
    expect(code(await login('jperez', equipo)), 'EQUIPO_PENDIENTE');
    expect(() => backend.auth.aprobar('jperez', equipo), throwsStateError);
    expect(code(await login('mgarcia', otroEquipo)), 'EQUIPO_PENDIENTE');
    backend.auth.aprobar('mgarcia', otroEquipo);
    expect(code(await login('mgarcia', equipo)), 'EQUIPO_BLOQUEADO');
    backend.auth.bloquear('mgarcia', otroEquipo);
    backend.auth.bloquear('mgarcia', equipo);
    backend.auth.aprobar('jperez', equipo);
    expect((await login('jperez', equipo)).statusCode, 200);
  });

  test(
    'iOS acepta atestación contractual y no revive tokens bloqueados',
    () async {
      final body = <String, dynamic>{
        'username': 'jperez',
        'password': 'prueba',
        'installationId': equipo,
        'plataforma': 'ios',
        'appVersion': '1.0',
        'clavePublica': 'a2V5',
        'atestacionIntegridad': {'keyId': 'a2V5', 'attestation': 'a2V5'},
        'nombre': 'Teléfono',
        'fabricante': 'Apple',
        'modelo': 'iPhone',
        'sistemaVersion': '18',
        'fid': 'prueba',
      };
      Future<ApiResponse> enviar() => backend.send(
        ApiRequest(method: 'POST', path: '/auth/login', body: body),
      );
      expect(code(await enviar()), 'EQUIPO_PENDIENTE');
      backend.auth.aprobar('jperez', equipo);
      final r = await enviar();
      final usuario = (jsonDecode(r.body) as Map)['usuario'] as Map;
      expect(usuario['estado'], 'ACTIVO');
      expect(usuario['equipoMovilId'], isNotNull);
      final anterior = token(r);
      backend.auth.bloquear('jperez', equipo);
      backend.auth.aprobar('jperez', equipo);
      expect(code(await pedir('/auth/me', anterior)), 'EQUIPO_BLOQUEADO');
      expect((await enviar()).statusCode, 200);
    },
  );

  test('iOS exige la atestación hasta que el celular envió una', () async {
    Future<ApiResponse> enviar({bool atestacion = false}) => backend.send(
      ApiRequest(
        method: 'POST',
        path: '/auth/login',
        body: {
          'username': 'mgarcia',
          'password': 'prueba',
          'installationId': equipo,
          'plataforma': 'ios',
          'appVersion': '1.0',
          'clavePublica': 'a2V5',
          if (atestacion)
            'atestacionIntegridad': {'keyId': 'a2V5', 'attestation': 'a2V5'},
        },
      ),
    );
    final sinElla = await enviar();
    expect(sinElla.statusCode, 400);
    expect((jsonDecode(sinElla.body) as Map)['fieldErrors'], {
      'atestacionIntegridad': isNotEmpty,
    });
    backend.auth.aceptaIosSinAtestacion = true;
    expect(code(await enviar()), 'EQUIPO_PENDIENTE');
    backend.auth.aceptaIosSinAtestacion = false;
    expect(code(await enviar(atestacion: true)), 'EQUIPO_PENDIENTE');
    expect(code(await enviar()), 'EQUIPO_PENDIENTE');
  });

  test('rechaza campos extra y celular incompleto', () async {
    for (final body in [
      {'username': 'mgarcia', 'password': 'prueba', 'empleadoId': 1042},
      {'username': 'mgarcia', 'password': 'prueba', 'installationId': equipo},
    ]) {
      final r = await backend.send(
        ApiRequest(method: 'POST', path: '/auth/login', body: body),
      );
      expect(r.statusCode, 400);
    }
  });

  group('límite de intentos de login', () {
    Future<void> intentar(int veces) async {
      for (var i = 0; i < veces; i++) {
        expect((await login('mgarcia')).statusCode, 200);
      }
    }

    test('el sexto intento en un minuto devuelve 429', () async {
      await intentar(5);
      final r = await login('mgarcia');
      expect(r.statusCode, 429);
      expect(
        jsonDecode(r.body)['message'],
        'Demasiadas solicitudes. Intente nuevamente más tarde.',
      );
      expect((await login('jperez')).statusCode, 200);
    });

    test('también cuenta los intentos fallidos', () async {
      for (var i = 0; i < 5; i++) {
        expect((await login('desconocido')).statusCode, 401);
      }
      expect((await login('desconocido')).statusCode, 429);
    });

    test('sigue bloqueado 4 minutos y se libera a los 5', () async {
      await intentar(5);
      expect((await login('mgarcia')).statusCode, 429);
      backend.reloj.avanzar(const Duration(minutes: 4));
      expect((await login('mgarcia')).statusCode, 429);
      backend.reloj.avanzar(const Duration(minutes: 1, seconds: 1));
      expect((await login('mgarcia')).statusCode, 200);
    });

    test('los intentos fuera del minuto no se acumulan', () async {
      for (var i = 0; i < 8; i++) {
        expect((await login('mgarcia')).statusCode, 200);
        backend.reloj.avanzar(const Duration(seconds: 20));
      }
    });
  });
}
