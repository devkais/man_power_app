import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/storage/token_storage.dart';

import '../../support/fake_api_backend.dart';

class _Transporte implements ApiTransport {
  _Transporte(this.responder);
  final FutureOr<ApiResponse> Function(ApiRequest) responder;
  final peticiones = <ApiRequest>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    peticiones.add(request);
    return responder(request);
  }
}

class _Sesion implements SessionGate {
  @override
  int serie = 1;
  @override
  Future<void>? renovacionEnCurso;
}

void main() {
  group('ApiException', () {
    test('conserva el código de negocio y usa el estado HTTP real', () {
      final e = ApiException.fromResponse(
        403,
        '{"statusCode":200,"code":"EQUIPO_PENDIENTE","message":"Espera"}',
      );
      expect(e.code, 'EQUIPO_PENDIENTE');
      expect(e.statusCode, 403);
      expect(e.message, 'Espera');
    });

    test('un código desconocido se conserva; sin código es null', () {
      expect(
        ApiException.fromResponse(409, '{"code":"NUEVO_CODIGO"}').code,
        'NUEVO_CODIGO',
      );
      expect(
        ApiException.fromResponse(
          401,
          '{"statusCode":401,"message":"x","error":"Unauthorized"}',
        ).code,
        isNull,
      );
    });

    test('message en arreglo se une y fieldErrors se conserva', () {
      final e = ApiException.fromResponse(
        400,
        '{"message":["a","b"],"fieldErrors":{"motivo":"corto"},"code":"X"}',
      );
      expect(e.message, 'a\nb\ncorto');
      expect(e.fieldErrors, {'motivo': 'corto'});
      expect(e.code, 'X');
    });

    test('Retry-After se lee sin importar mayúsculas', () {
      final e = ApiException.fromResponse(
        429,
        '{"code":"MARCA_MUY_SEGUIDA"}',
        headers: const {'Retry-After': '7'},
      );
      expect(e.retryAfter, const Duration(seconds: 7));
      expect(e.code, 'MARCA_MUY_SEGUIDA');
    });

    test('los errores técnicos no exponen detalles internos', () {
      final html = ApiException.fromResponse(
        502,
        '<html>nginx stack trace at /srv/app.js:10</html>',
      );
      expect(html.message, isNot(contains('nginx')));
      final interno = ApiException.fromResponse(
        500,
        '{"message":"SQLSTATE[42] select * from empleados"}',
      );
      expect(interno.message, isNot(contains('SQL')));
      final noJson = ApiException.fromResponse(400, '<html>proxy</html>');
      expect(noJson.message, isNot(contains('proxy')));
      expect(const NetworkException().message, isNot(contains('Socket')));
    });

    test('ApiRequest.toString no incluye tokens ni cuerpo', () {
      const r = ApiRequest(
        method: 'POST',
        path: '/auth/login',
        body: {'password': 'secreta'},
        headers: {'Authorization': 'Bearer abc123'},
      );
      expect(r.toString(), isNot(contains('secreta')));
      expect(r.toString(), isNot(contains('abc123')));
    });
  });

  group('ApiClient: pública y autenticada', () {
    test(
      'la petición pública no envía Authorization ni avisa errores',
      () async {
        final avisos = <ApiException>[];
        final t = _Transporte((_) => const ApiResponse(401, '{"message":"x"}'));
        final api = ApiClient(
          transport: t,
          token: () => 'vigente',
          onAuthError: (e, {tokenUsado}) => avisos.add(e),
        );
        await expectLater(
          api.post('/auth/login', body: const {}, auth: false),
          throwsA(isA<ApiException>()),
        );
        expect(
          t.peticiones.single.headers.containsKey('Authorization'),
          isFalse,
        );
        expect(avisos, isEmpty);
      },
    );

    test('un 403 de permiso llega al gancho con el token usado', () async {
      String? usado;
      int? estado;
      final t = _Transporte(
        (_) => const ApiResponse(403, '{"message":"Sin permiso"}'),
      );
      final api = ApiClient(
        transport: t,
        token: () => 'abc',
        onAuthError: (e, {tokenUsado}) {
          usado = tokenUsado;
          estado = e.statusCode;
        },
      );
      await expectLater(api.get('/x'), throwsA(isA<ApiException>()));
      expect(usado, 'abc');
      expect(estado, 403);
    });

    test('un error con un token ya sustituido no llega al gancho', () async {
      var token = 'viejo';
      var avisos = 0;
      final t = _Transporte((_) {
        token = 'nuevo';
        return const ApiResponse(401, '{}');
      });
      final api = ApiClient(
        transport: t,
        token: () => token,
        onAuthError: (e, {tokenUsado}) => avisos++,
      );
      await expectLater(api.get('/x'), throwsA(isA<ApiException>()));
      expect(avisos, 0);
    });
  });

  group('política por defecto en los providers', () {
    ProviderContainer crear(ApiTransport t) {
      final c = ProviderContainer(
        retry: (_, _) => null,
        overrides: [
          apiTransportProvider.overrideWithValue(t),
          tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
        ],
      );
      addTearDown(c.dispose);
      return c;
    }

    test('el 401 de login no expulsa la sesión vigente', () async {
      final c = crear(_Transporte((_) => const ApiResponse(401, '{}')));
      c.read(sessionTokenProvider.notifier).iniciar('a');
      await expectLater(
        c.read(apiClientProvider).post('/auth/login', auth: false),
        throwsA(isA<ApiException>()),
      );
      expect(c.read(sessionTokenProvider), 'a');
    });

    test('un 401 autenticado cierra la sesión vigente', () async {
      final c = crear(_Transporte((_) => const ApiResponse(401, '{}')));
      c.read(sessionTokenProvider.notifier).iniciar('a');
      await expectLater(
        c.read(apiClientProvider).get('/auth/me'),
        throwsA(isA<ApiException>()),
      );
      expect(c.read(sessionTokenProvider), isNull);
    });

    test('un 403 de vacaciones no cierra la sesión', () async {
      final c = crear(
        _Transporte(
          (_) => const ApiResponse(
            403,
            '{"statusCode":403,"message":"Permiso insuficiente"}',
          ),
        ),
      );
      c.read(sessionTokenProvider.notifier).iniciar('a');
      await expectLater(
        c.read(apiClientProvider).post('/vacaciones/solicitudes', body: {}),
        throwsA(isA<ApiException>()),
      );
      expect(c.read(sessionTokenProvider), 'a');
    });

    test('un 401 tardío del token viejo no afecta a la sesión nueva', () async {
      final espera = Completer<ApiResponse>();
      final c = crear(_Transporte((_) => espera.future));
      final token = c.read(sessionTokenProvider.notifier)..iniciar('a');
      final f = c.read(apiClientProvider).get('/mis-asistencias');
      // El error tardío tampoco llega a la pantalla de la sesión nueva.
      final resultado = expectLater(f, throwsA(isA<SessionChangedException>()));
      token.iniciar('b');
      espera.complete(const ApiResponse(401, '{}'));
      await resultado;
      expect(c.read(sessionTokenProvider), 'b');
    });

    test(
      'un 401 que llega mientras se renueva no expulsa y se repite una vez',
      () async {
        final renovado = Completer<String>();
        final peticiones = <String?>[];
        final c = crear(
          _Transporte((r) {
            final auth = r.headers['Authorization'];
            peticiones.add(auth);
            // El servidor ya invalidó el token viejo al emitir el nuevo.
            return auth == 'Bearer b'
                ? const ApiResponse(200, '{"ok":true}')
                : const ApiResponse(401, '{}');
          }),
        );
        final sesion = c.read(sessionTokenProvider.notifier)..iniciar('a');
        final serie = sesion.serie;
        // La petición sale con "a"; la renovación empieza y su respuesta
        // llega DESPUÉS del 401 de la petición.
        final f = c.read(apiClientProvider).get('/mis-asistencias');
        final renovacion = sesion.renovar(() => renovado.future);
        await Future<void>.delayed(Duration.zero);
        expect(peticiones, ['Bearer a']);
        expect(c.read(sessionTokenProvider), 'a'); // aún no se expulsó
        renovado.complete('b');
        expect(await f, {'ok': true});
        expect(await renovacion, isTrue);
        expect(peticiones, ['Bearer a', 'Bearer b']);
        expect(c.read(sessionTokenProvider), 'b');
        expect(sesion.serie, serie);
      },
    );

    test('si el reintento también da 401, se cierra la sesión', () async {
      final peticiones = <String?>[];
      final c = crear(
        _Transporte((r) {
          peticiones.add(r.headers['Authorization']);
          return const ApiResponse(401, '{}');
        }),
      );
      final sesion = c.read(sessionTokenProvider.notifier)..iniciar('a');
      final f = c.read(apiClientProvider).get('/mis-asistencias');
      final renovacion = sesion.renovar(() async => 'b');
      await expectLater(f, throwsA(isA<ApiException>()));
      await renovacion;
      expect(peticiones, ['Bearer a', 'Bearer b']); // una sola repetición
      expect(c.read(sessionTokenProvider), isNull);
    });

    test('un 403 tardío de otra sesión no llega a la sesión nueva', () async {
      final espera = Completer<ApiResponse>();
      final c = crear(_Transporte((_) => espera.future));
      final sesion = c.read(sessionTokenProvider.notifier)..iniciar('a');
      final f = c
          .read(apiClientProvider)
          .post('/vacaciones/solicitudes', body: {});
      final resultado = expectLater(f, throwsA(isA<SessionChangedException>()));
      await sesion.cerrar();
      espera.complete(const ApiResponse(403, '{"message":"Sin permiso"}'));
      await resultado;
    });
  });

  group('sesión y renovación', () {
    test('espera la renovación y usa el token ya renovado', () async {
      var token = 'a';
      final renovacion = Completer<void>();
      final sesion = _Sesion()..renovacionEnCurso = renovacion.future;
      final t = _Transporte((_) => const ApiResponse(200, '{"ok":true}'));
      final api = ApiClient(transport: t, token: () => token, session: sesion);
      final f = api.get('/x');
      await Future<void>.delayed(Duration.zero);
      expect(t.peticiones, isEmpty);
      token = 'a2';
      renovacion.complete();
      expect(await f, {'ok': true});
      expect(t.peticiones.single.headers['Authorization'], 'Bearer a2');
    });

    test('si la sesión cambió durante la espera, se cancela', () async {
      final renovacion = Completer<void>();
      final sesion = _Sesion()..renovacionEnCurso = renovacion.future;
      final t = _Transporte((_) => const ApiResponse(200, '{}'));
      final api = ApiClient(transport: t, token: () => 'x', session: sesion);
      final f = api.post('/vacaciones/solicitudes', body: {});
      final r = expectLater(f, throwsA(isA<SessionChangedException>()));
      sesion.serie++;
      renovacion.complete();
      await r;
      expect(t.peticiones, isEmpty);
    });

    test(
      'una renovación fallida no impide continuar si la sesión sigue',
      () async {
        final sesion = _Sesion()
          ..renovacionEnCurso = Future<void>.error(StateError('x'));
        final t = _Transporte((_) => const ApiResponse(200, '{}'));
        final api = ApiClient(transport: t, token: () => 'x', session: sesion);
        expect(await api.get('/x'), isA<Map>());
      },
    );

    test(
      'refresh con bearer: envía ese token, no espera ni avisa errores',
      () async {
        final avisos = <ApiException>[];
        final sesion = _Sesion()..renovacionEnCurso = Completer<void>().future;
        final t = _Transporte((_) => const ApiResponse(401, '{}'));
        final api = ApiClient(
          transport: t,
          token: () => 'vigente',
          session: sesion,
          onAuthError: (e, {tokenUsado}) => avisos.add(e),
        );
        await expectLater(
          api.post('/auth/refresh', auth: false, bearer: 'a-renovar'),
          throwsA(isA<ApiException>()),
        );
        expect(
          t.peticiones.single.headers['Authorization'],
          'Bearer a-renovar',
        );
        expect(avisos, isEmpty);
      },
    );

    test('login y refresh no esperan la renovación', () async {
      final sesion = _Sesion()..renovacionEnCurso = Completer<void>().future;
      final t = _Transporte((_) => const ApiResponse(200, '{}'));
      final api = ApiClient(transport: t, token: () => 'x', session: sesion);
      await api.post('/auth/login', body: {}, auth: false);
      expect(t.peticiones, hasLength(1));
    });

    test('una respuesta tardía de otra sesión se descarta', () async {
      final espera = Completer<ApiResponse>();
      final sesion = _Sesion();
      final api = ApiClient(
        transport: _Transporte((_) => espera.future),
        token: () => 'x',
        session: sesion,
      );
      final r = expectLater(
        api.get('/mis-asistencias'),
        throwsA(isA<SessionChangedException>()),
      );
      await Future<void>.delayed(Duration.zero);
      sesion.serie++;
      espera.complete(const ApiResponse(200, '{"empleado":"A"}'));
      await r;
    });
  });

  group('fallos de transporte y sesión', () {
    for (final fallo in <Exception>[
      const SocketException('x'),
      TimeoutException('x'),
      http.ClientException('x'),
      const HandshakeException('x'),
    ]) {
      final nombre = fallo.runtimeType;

      Future<void> enviar(
        Matcher esperado, {
        bool cambiaSesion = false,
        bool auth = true,
      }) async {
        final espera = Completer<ApiResponse>();
        final sesion = _Sesion();
        var token = 'a';
        final api = ApiClient(
          transport: _Transporte((_) => espera.future),
          token: () => token,
          session: sesion,
        );
        final r = expectLater(api.post('/x', auth: auth), throwsA(esperado));
        await Future<void>.delayed(Duration.zero);
        token = 'a2'; // una renovación conserva la serie
        if (cambiaSesion) sesion.serie++;
        espera.completeError(fallo);
        await r;
      }

      test('$nombre tardío de otra cuenta se descarta', () async {
        await enviar(isA<SessionChangedException>(), cambiaSesion: true);
      });

      test('$nombre de la sesión vigente o público es de red', () async {
        await enviar(isA<NetworkException>());
        await enviar(isA<NetworkException>(), cambiaSesion: true, auth: false);
      });
    }
  });

  group('referencia temporal (cabecera Date)', () {
    ApiClient cliente(ApiResponse res, List<ServerDateSample> muestras) =>
        ApiClient(
          transport: _Transporte((_) => res),
          token: () => null,
          onServerDate: muestras.add,
        );

    test('entrega la hora del servidor, también en errores', () async {
      final muestras = <ServerDateSample>[];
      final fecha = DateTime.utc(2026, 12, 8, 15);
      final cabecera = {'date': HttpDate.format(fecha)};
      await cliente(ApiResponse(200, '{}', cabecera), muestras).get('/x');
      await expectLater(
        cliente(ApiResponse(500, '{}', cabecera), muestras).get('/x'),
        throwsA(isA<ApiException>()),
      );
      expect(muestras, hasLength(2));
      expect(muestras.first.serverUtc, fecha);
      expect(muestras.first.latency >= Duration.zero, isTrue);
      expect(
        muestras.first.receivedAt.isBefore(muestras.first.sentAt),
        isFalse,
      );
    });

    test('una cabecera inválida o ausente se ignora sin romper', () async {
      final muestras = <ServerDateSample>[];
      expect(
        await cliente(
          const ApiResponse(200, '{"a":1}', {'date': 'ayer por la tarde'}),
          muestras,
        ).get('/x'),
        {'a': 1},
      );
      expect(
        await cliente(const ApiResponse(200, '{"a":1}'), muestras).get('/x'),
        {'a': 1},
      );
      expect(muestras, isEmpty);
    });

    test('un receptor que falla no rompe la petición', () async {
      final api = ApiClient(
        transport: _Transporte(
          (_) => ApiResponse(200, '{"a":1}', {
            'date': HttpDate.format(DateTime.utc(2026)),
          }),
        ),
        token: () => null,
        onServerDate: (_) => throw StateError('falla'),
      );
      expect(await api.get('/x'), {'a': 1});
    });

    test('el backend falso entrega Date', () async {
      final muestras = <ServerDateSample>[];
      final api = ApiClient(
        transport: FakeApiBackend(latency: Duration.zero),
        token: () => null,
        onServerDate: muestras.add,
      );
      await expectLater(api.get('/auth/me'), throwsA(isA<ApiException>()));
      expect(muestras.single.serverUtc, DateTime.utc(2026, 12, 8, 15));
    });
  });

  test('un 2xx que no es JSON es un error controlado y no se repite', () async {
    var peticiones = 0;
    final api = ApiClient(
      transport: _Transporte((_) {
        peticiones++;
        return const ApiResponse(200, '<html></html>');
      }),
      token: () => null,
    );
    await expectLater(
      api.get('/mis-asistencias'),
      throwsA(isA<UnreadableResponseException>()),
    );
    expect(peticiones, 1);
    expect(reintentoLectura(0, const UnreadableResponseException()), isNull);
  });

  group('política de reintentos de lectura', () {
    test('coincide con el README §6.3', () {
      const red = NetworkException();
      expect(reintentoLectura(0, red), const Duration(seconds: 1));
      expect(reintentoLectura(1, red), const Duration(seconds: 2));
      expect(reintentoLectura(2, red), isNull);
      for (final s in [500, 502, 503]) {
        final e = ApiException('x', statusCode: s);
        expect(reintentoLectura(0, e), const Duration(seconds: 1));
        expect(reintentoLectura(1, e), const Duration(seconds: 2));
        expect(reintentoLectura(2, e), isNull);
      }
      const limite = ApiException(
        'x',
        statusCode: 429,
        retryAfter: Duration(seconds: 30),
      );
      expect(reintentoLectura(0, limite), const Duration(seconds: 31));
      expect(reintentoLectura(1, limite), isNull);
      expect(
        reintentoLectura(
          0,
          const ApiException(
            'x',
            statusCode: 429,
            retryAfter: Duration(seconds: 31),
          ),
        ),
        isNull,
      );
      for (final s in [400, 401, 403, 404, 409]) {
        expect(reintentoLectura(0, ApiException('x', statusCode: s)), isNull);
      }
      expect(reintentoLectura(0, StateError('x')), isNull);
    });
  });
}
