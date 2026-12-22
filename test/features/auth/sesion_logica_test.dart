import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/errors/app_exception.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';

const _equipo = '0f8fad5b-d9cb-469f-a165-70867728950e';

/// Almacén con retardos distintos por operación, para provocar carreras.
class _AlmacenLento implements TokenStorage {
  _AlmacenLento({this.retardoLectura = Duration.zero, String? inicial})
    : valor = inicial;

  final Duration retardoLectura;
  final Duration retardoEscritura = const Duration(milliseconds: 5);
  final Duration retardoBorrado = const Duration(milliseconds: 30);
  String? valor;
  final eventos = <String>[];

  @override
  Future<String?> read() async {
    final leido = valor;
    await Future<void>.delayed(retardoLectura);
    return leido;
  }

  @override
  Future<void> write(String token) async {
    await Future<void>.delayed(retardoEscritura);
    valor = token;
    eventos.add('write:$token');
  }

  @override
  Future<void> clear() async {
    await Future<void>.delayed(retardoBorrado);
    valor = null;
    eventos.add('clear');
  }
}

/// Almacén cuya escritura falla (Keystore/Keychain no disponible).
class _AlmacenRoto extends MemoryTokenStorage {
  @override
  Future<void> write(String token) async => throw StateError('sin Keystore');
}

class _Canceladas extends SilentLocalNotifications {
  final ids = <int>{};

  @override
  Future<void> cancelar(int id) async => ids.add(id);
}

class _Registro implements ApiTransport {
  _Registro(this._interno);
  final ApiTransport _interno;
  final autorizaciones = <String?>[];

  @override
  Future<ApiResponse> send(ApiRequest request) {
    autorizaciones.add(request.headers['Authorization']);
    return _interno.send(request);
  }
}

Future<void> _esperar([int vueltas = 30]) async {
  for (var i = 0; i < vueltas; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

Future<({ProviderContainer c, FakeApiBackend backend, TokenStorage storage})>
_crear({
  TokenStorage? storage,
  FakeApiBackend? backend,
  Duration latencia = Duration.zero,
  bool conPolitica = true,
  LocalNotifications notificaciones = const SilentLocalNotifications(),
}) async {
  BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final almacen = storage ?? MemoryTokenStorage();
  final b = backend ?? FakeApiBackend(latency: latencia);
  final c = ProviderContainer(
    retry: reintentoLectura,
    overrides: [
      if (conPolitica)
        ...appOverrides(
          prefs: prefs,
          config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
        ),
      apiTransportProvider.overrideWithValue(conEquipoAprobado(b)),
      equipoDePrueba(),
      tokenStorageProvider.overrideWithValue(almacen),
      localNotificationsProvider.overrideWithValue(notificaciones),
    ],
  );
  addTearDown(c.dispose);
  return (c: c, backend: b, storage: almacen);
}

Future<String> _loginConEquipo(ApiClient api, FakeApiBackend backend) async {
  backend.auth.aprobar('mgarcia', _equipo);
  final r = await api.post(
    '/auth/login',
    body: {
      'username': 'mgarcia',
      'password': 'secreto',
      'installationId': _equipo,
      'plataforma': 'android',
      'appVersion': '1.0.7',
      'clavePublica': 'a2V5',
    },
    auth: false,
  ) as Map<String, dynamic>;
  return r['accessToken'] as String;
}

/// `POST /auth/refresh` contra el backend falso, presentando [token]. Aquí
/// solo se ejercita el punto de renovación del controlador; el refresh de la
/// app se prueba en `login_movil_test.dart`.
Future<String> _refresh(FakeApiBackend backend, String token) async {
  final r = await backend.send(
    ApiRequest(
      method: 'POST',
      path: '/auth/refresh',
      headers: {'Authorization': 'Bearer $token'},
    ),
  );
  final json = jsonDecode(r.body) as Map<String, dynamic>;
  if (!r.isSuccess) throw ApiException.fromResponse(r.statusCode, r.body);
  return json['accessToken'] as String;
}

void main() {
  group('operaciones de la sesión lógica', () {
    test('renovar conserva la sesionId y sustituye el token', () async {
      final t = await _crear();
      final api = t.c.read(apiClientProvider);
      final sesion = t.c.read(sessionTokenProvider.notifier);
      await sesion.iniciar(await _loginConEquipo(api, t.backend));
      final id = t.c.read(sesionIdProvider);
      final viejo = t.c.read(sessionTokenProvider)!;

      final cambios = <int>[];
      t.c.listen(sesionIdProvider, (_, n) => cambios.add(n));
      final ok = await sesion.renovar(() => _refresh(t.backend, viejo));

      expect(ok, isTrue);
      expect(t.c.read(sessionTokenProvider), isNot(viejo));
      expect(t.c.read(sesionIdProvider), id);
      expect(cambios, isEmpty);
      expect(await t.storage.read(), t.c.read(sessionTokenProvider));
      // El token nuevo funciona; el anterior ya no.
      expect(await api.get('/auth/me'), isA<Map<String, dynamic>>());
    });

    test(
      'un nuevo login es una identidad nueva, aunque sea el mismo usuario',
      () async {
        final t = await _crear();
        final auth = t.c.read(authViewModelProvider.notifier);
        await t.c.read(authViewModelProvider.future);
        await auth.signIn('mgarcia', 'secreto');
        final primera = t.c.read(sesionIdProvider);
        await auth.signOut();
        await auth.signIn('mgarcia', 'secreto');
        expect(t.c.read(sesionIdProvider), isNot(primera));
        expect(t.c.read(authViewModelProvider).value!.username, 'mgarcia');
      },
    );

    test(
      'iniciar con el mismo token también inicia una sesión nueva',
      () async {
        final t = await _crear();
        final sesion = t.c.read(sessionTokenProvider.notifier);
        await sesion.iniciar('x');
        final id = t.c.read(sesionIdProvider);
        await sesion.iniciar('x');
        expect(t.c.read(sesionIdProvider), isNot(id));
      },
    );

    test(
      'un borrado antiguo no elimina el token de una sesión nueva',
      () async {
        final almacen = _AlmacenLento();
        final t = await _crear(storage: almacen);
        final sesion = t.c.read(sessionTokenProvider.notifier);
        await sesion.iniciar('a');
        final borrado = sesion.cerrar(); // el borrado tarda 30 ms
        final nueva = sesion.iniciar('b'); // la escritura tarda 5 ms
        await Future.wait([borrado, nueva]);
        expect(almacen.valor, 'b');
        expect(almacen.eventos, ['write:a', 'clear', 'write:b']);
        expect(t.c.read(sessionTokenProvider), 'b');
      },
    );

    test('expirar espera a que el borrado termine', () async {
      final almacen = _AlmacenLento();
      final t = await _crear(storage: almacen);
      final sesion = t.c.read(sessionTokenProvider.notifier);
      await sesion.iniciar('a');
      await sesion.expirar('a');
      expect(almacen.valor, isNull);
      expect(t.c.read(sessionTokenProvider), isNull);
    });

    test('un refresh tardío no restaura una sesión cerrada', () async {
      final almacen = _AlmacenLento();
      final t = await _crear(storage: almacen);
      final sesion = t.c.read(sessionTokenProvider.notifier);
      await sesion.iniciar('a');
      final respuesta = Completer<String>();
      final renovacion = sesion.renovar(() => respuesta.future);

      await sesion.cerrar();
      respuesta.complete('a2');

      expect(await renovacion, isFalse);
      expect(t.c.read(sessionTokenProvider), isNull);
      expect(almacen.valor, isNull);
    });

    test('un refresh tardío no pisa a la sesión de otro usuario', () async {
      final almacen = _AlmacenLento();
      final t = await _crear(storage: almacen);
      final sesion = t.c.read(sessionTokenProvider.notifier);
      await sesion.iniciar('a');
      final respuesta = Completer<String>();
      final renovacion = sesion.renovar(() => respuesta.future);

      await sesion.cerrar();
      await sesion.iniciar('b');
      respuesta.complete('a2');

      expect(await renovacion, isFalse);
      expect(t.c.read(sessionTokenProvider), 'b');
      expect(almacen.valor, 'b');
    });

    test('las renovaciones simultáneas se agrupan en una', () async {
      final t = await _crear();
      final sesion = t.c.read(sessionTokenProvider.notifier);
      await sesion.iniciar('a');
      var pedidas = 0;
      final respuesta = Completer<String>();
      Future<String> pedir() {
        pedidas++;
        return respuesta.future;
      }

      final f1 = sesion.renovar(pedir);
      final f2 = sesion.renovar(pedir);
      expect(sesion.renovacionEnCurso, isNotNull);
      respuesta.complete('a2');
      expect(await Future.wait([f1, f2]), [true, true]);
      expect(pedidas, 1);
      expect(sesion.renovacionEnCurso, isNull);
      expect(t.c.read(sessionTokenProvider), 'a2');
    });

    test(
      'una renovación fallida conserva la sesión y libera la espera',
      () async {
        final t = await _crear();
        final sesion = t.c.read(sessionTokenProvider.notifier);
        await sesion.iniciar('a');
        await expectLater(
          sesion.renovar(() async => throw const NetworkException()),
          throwsA(isA<NetworkException>()),
        );
        expect(sesion.renovacionEnCurso, isNull);
        expect(t.c.read(sessionTokenProvider), 'a');
      },
    );

    test(
      'un logout durante la renovación libera al instante a quien esperaba',
      () async {
        final t = await _crear(conPolitica: false);
        final sesion = t.c.read(sessionTokenProvider.notifier);
        final api = t.c.read(apiClientProvider);
        await sesion.iniciar(t.backend.auth.iniciarPrueba());
        final respuesta = Completer<String>(); // el refresh nunca responde
        final renovacion = sesion.renovar(() => respuesta.future);
        final espera = sesion.renovacionEnCurso!;

        Object? error;
        final peticion = api
            .get('/auth/me')
            .then<void>((_) {}, onError: (Object e) => error = e);
        await _esperar();
        expect(error, isNull); // sigue esperando la renovación

        await sesion.cerrar();
        expect(sesion.renovacionEnCurso, isNull);
        await espera; // no depende de la respuesta del servidor
        await peticion;
        expect(error, isA<SessionChangedException>());

        respuesta.complete('tarde');
        expect(await renovacion, isFalse);
        expect(t.c.read(sessionTokenProvider), isNull);
      },
    );

    test(
      'una sesión nueva no se une a la renovación pendiente de la anterior',
      () async {
        final t = await _crear();
        final sesion = t.c.read(sessionTokenProvider.notifier);
        await sesion.iniciar('a');
        final deA = Completer<String>();
        final renovacionA = sesion.renovar(() => deA.future);

        await sesion.cerrar();
        await sesion.iniciar('b');
        expect(sesion.renovacionEnCurso, isNull);
        final renovacionB = sesion.renovar(() async => 'b2');
        expect(await renovacionB, isTrue);
        expect(t.c.read(sessionTokenProvider), 'b2');

        deA.complete('a2');
        expect(await renovacionA, isFalse);
        expect(t.c.read(sessionTokenProvider), 'b2');
        expect(await t.storage.read(), 'b2');
      },
    );

    test('sin sesión no hay nada que renovar', () async {
      final t = await _crear();
      final sesion = t.c.read(sessionTokenProvider.notifier);
      expect(await sesion.renovar(() async => 'x'), isFalse);
      expect(t.c.read(sessionTokenProvider), isNull);
    });

    test('una restauración tardía no revive una sesión cerrada', () async {
      final almacen = _AlmacenLento(
        inicial: 'viejo',
        retardoLectura: const Duration(milliseconds: 20),
      );
      final t = await _crear(storage: almacen);
      final sesion = t.c.read(sessionTokenProvider.notifier);
      final restauracion = sesion.restaurar();
      await sesion.cerrar();
      expect(await restauracion, isNull);
      expect(t.c.read(sessionTokenProvider), isNull);
    });

    test(
      'restaurar establece una sesión restaurada con identidad propia',
      () async {
        final t = await _crear(storage: _AlmacenLento(inicial: 'guardado'));
        final sesion = t.c.read(sessionTokenProvider.notifier);
        final antes = t.c.read(sesionIdProvider);
        expect(await sesion.restaurar(), 'guardado');
        expect(t.c.read(sessionTokenProvider), 'guardado');
        expect(t.c.read(sesionIdProvider), isNot(antes));
      },
    );

    test('suspender conserva el token guardado', () async {
      final almacen = _AlmacenLento(inicial: 'guardado');
      final t = await _crear(storage: almacen);
      final sesion = t.c.read(sessionTokenProvider.notifier);
      await sesion.restaurar();
      sesion.suspender();
      await _esperar();
      expect(t.c.read(sessionTokenProvider), isNull);
      expect(almacen.valor, 'guardado');
    });
  });

  group('aislamiento entre cuentas', () {
    test('una operación de A nunca se ejecuta con el token de B', () async {
      final t = await _crear(conPolitica: false);
      final registro = _Registro(t.backend);
      final c = ProviderContainer(
        retry: reintentoLectura,
        overrides: [
          apiTransportProvider.overrideWithValue(registro),
          tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
        ],
      );
      addTearDown(c.dispose);
      final sesion = c.read(sessionTokenProvider.notifier);
      final api = c.read(apiClientProvider);
      await sesion.iniciar(t.backend.auth.iniciarPrueba());
      final respuesta = Completer<String>();
      final renovacion = sesion.renovar(() => respuesta.future);

      // A pide algo mientras se renueva su token: queda esperando.
      final peticionDeA = api.get('/auth/me');
      final resultado = expectLater(
        peticionDeA,
        throwsA(isA<SessionChangedException>()),
      );
      await _esperar();

      // A cierra sesión y entra B antes de que termine la renovación.
      await sesion.cerrar();
      await sesion.iniciar(t.backend.auth.iniciarPrueba(username: 'jperez'));
      respuesta.complete('nuevo-de-a');
      await resultado;

      expect(await renovacion, isFalse);
      expect(registro.autorizaciones, isEmpty);
      expect(c.read(sessionTokenProvider), isNot('nuevo-de-a'));
    });

    test('al salir se descartan los datos privados de la cuenta', () async {
      final t = await _crear();
      final auth = t.c.read(authViewModelProvider.notifier);
      await t.c.read(authViewModelProvider.future);
      await auth.signIn('mgarcia', 'secreto');
      final antes = t.c.read(sesionIdProvider);

      final pantalla = t.c.listen(vacacionesViewModelProvider, (_, _) {});
      addTearDown(pantalla.close);
      await t.c.read(vacacionesViewModelProvider.future);
      expect(
        t.c.read(vacacionesViewModelProvider).value!.solicitudes,
        isNotEmpty,
      );

      // La pantalla sigue escuchando al cerrar sesión: sus datos no se
      // conservan.
      await auth.signOut();
      await _esperar();
      expect(t.c.read(sesionIdProvider), isNot(antes));
      final despues = t.c.read(vacacionesViewModelProvider).value;
      expect(despues?.solicitudes ?? const [], isEmpty);
      expect(despues?.cuenta, isNull);
    });

    test('el logout cierra la sesión local sin esperar al servidor', () async {
      final t = await _crear();
      final auth = t.c.read(authViewModelProvider.notifier);
      await t.c.read(authViewModelProvider.future);
      await auth.signIn('mgarcia', 'secreto');
      final token = t.c.read(sessionTokenProvider)!;

      // El servidor tarda en responder al logout.
      final servidor = Completer<void>();
      t.backend.interceptarSiguiente('POST', '/auth/logout', (procesar) async {
        await servidor.future;
        return procesar();
      });
      final salida = auth.signOut();
      expect(t.c.read(sessionTokenProvider), isNull);
      expect(t.c.read(authViewModelProvider).value, isNull);
      await _esperar();
      expect(await t.storage.read(), isNull);

      servidor.complete();
      await salida;
      // El logout viajó con el token de la sesión cerrada: el servidor ya
      // no lo acepta.
      final r = await t.backend.send(
        ApiRequest(
          method: 'GET',
          path: '/auth/me',
          headers: {'Authorization': 'Bearer $token'},
        ),
      );
      expect(r.statusCode, 401);
    });

    test(
      'un equipo bloqueado justo tras el login explica el bloqueo',
      () async {
        final t = await _crear();
        final auth = t.c.read(authViewModelProvider.notifier);
        await t.c.read(authViewModelProvider.future);
        t.backend.interceptarSiguiente(
          'GET',
          '/auth/me',
          (_) => const ApiResponse(
            401,
            '{"statusCode":401,"code":"EQUIPO_BLOQUEADO","message":"x"}',
          ),
        );
        await expectLater(
          auth.signIn('mgarcia', 'secreto'),
          throwsA(
            isA<AppException>().having(
              (e) => e.message,
              'message',
              MotivoCierreSesion.equipoBloqueado.mensaje,
            ),
          ),
        );
        expect(t.c.read(sessionTokenProvider), isNull);
        expect(await t.storage.read(), isNull);
      },
    );

    test(
      'si no se puede guardar el token no queda una sesión a medias',
      () async {
        final t = await _crear(storage: _AlmacenRoto());
        final auth = t.c.read(authViewModelProvider.notifier);
        await t.c.read(authViewModelProvider.future);
        await expectLater(
          auth.signIn('mgarcia', 'secreto'),
          throwsA(isA<AppException>()),
        );
        expect(t.c.read(sessionTokenProvider), isNull);
        expect(t.c.read(authViewModelProvider).value, isNull);
      },
    );

    test('un login tardío no restaura la sesión tras un logout', () async {
      final almacen = MemoryTokenStorage();
      final t = await _crear(
        storage: almacen,
        latencia: const Duration(milliseconds: 20),
      );
      final auth = t.c.read(authViewModelProvider.notifier);
      await t.c.read(authViewModelProvider.future);

      final login = auth.signIn('mgarcia', 'secreto');
      final resultado = expectLater(
        login,
        throwsA(isA<SessionChangedException>()),
      );
      await auth.signOut();
      await resultado;

      expect(t.c.read(sessionTokenProvider), isNull);
      expect(await almacen.read(), isNull);
      expect(t.c.read(authViewModelProvider).value, isNull);
    });
  });

  group('restauración al arrancar', () {
    test('un token guardado válido restaura al usuario', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      final token = backend.auth.iniciarPrueba();
      final almacen = MemoryTokenStorage();
      await almacen.write(token);
      final t = await _crear(storage: almacen, backend: backend);
      final usuario = await t.c.read(authViewModelProvider.future);
      expect(usuario?.username, 'mgarcia');
      expect(t.c.read(sessionTokenProvider), token);
    });

    test('un token vencido cierra la sesión y deja el motivo', () async {
      final almacen = MemoryTokenStorage();
      await almacen.write('token-caducado');
      final t = await _crear(storage: almacen);
      expect(await t.c.read(authViewModelProvider.future), isNull);
      await _esperar();
      expect(t.c.read(sessionTokenProvider), isNull);
      expect(await almacen.read(), isNull);
      expect(
        t.c.read(motivoCierreSesionProvider),
        MotivoCierreSesion.sesionVencida,
      );
    });

    test('sesión terminada al restaurar: cancela los recordatorios de la '
        'cuenta', () async {
      final almacen = MemoryTokenStorage();
      await almacen.write('token-caducado');
      final notis = _Canceladas();
      final t = await _crear(storage: almacen, notificaciones: notis);
      await t.c.read(authViewModelProvider.future);
      await _esperar();
      expect(notis.ids, isNotEmpty);
    });

    test('sin conexión al restaurar: los recordatorios siguen', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      final almacen = MemoryTokenStorage();
      await almacen.write(backend.auth.iniciarPrueba());
      final notis = _Canceladas();
      final t = await _crear(
        storage: almacen,
        backend: backend,
        notificaciones: notis,
      );
      backend.interceptarSiguiente(
        'GET',
        '/auth/me',
        (_) => throw const SocketException('sin red'),
      );
      await expectLater(
        t.c.read(authViewModelProvider.future),
        throwsA(isA<NetworkException>()),
      );
      await _esperar();
      expect(notis.ids, isEmpty);
    });

    test(
      'sin conexión la sesión no se pierde: el splash reintenta y la recupera',
      () async {
        final backend = FakeApiBackend(latency: Duration.zero);
        final token = backend.auth.iniciarPrueba();
        final almacen = MemoryTokenStorage();
        await almacen.write(token);
        final t = await _crear(storage: almacen, backend: backend);
        backend.interceptarSiguiente(
          'GET',
          '/auth/me',
          (_) => throw const SocketException('sin red'),
        );
        await expectLater(
          t.c.read(authViewModelProvider.future),
          throwsA(isA<NetworkException>()),
        );
        // Sin reintento automático: queda en error (el router mantiene el
        // splash), sin token en memoria y con el token guardado intacto.
        final estado = t.c.read(authViewModelProvider);
        expect(estado.hasError && !estado.isLoading, isTrue);
        expect(t.c.read(sessionTokenProvider), isNull);
        expect(await almacen.read(), token);
        expect(t.c.read(motivoCierreSesionProvider), isNull);

        // Vuelve la red y la persona pulsa «Reintentar».
        t.c.invalidate(authViewModelProvider);
        final usuario = await t.c.read(authViewModelProvider.future);
        expect(usuario?.username, 'mgarcia');
        expect(t.c.read(sessionTokenProvider), token);
      },
    );

    test('un 5xx al restaurar tampoco borra el token guardado', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      final token = backend.auth.iniciarPrueba();
      final almacen = MemoryTokenStorage();
      await almacen.write(token);
      final t = await _crear(storage: almacen, backend: backend);
      backend.interceptarSiguiente(
        'GET',
        '/auth/me',
        (_) => const ApiResponse(503, '{"statusCode":503,"message":"x"}'),
      );
      await expectLater(
        t.c.read(authViewModelProvider.future),
        throwsA(isA<ApiException>()),
      );
      expect(await almacen.read(), token);

      // «Ir al inicio de sesión»: muestra el login sin reintentar.
      t.c.read(authViewModelProvider.notifier).omitirRestauracion();
      expect(t.c.read(authViewModelProvider).value, isNull);
      expect(t.c.read(authViewModelProvider).hasError, isFalse);
      expect(await almacen.read(), token);
    });
  });

  group('política de errores conectada desde app/', () {
    Future<ProviderContainer> conSesion(
      FakeApiBackend backend, {
      bool conEquipo = true,
    }) async {
      final t = await _crear(backend: backend);
      final api = t.c.read(apiClientProvider);
      final token = conEquipo
          ? await _loginConEquipo(api, backend)
          : backend.auth.iniciarPrueba();
      await t.c.read(sessionTokenProvider.notifier).iniciar(token);
      return t.c;
    }

    test(
      '401 EQUIPO_BLOQUEADO finaliza la sesión y explica el bloqueo',
      () async {
        final backend = FakeApiBackend(latency: Duration.zero);
        final c = await conSesion(backend);
        backend.auth.bloquear('mgarcia', _equipo);
        await expectLater(
          c.read(apiClientProvider).get('/auth/me'),
          throwsA(isA<ApiException>()),
        );
        await _esperar();
        expect(c.read(sessionTokenProvider), isNull);
        expect(
          c.read(motivoCierreSesionProvider),
          MotivoCierreSesion.equipoBloqueado,
        );
      },
    );

    test('403 EQUIPO_REQUERIDO pide un nuevo login', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      final c = await conSesion(backend, conEquipo: false);
      await expectLater(
        c.read(apiClientProvider).post('/auth/refresh'),
        throwsA(
          isA<ApiException>().having((e) => e.code, 'code', 'EQUIPO_REQUERIDO'),
        ),
      );
      await _esperar();
      expect(c.read(sessionTokenProvider), isNull);
      expect(
        c.read(motivoCierreSesionProvider),
        MotivoCierreSesion.equipoRequerido,
      );
    });

    test('EMPLEADO_NO_VINCULADO no cierra la sesión', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      backend.interceptarSiguiente(
        'GET',
        '/auth/me',
        (_) => const ApiResponse(
          403,
          '{"statusCode":403,"code":"EMPLEADO_NO_VINCULADO","message":"x"}',
        ),
      );
      final c = await conSesion(backend);
      await expectLater(
        c.read(apiClientProvider).get('/auth/me'),
        throwsA(isA<ApiException>()),
      );
      await _esperar();
      expect(c.read(sessionTokenProvider), isNotNull);
      expect(c.read(motivoCierreSesionProvider), isNull);
    });

    test('un 429 no cierra la sesión', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      backend.interceptarSiguiente(
        'GET',
        '/auth/me',
        (_) => const ApiResponse(429, '{"statusCode":429,"message":"x"}'),
      );
      final c = await conSesion(backend);
      await expectLater(
        c.read(apiClientProvider).get('/auth/me'),
        throwsA(isA<ApiException>()),
      );
      expect(c.read(sessionTokenProvider), isNotNull);
    });

    test('el siguiente login borra el motivo del cierre anterior', () async {
      final backend = FakeApiBackend(latency: Duration.zero);
      final c = await conSesion(backend);
      backend.auth.bloquear('mgarcia', _equipo);
      await expectLater(
        c.read(apiClientProvider).get('/auth/me'),
        throwsA(isA<ApiException>()),
      );
      await _esperar();
      expect(c.read(motivoCierreSesionProvider), isNotNull);
      await c.read(authViewModelProvider.future);
      // El celular compartido hay que bloquearlo para la primera persona.
      backend.auth.bloquear('mgarcia', equipoDePruebaId);
      backend.auth.aprobar('jperez', equipoDePruebaId);
      await c.read(authViewModelProvider.notifier).signIn('jperez', 'secreto');
      expect(c.read(motivoCierreSesionProvider), isNull);
    });
  });
}
