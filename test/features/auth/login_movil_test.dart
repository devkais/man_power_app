import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/platform/device_channel.dart';
import 'package:man_power_app/core/platform/device_integrity.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/auth/presentation/auth_providers.dart';
import 'package:man_power_app/features/auth/presentation/auth_view_model.dart';
import 'package:man_power_app/features/auth/presentation/login_state.dart';
import 'package:man_power_app/features/auth/presentation/login_view_model.dart';
import 'package:man_power_app/features/auth/presentation/renovacion_sesion_sync.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import 'login_harness.dart';

Future<void> _esperar() async {
  for (var i = 0; i < 30; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

/// Abre "la app" en [celular] y espera la restauración.
Future<ProviderContainer> _abrir(Celular celular) async {
  final c = ProviderContainer(
    retry: reintentoLectura,
    overrides: await celular.overrides(),
  );
  addTearDown(c.dispose);
  await c.read(authViewModelProvider.future);
  c.listen(loginViewModelProvider, (_, _) {});
  return c;
}

Future<LoginState> _entrar(
  ProviderContainer c, [
  String usuario = 'mgarcia',
  String clave = 'secreto',
]) async {
  await c.read(loginViewModelProvider.notifier).entrar(usuario, clave);
  return c.read(loginViewModelProvider);
}

/// Primer intento (pendiente), aprobación de RRHH y reintento manual.
Future<ProviderContainer> _conSesion(Celular celular) async {
  final c = await _abrir(celular);
  await _entrar(c);
  celular.backend.auth.aprobar('mgarcia', celular.installationId);
  expect(await _entrar(c), isA<LoginCompletado>());
  return c;
}

void _volver(RenovacionSesionSync sync) {
  for (final estado in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    sync.alCambiarCiclo(estado);
  }
}

ApiResponse _error(int status, [String? code]) => ApiResponse(
  status,
  '{"statusCode":$status,${code == null ? '' : '"code":"$code",'}'
  '"message":"x"}',
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('login', () {
    test('celular nuevo queda pendiente y solo se reintenta a mano', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      expect(await _entrar(c), isA<EquipoPendiente>());
      await _esperar();
      expect(celular.red.de('/auth/login'), hasLength(1));
      expect(c.read(sessionTokenProvider), isNull);

      celular.backend.auth.aprobar('mgarcia', celular.installationId);
      expect(await _entrar(c), isA<LoginCompletado>());
      expect(celular.red.de('/auth/login'), hasLength(2));
      final usuario = c.read(authViewModelProvider).value!;
      expect(usuario.equipoMovilId, isNotNull);
      expect(usuario.activo, isTrue);
      expect(await celular.token.read(), c.read(sessionTokenProvider));
    });

    test('celular bloqueado', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      await _entrar(c);
      celular.backend.auth.bloquear('mgarcia', celular.installationId);
      expect(await _entrar(c), isA<EquipoBloqueado>());
      expect(c.read(sessionTokenProvider), isNull);
    });

    test('credenciales inválidas y campos vacíos', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      final estado = await _entrar(c, 'mgarcia', '12');
      expect(estado, isA<CredencialesInvalidas>());
      expect(estado.mensaje, 'Credenciales invalidas');
      expect(await _entrar(c, ' ', 'x'), isA<CredencialesInvalidas>());
      expect(await _entrar(c, 'u' * 51, 'x'), isA<CredencialesInvalidas>());
      expect(await _entrar(c, 'u', 'x' * 256), isA<CredencialesInvalidas>());
      expect(celular.red.de('/auth/login'), hasLength(1));

      // Los máximos del contrato (50 y 255) sí se envían.
      await _entrar(c, 'u' * 50, 'x' * 255);
      expect(celular.red.de('/auth/login'), hasLength(2));
    });

    test('429 con y sin Retry-After', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      for (var i = 0; i < 5; i++) {
        await _entrar(c);
      }
      final sinEspera = await _entrar(c) as DemasiadosIntentos;
      expect(sinEspera.espera, isNull);
      expect(sinEspera.desdePendiente, isTrue);
      expect(sinEspera.mensaje, contains('5 minutos'));

      celular.backend.interceptarSiguiente(
        'POST',
        '/auth/login',
        (_) =>
            const ApiResponse(429, '{"message":"x"}', {'retry-after': '300'}),
      );
      final conEspera = await _entrar(c) as DemasiadosIntentos;
      expect(conEspera.espera, const Duration(minutes: 5));
      expect(conEspera.mensaje, contains('5 min'));
    });

    test('usuario sin empleado vinculado entra sin empleado', () async {
      final celular = Celular();
      celular.backend.auth.desvincular('mgarcia');
      final c = await _conSesion(celular);
      expect(c.read(authViewModelProvider).value!.tieneEmpleado, isFalse);
    });

    test('doble pulsación envía un solo login', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      final vm = c.read(loginViewModelProvider.notifier);
      final primero = vm.entrar('mgarcia', 'secreto');
      final segundo = vm.entrar('mgarcia', 'secreto');
      expect(c.read(loginViewModelProvider).ocupado, isTrue);
      await Future.wait([primero, segundo]);
      expect(celular.red.de('/auth/login'), hasLength(1));
    });

    test('un 200 mal formado es un error controlado', () async {
      for (final cuerpo in [
        '{}',
        '<html></html>',
        '[]',
        '{"accessToken":"t","user":{"nombre":"x"}}',
      ]) {
        final celular = Celular();
        final c = await _abrir(celular);
        celular.backend.interceptarSiguiente(
          'POST',
          '/auth/login',
          (_) => ApiResponse(200, cuerpo),
        );
        expect(await _entrar(c), isA<ErrorDeConexion>(), reason: cuerpo);
        expect(c.read(sessionTokenProvider), isNull);
      }
    });

    test('sin red', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      celular.backend.interceptarSiguiente(
        'POST',
        '/auth/login',
        (_) => throw const NetworkException(),
      );
      expect(await _entrar(c), isA<ErrorDeConexion>());
    });

    test('un dato del celular rechazado no culpa a las credenciales', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      celular.backend.interceptarSiguiente(
        'POST',
        '/auth/login',
        (_) => const ApiResponse(
          400,
          '{"message":"Revisa","fieldErrors":{"clavePublica":"must be"}}',
        ),
      );
      final estado = await _entrar(c);
      expect(estado, isA<ErrorDeEquipo>());
      expect(estado.mensaje, isNot(contains('must be')));

      celular.backend.interceptarSiguiente(
        'POST',
        '/auth/login',
        (_) => const ApiResponse(
          400,
          '{"message":"Revisa","fieldErrors":{"password":"Muy corta"}}',
        ),
      );
      final credenciales = await _entrar(c);
      expect(credenciales, isA<CredencialesInvalidas>());
      expect(credenciales.mensaje, contains('Muy corta'));
    });

    test('la contraseña no queda en estados, registros ni errores', () async {
      const clave = 'Clave-Unica-9731';
      final textos = <String>[];
      final original = debugPrint;
      debugPrint = (mensaje, {wrapWidth}) => textos.add('$mensaje');
      addTearDown(() => debugPrint = original);

      final celular = Celular();
      final c = await _abrir(celular);
      c.listen(loginViewModelProvider, (_, e) => textos.add('$e ${e.mensaje}'));
      c.listen(authViewModelProvider, (_, e) => textos.add('$e'));
      final respuestas = <Intercepcion>[
        (procesar) => procesar(),
        (_) => _error(401),
        (_) => _error(429),
        (_) => _error(500),
        (_) => const ApiResponse(200, '{}'),
        (_) => throw const NetworkException(),
        (_) => throw StateError('inesperado'),
      ];
      for (final respuesta in respuestas) {
        celular.backend.interceptarSiguiente('POST', '/auth/login', respuesta);
        await _entrar(c, 'mgarcia', clave);
      }
      expect(celular.red.de('/auth/login'), hasLength(respuestas.length));
      textos.addAll(celular.red.peticiones.map((p) => '$p'));
      expect(textos, isNotEmpty);
      expect(textos.where((t) => t.contains(clave)), isEmpty);
    });

    for (final (etapa, metodo, ruta) in [
      ('del login', 'POST', '/auth/login'),
      ('de /auth/me', 'GET', '/auth/me'),
    ]) {
      test('cancelar a la espera $etapa no autentica y entra otra '
          'persona', () async {
        final celular = Celular();
        final c = await _abrir(celular);
        await _entrar(c);
        celular.backend.auth.aprobar('mgarcia', celular.installationId);
        final retenida = Completer<void>();
        celular.backend.interceptarSiguiente(metodo, ruta, (procesar) async {
          final respuesta = procesar();
          await retenida.future;
          return respuesta;
        });
        final vm = c.read(loginViewModelProvider.notifier);
        final intento = vm.entrar('mgarcia', 'secreto');
        await _esperar();
        expect(c.read(loginViewModelProvider), isA<Autenticando>());

        vm.reiniciar();
        expect(c.read(loginViewModelProvider), isA<LoginInicial>());
        celular.backend.auth
          ..bloquear('mgarcia', celular.installationId)
          ..aprobar('jperez', celular.installationId);
        expect(await _entrar(c, 'jperez'), isA<LoginCompletado>());

        retenida.complete();
        await intento;
        await _esperar();
        expect(c.read(loginViewModelProvider), isA<LoginCompletado>());
        expect(c.read(authViewModelProvider).value!.username, 'jperez');
        expect(await celular.token.read(), c.read(sessionTokenProvider));
      });
    }

    test('cancelar mientras se prepara el celular no envía el login', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      final vm = c.read(loginViewModelProvider.notifier);
      final intento = vm.entrar('mgarcia', 'secreto');
      vm.reiniciar();
      await intento;
      expect(c.read(loginViewModelProvider), isA<LoginInicial>());
      expect(celular.red.de('/auth/login'), isEmpty);
    });

    test('identidad no disponible: mensaje y ningún login', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      celular.canal.statusError = DeviceErrorCode.keyUnavailableTemporarily;
      final temporal = await _entrar(c);
      expect(temporal, isA<ErrorDeEquipo>());
      expect(temporal.mensaje, contains('vuelve a intentarlo'));

      celular.canal.statusError = DeviceErrorCode.internal;
      expect((await _entrar(c)).mensaje, contains('reinstala la app'));
      expect(celular.red.de('/auth/login'), isEmpty);

      // Recuperado el almacén, el mismo botón funciona.
      celular.canal.statusError = null;
      expect(await _entrar(c), isA<EquipoPendiente>());
    });

    test('otro empleado en el mismo celular queda pendiente', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      final id = celular.installationId;
      await c.read(authViewModelProvider.notifier).signOut();

      expect(await _entrar(c, 'jperez'), isA<EquipoPendiente>());
      expect(
        celular.red.de('/auth/login').last.body,
        containsPair('installationId', id),
      );
      expect(await _entrar(c), isA<LoginCompletado>());
      expect(celular.installationId, id);
      expect(celular.canal.created, 1);
    });
  });

  group('cuerpo exacto del login', () {
    test('Android', () async {
      final celular = Celular();
      final c = await _abrir(celular);
      await _entrar(c, ' mgarcia ');
      expect(celular.red.de('/auth/login').single.body, {
        'username': 'mgarcia',
        'password': 'secreto',
        'installationId': celular.installationId,
        'plataforma': 'android',
        'appVersion': '1.0.7',
        'clavePublica': celular.canal.keys.values.single,
        'nombre': 'Prueba',
        'fabricante': 'Fab',
        'modelo': 'M1',
        'sistemaVersion': '14',
      });
    });

    test('iOS lleva la atestación de App Attest', () async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final celular = Celular();
      final c = await _abrir(celular);
      await _entrar(c);
      final body = celular.red.de('/auth/login').single.body! as Map;
      expect(body.keys, {
        'username',
        'password',
        'installationId',
        'plataforma',
        'appVersion',
        'clavePublica',
        'nombre',
        'fabricante',
        'modelo',
        'sistemaVersion',
        'atestacionIntegridad',
      });
      expect(body['plataforma'], 'ios');
      expect((body['atestacionIntegridad'] as Map).keys, {
        'keyId',
        'attestation',
      });
    });

    test(
      'iOS sin App Attest: el campo se omite y decide el servidor',
      () async {
        debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        final celular = Celular();
        celular.canal.integrityError = DeviceErrorCode.unsupported;

        // Lectura estricta del contrato: es obligatorio en iOS.
        final rechazado = await _abrir(celular);
        expect(await _entrar(rechazado), isA<ErrorDeEquipo>());
        expect(rechazado.read(sessionTokenProvider), isNull);

        // Si ManPower lo admite, se entra igual.
        celular.backend.auth.aceptaIosSinAtestacion = true;
        final c = await _conSesion(celular);
        final body = celular.red.de('/auth/login').last.body! as Map;
        expect(body.containsKey('atestacionIntegridad'), isFalse);
        expect(c.read(authViewModelProvider).value, isNotNull);
      },
    );
  });

  group('renovación', () {
    test(
      'conserva la sesión, sustituye el token y actualiza permisos',
      () async {
        final celular = Celular();
        final c = await _conSesion(celular);
        final sesion = c.read(sesionIdProvider);
        final viejo = c.read(sessionTokenProvider);
        celular.backend.auth.cambiarPermisos('mgarcia', [
          'vacaciones.personales.ver',
        ]);

        await c.read(authViewModelProvider.notifier).renovarSesion();

        expect(c.read(sessionTokenProvider), isNot(viejo));
        expect(await celular.token.read(), c.read(sessionTokenProvider));
        expect(c.read(sesionIdProvider), sesion);
        expect(c.read(authViewModelProvider).value!.permisos, [
          'vacaciones.personales.ver',
        ]);
        final refresh = celular.red.de('/auth/refresh').single;
        expect(refresh.body, isNull);
        expect(refresh.headers['Authorization'], 'Bearer $viejo');
      },
    );

    test('sin cambios no notifica a quien observa al usuario', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      var avisos = 0;
      c.listen(usuarioActualProvider, (_, _) => avisos++);
      await c.read(authViewModelProvider.notifier).renovarSesion();
      await _esperar();
      expect(avisos, 0);
    });

    test('las llamadas simultáneas hacen una sola petición', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      final auth = c.read(authViewModelProvider.notifier);
      await Future.wait([auth.renovarSesion(), auth.renovarSesion()]);
      expect(celular.red.de('/auth/refresh'), hasLength(1));
    });

    test(
      'sin red, 429, 5xx o un 200 mal formado conservan la sesión',
      () async {
        final celular = Celular();
        final c = await _conSesion(celular);
        final token = c.read(sessionTokenProvider);
        for (final respuesta in <Intercepcion>[
          (_) => throw const NetworkException(),
          (_) => _error(429),
          (_) => _error(503),
          (_) => const ApiResponse(200, '{}'),
        ]) {
          celular.backend.interceptarSiguiente(
            'POST',
            '/auth/refresh',
            respuesta,
          );
          await c.read(authViewModelProvider.notifier).renovarSesion();
          expect(c.read(sessionTokenProvider), token);
          expect(await celular.token.read(), token);
          expect(c.read(authViewModelProvider).value, isNotNull);
          expect(c.read(motivoCierreSesionProvider), isNull);
        }
      },
    );

    for (final (status, code, motivo) in [
      (401, null, MotivoCierreSesion.sesionVencida),
      (401, 'EQUIPO_BLOQUEADO', MotivoCierreSesion.equipoBloqueado),
      (403, 'EQUIPO_REQUERIDO', MotivoCierreSesion.equipoRequerido),
    ]) {
      test('refresh $status ${code ?? ''} cierra con motivo', () async {
        final celular = Celular();
        final c = await _conSesion(celular);
        celular.backend.interceptarSiguiente(
          'POST',
          '/auth/refresh',
          (_) => _error(status, code),
        );
        await c.read(authViewModelProvider.notifier).renovarSesion();
        await _esperar();
        expect(c.read(sessionTokenProvider), isNull);
        expect(await celular.token.read(), isNull);
        expect(c.read(authViewModelProvider).value, isNull);
        expect(c.read(motivoCierreSesionProvider), motivo);
      });
    }

    test('si el token nuevo no se guarda, la sesión sigue con él', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      final viejo = c.read(sessionTokenProvider);
      celular.token.fallaEscritura = true;
      await c.read(authViewModelProvider.notifier).renovarSesion();
      expect(c.read(sessionTokenProvider), isNot(viejo));
      expect(c.read(authViewModelProvider).value, isNotNull);
      expect(await c.read(apiClientProvider).get('/auth/me'), isNotNull);

      celular.token.fallaEscritura = false;
      await c.read(authViewModelProvider.notifier).renovarSesion();
      expect(await celular.token.read(), c.read(sessionTokenProvider));
    });
  });

  group('cierre de sesión', () {
    test('durante un refresh: la respuesta tardía no revive a nadie', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      final auth = c.read(authViewModelProvider.notifier);
      final retenida = Completer<void>();
      celular.backend.interceptarSiguiente('POST', '/auth/refresh', (
        procesar,
      ) async {
        final respuesta = procesar();
        await retenida.future;
        return respuesta;
      });
      final renovacion = auth.renovarSesion();
      await _esperar();
      await auth.signOut();
      expect(c.read(authViewModelProvider).value, isNull);
      expect(await celular.token.read(), isNull);

      celular.backend.auth
        ..bloquear('mgarcia', celular.installationId)
        ..aprobar('jperez', celular.installationId);
      expect(await _entrar(c, 'jperez'), isA<LoginCompletado>());
      final token = c.read(sessionTokenProvider);
      retenida.complete();
      await renovacion;
      await _esperar();
      expect(c.read(authViewModelProvider).value!.username, 'jperez');
      expect(c.read(sessionTokenProvider), token);
      expect(await celular.token.read(), token);
    });

    test('salir y volver a entrar conserva la identidad del celular', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      await c.read(authViewModelProvider.notifier).signOut();
      // El celular ya está aprobado: entra sin otra solicitud.
      expect(await _entrar(c), isA<LoginCompletado>());
      final logins = celular.red
          .de('/auth/login')
          .map((p) => p.body! as Map)
          .toList();
      for (final campo in ['installationId', 'clavePublica']) {
        expect(logins.last[campo], isNotNull);
        expect(logins.map((l) => l[campo]).toSet(), hasLength(1));
      }
    });

    test('un fallo pasajero al borrar no deja el token guardado', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      celular.token.borradosFallidos = 1;
      await c.read(authViewModelProvider.notifier).signOut();
      expect(await celular.token.read(), isNull);
    });

    test('termina bien aunque falle el almacén o la respuesta', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      celular.token.borradosFallidos = 2;
      celular.backend.interceptarSiguiente(
        'POST',
        '/auth/logout',
        (_) => const ApiResponse(200, '<html></html>'),
      );
      await c.read(authViewModelProvider.notifier).signOut();
      expect(celular.red.de('/auth/logout'), hasLength(1));
      expect(c.read(authViewModelProvider).value, isNull);
      expect(c.read(sessionTokenProvider), isNull);
    });
  });

  group('coordinador de ciclo de vida', () {
    test('conserva el mes elegido y no repite consultas si cambia el '
        'día', () async {
      final celular = Celular();
      final c = await _conSesion(celular);
      c.listen(renovacionSesionSyncProvider, (_, _) {});
      c.listen(mesAsistenciasProvider, (_, _) {});
      c.listen(tramosReferenciaProvider, (_, _) {});
      c.listen(registrosHoyProvider, (_, _) {});
      c.read(mesAsistenciasProvider.notifier).elegir(DateTime(2026, 10));
      final mes = c.read(periodoMesActualProvider);
      c.listen(reporteAsistenciasProvider(mes), (_, _) {});
      await _esperar();
      final desde = celular.red.peticiones.length;

      final retenida = Completer<void>();
      celular.backend.interceptarSiguiente('POST', '/auth/refresh', (
        procesar,
      ) async {
        await retenida.future;
        return procesar();
      });
      _volver(c.read(renovacionSesionSyncProvider.notifier));
      await _esperar();
      // Con la renovación en curso, el reloj pasa al día siguiente.
      BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 9, 15);
      celular.backend.reloj.avanzar(const Duration(days: 1));
      c.read(businessDayProvider.notifier).check();
      await _esperar();
      expect(celular.red.peticiones.skip(desde).map((p) => p.path), [
        '/auth/refresh',
      ]);

      retenida.complete();
      await _esperar();
      final consultas = [
        for (final p in celular.red.peticiones.skip(desde + 1))
          '${p.path} ${p.query}',
      ];
      expect(consultas.where((q) => q.contains('2026-12-09')), hasLength(2));
      expect(consultas.toSet(), hasLength(consultas.length));
      expect(c.read(periodoMesActualProvider), mes);
    });

    test('renueva una vez la sesión restaurada', () async {
      final celular = Celular();
      (await _conSesion(celular)).dispose();
      expect(celular.red.de('/auth/refresh'), isEmpty);

      final c = await _abrir(celular);
      c.listen(renovacionSesionSyncProvider, (_, _) {});
      await _esperar();
      expect(celular.red.de('/auth/refresh'), hasLength(1));
    });

    test('tras un login no renueva; al volver sí, y recarga', () async {
      final celular = Celular();
      var recargas = 0;
      final c = ProviderContainer(
        retry: reintentoLectura,
        overrides: await celular.overrides(recargar: () => recargas++),
      );
      addTearDown(c.dispose);
      await c.read(authViewModelProvider.future);
      final auth = c.read(authViewModelProvider.notifier);
      final equipo = await c.read(equipoRepositoryProvider).obtenerRegistro();
      celular.backend.auth.aprobar('mgarcia', equipo.installationId);
      await auth.signIn('mgarcia', 'secreto');
      c.listen(renovacionSesionSyncProvider, (_, _) {});
      await _esperar();
      expect(celular.red.de('/auth/refresh'), isEmpty);

      final sync = c.read(renovacionSesionSyncProvider.notifier);
      // Perder el foco un momento no renueva.
      sync.alCambiarCiclo(AppLifecycleState.inactive);
      sync.alCambiarCiclo(AppLifecycleState.resumed);
      await _esperar();
      expect(celular.red.de('/auth/refresh'), isEmpty);

      _volver(sync);
      await _esperar();
      expect(celular.red.de('/auth/refresh'), hasLength(1));
      expect(recargas, 1);
      // Un `resumed` repetido no cuenta como otro regreso.
      sync.alCambiarCiclo(AppLifecycleState.resumed);
      await _esperar();
      expect(celular.red.de('/auth/refresh'), hasLength(1));
    });
  });

  test('una simulación de integridad incompatible falla al abrir', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    expect(
      () => appOverrides(
        prefs: prefs,
        config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
        integridad: (url) =>
            IntegrityConfig.resolve(simulated: true, apiBaseUrl: url),
      ),
      throwsA(isA<IntegrityConfigException>()),
    );
  });
}
