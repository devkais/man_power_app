import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:man_power_app/core/errors/app_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/platform/device_providers.dart';
import 'package:man_power_app/core/platform/local_biometrics.dart';
import 'package:man_power_app/core/storage/installation_storage.dart';
import 'package:man_power_app/core/storage/preferences.dart';
import 'package:man_power_app/core/storage/session_restore_lock.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/momento_telefono.dart';
import 'package:man_power_app/features/auth/data/local_acceso_biometrico_repository.dart';
import 'package:man_power_app/features/auth/domain/acceso_biometrico.dart';
import 'package:man_power_app/features/auth/presentation/acceso_biometrico_providers.dart';
import 'package:man_power_app/features/auth/presentation/acceso_biometrico_state.dart';
import 'package:man_power_app/features/auth/presentation/acceso_biometrico_view_model.dart';
import 'package:man_power_app/features/auth/domain/politica_sesion.dart';
import 'package:man_power_app/features/auth/presentation/auth_providers.dart';
import 'package:man_power_app/features/auth/presentation/auth_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_local_auth.dart';
import '../../support/reloj_negocio.dart';
import 'login_harness.dart';

class _Prueba {
  final celular = Celular();
  final sensor = FakeLocalAuth();
  final reloj = RelojDePrueba();
  late ProviderContainer c;

  /// Abre la app (otra vez): la memoria se pierde y lo guardado sigue.
  Future<void> abrir({SessionRestoreLock? senal}) async {
    c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        ...await celular.overrides(senal: senal),
        localBiometricsProvider.overrideWithValue(LocalBiometrics(sensor)),
        relojAccesoProvider.overrideWithValue(
          () => MomentoTelefono(
            utc: reloj.telefono,
            monotonico: reloj.monotonico,
          ),
        ),
      ],
    );
    addTearDown(c.dispose);
    addTearDown(BusinessClock.reset);
    c.listen(authViewModelProvider, (_, _) {});
    c.listen(coberturaAccesoProvider, (_, _) {});
    await pumpEventQueue();
  }

  AuthViewModel get auth => c.read(authViewModelProvider.notifier);
  AccesoBiometricoViewModel get acceso =>
      c.read(accesoBiometricoProvider.notifier);
  AccesoBiometricoState get estado => c.read(accesoBiometricoProvider);
  CoberturaAcceso get cobertura => c.read(coberturaAccesoProvider);
  String? get usuario => c.read(authViewModelProvider).value?.username;
  String? get preferencia => c
      .read(sharedPreferencesProvider)
      .getString(LocalAccesoBiometricoRepository.clave);

  Future<void> entrar([String usuario = 'mgarcia']) async {
    await c
        .read(installationStorageProvider)
        .ensureIdentity(); // id para aprobarlo
    if (usuario != 'mgarcia') {
      celular.backend.auth.bloquear('mgarcia', celular.installationId);
    }
    celular.backend.auth.aprobar(usuario, celular.installationId);
    await auth.signIn(usuario, 'secreto123');
  }

  /// Sesión abierta con el acceso activado.
  Future<void> activado() async {
    await abrir();
    await entrar();
    expect((await acceso.activar()).hecho, isTrue);
    sensor.dialogos = 0;
  }

  void ciclo(List<AppLifecycleState> estados) =>
      estados.forEach(acceso.alCambiarCiclo);

  void salir() => ciclo([
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
  ]);

  void volver() => ciclo([
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]);

  int peticiones(String ruta) => celular.red.de(ruta).length;
}

/// La señal de restauración no se puede guardar.
class _SenalRota extends MemoryRestoreLock {
  @override
  Future<void> activate() async => throw StateError('sin espacio');
}

void main() {
  late _Prueba p;
  setUp(() => p = _Prueba());

  group('tiempo en segundo plano', () {
    MomentoTelefono m(Duration pared, Duration crono) => MomentoTelefono(
      utc: DateTime.utc(2026, 12, 23, 12).add(pared),
      monotonico: crono,
    );
    final salida = m(Duration.zero, Duration.zero);
    const min = Duration(minutes: 1);

    for (final (nombre, pared, crono, pide) in [
      ('14:59', min * 15 - const Duration(seconds: 1), min * 14, false),
      ('15:00 exactos', min * 15, min * 15, true),
      ('una hora con el celular dormido', min * 60, min * 2, true),
      ('la hora se atrasó a mano', -min * 10, min * 2, true),
      ('la hora se adelantó a mano', min * 60, min, true),
      ('ajuste menor de la hora', min * 5, min * 5 + min ~/ 2, false),
    ]) {
      test(nombre, () {
        expect(requiereDesbloqueo(salida, m(pared, crono)), pide);
      });
    }

    test('las salidas repetidas cuentan desde la primera', () async {
      await p.activado();
      p.salir();
      p.reloj.avanzar(min * 10);
      // Asoma en las apps recientes sin llegar a volver.
      p.ciclo([AppLifecycleState.hidden, AppLifecycleState.inactive]);
      p.salir();
      p.reloj.avanzar(min * 5);
      p.volver();
      expect(p.estado, isA<AccesoBloqueado>());
    });
  });

  test('desactivado: ni pide ni tapa nada', () async {
    await p.abrir();
    await p.entrar();
    p.salir();
    p.reloj.avanzar(const Duration(hours: 3));
    p.volver();
    expect(p.cobertura, CoberturaAcceso.ninguna);
    expect(p.sensor.dialogos, 0);
  });

  group('activar', () {
    test('guarda la cuenta y la instalación, nada más', () async {
      await p.activado();
      expect(p.estado, isA<AccesoDesbloqueado>());
      expect(p.preferencia, '3|${p.celular.installationId}');
    });

    test('cancelar no cambia nada ni avisa', () async {
      await p.abrir();
      await p.entrar();
      p.sensor.respuesta = const LocalAuthException(
        code: LocalAuthExceptionCode.userCanceled,
      );
      final cambio = await p.acceso.activar();
      expect((cambio.hecho, cambio.aviso), (false, null));
      expect(p.preferencia, isNull);
      expect(p.usuario, 'mgarcia');
    });

    test('el resultado de otra sesión se descarta', () async {
      await p.abrir();
      await p.entrar();
      p.sensor.espera = Completer();
      final cambio = p.acceso.activar();
      await pumpEventQueue();
      await p.auth.signOut();
      await p.entrar('jperez');
      p.sensor.espera!.complete();
      expect((await cambio).hecho, isFalse);
      expect(p.estado, isA<AccesoDesactivado>());
      expect(p.preferencia, isNull);
    });
  });

  group('desactivar', () {
    test('pide verificar y conserva la sesión', () async {
      await p.activado();
      expect((await p.acceso.desactivar()).hecho, isTrue);
      expect(p.sensor.dialogos, 1);
      expect(p.preferencia, isNull);
      expect(p.usuario, 'mgarcia');
    });

    test('sin reconocer, sigue activo y lo dice', () async {
      await p.activado();
      p.sensor.respuesta = false;
      final cambio = await p.acceso.desactivar();
      expect(cambio.hecho, isFalse);
      expect(cambio.aviso, isNotNull);
      expect(p.estado.activo, isTrue);
      expect(p.preferencia, isNotNull);
    });
  });

  group('abrir la app', () {
    test('no lee el token ni llama al servidor hasta desbloquear', () async {
      await p.activado();
      final antes = p.peticiones('/auth/me');
      await p.abrir();
      expect(p.cobertura, CoberturaAcceso.bloqueo);
      expect(p.c.read(sessionTokenProvider), isNull);
      expect(p.peticiones('/auth/me'), antes);

      await p.acceso.desbloquearAlAbrir();
      await pumpEventQueue();
      expect(p.usuario, 'mgarcia');
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.peticiones('/auth/me'), antes + 1);
    });

    test('cancelar: el diálogo no vuelve solo y el botón funciona', () async {
      await p.activado();
      await p.abrir();
      p.sensor.respuesta = const LocalAuthException(
        code: LocalAuthExceptionCode.userCanceled,
      );
      await p.acceso.desbloquearAlAbrir();
      p.ciclo([AppLifecycleState.inactive, AppLifecycleState.resumed]);
      p.salir();
      p.volver();
      await p.acceso.desbloquearAlAbrir();
      expect(p.sensor.dialogos, 1);
      expect(p.estado, isA<AccesoBloqueado>());

      p.sensor.respuesta = true;
      await p.acceso.desbloquear();
      await pumpEventQueue();
      expect(p.usuario, 'mgarcia');
    });

    test('sin sesión guardada va al login sin pedir nada', () async {
      await p.activado();
      await p.celular.token.clear();
      await p.abrir();
      expect(p.c.read(authViewModelProvider).hasValue, isTrue);
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.sensor.dialogos, 0);
    });

    test('un borrado pendiente va antes que cualquier desbloqueo', () async {
      await p.activado();
      await p.c.read(sessionRestoreLockProvider).activate();
      await p.abrir();
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.usuario, isNull);
      expect(await p.celular.token.read(), isNull);
      expect(p.sensor.dialogos, 0);
    });

    test(
      '«Usar contraseña»: al login, y al reabrir se vuelve a pedir',
      () async {
        await p.activado();
        await p.abrir();
        p.auth.usarContrasena();
        await pumpEventQueue();
        expect(p.c.read(authViewModelProvider).hasValue, isTrue);
        expect(p.usuario, isNull);
        expect(p.cobertura, CoberturaAcceso.ninguna);
        expect(await p.celular.token.read(), isNotNull);

        await p.abrir();
        expect(p.cobertura, CoberturaAcceso.bloqueo);
      },
    );

    test(
      'token vencido: contraseña, y después el acceso sigue activo',
      () async {
        await p.activado();
        p.celular.backend.interceptarSiguiente(
          'GET',
          '/auth/me',
          (_) => const ApiResponse(401, '{"message":"x"}'),
        );
        await p.abrir();
        await p.acceso.desbloquear();
        await pumpEventQueue();
        expect(p.usuario, isNull);
        expect(p.cobertura, CoberturaAcceso.ninguna);
        await p.entrar();
        expect(p.estado, isA<AccesoDesbloqueado>());
      },
    );
  });

  group('volver a la app', () {
    test('antes de 15 min: solo se tapa mientras no está a la vista', () async {
      await p.activado();
      p.salir();
      expect(p.cobertura, CoberturaAcceso.privacidad);
      p.reloj.avanzar(const Duration(minutes: 14, seconds: 59));
      p.volver();
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.sensor.dialogos, 0);
    });

    test('a los 15 min bloquea; desbloquear no llama al servidor', () async {
      await p.activado();
      final serie = p.c.read(sesionIdProvider);
      p.salir();
      p.reloj.suspender(const Duration(minutes: 15));
      p.volver();
      expect(p.cobertura, CoberturaAcceso.bloqueo);
      final antes = p.celular.red.peticiones.length;
      await p.acceso.desbloquearAlAbrir();
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.celular.red.peticiones.length, antes);
      expect(p.c.read(sesionIdProvider), serie);
    });

    test('un diálogo del sistema tapa, pero no el de la biometría', () async {
      await p.activado();
      p.acceso.alCambiarCiclo(AppLifecycleState.inactive);
      expect(p.cobertura, CoberturaAcceso.privacidad);
      p.acceso.alCambiarCiclo(AppLifecycleState.resumed);
      expect(p.cobertura, CoberturaAcceso.ninguna);

      p.sensor.espera = Completer();
      final marca = p.c.read(localBiometricsProvider).authenticate('marcar');
      p.acceso.alCambiarCiclo(AppLifecycleState.inactive);
      expect(p.cobertura, CoberturaAcceso.ninguna);
      p.sensor.espera!.complete();
      await marca;
    });
  });

  group('bloquear a mano', () {
    test('sigue bloqueada al volver enseguida y conserva la sesión', () async {
      await p.activado();
      final token = p.c.read(sessionTokenProvider);
      p.acceso.bloquear();
      expect(p.cobertura, CoberturaAcceso.bloqueo);
      // Con Face ID, abrir el diálogo enseguida la desbloquearía sola.
      await p.acceso.desbloquearAlAbrir();
      expect(p.sensor.dialogos, 0);

      p.salir();
      p.volver();
      expect(p.cobertura, CoberturaAcceso.bloqueo);
      expect(p.c.read(sessionTokenProvider), token);
      expect(p.peticiones('/auth/logout'), 0);
      await p.acceso.desbloquearAlAbrir();
      expect(p.sensor.dialogos, 1);
      expect(p.cobertura, CoberturaAcceso.ninguna);
    });

    test('la sesión termina bloqueada: queda el login', () async {
      await p.activado();
      p.acceso.bloquear();
      p.sensor.espera = Completer();
      final desbloqueo = p.acceso.desbloquear();
      await p.c
          .read(sessionTokenProvider.notifier)
          .expirar(p.c.read(sessionTokenProvider)!);
      await pumpEventQueue();
      expect(p.cobertura, CoberturaAcceso.ninguna);
      p.sensor.espera!.complete();
      await desbloqueo;
      expect(p.usuario, isNull);
      expect(p.estado, isA<AccesoBloqueado>());
    });
  });

  test('cerrar sesión borra el token y la asociación', () async {
    await p.activado();
    await p.auth.signOut();
    expect(p.preferencia, isNull);
    expect(await p.celular.token.read(), isNull);
    expect(p.peticiones('/auth/logout'), 1);
    expect(p.estado, isA<AccesoDesactivado>());
  });

  group('cierre a medias', () {
    test('la preferencia se borra después de asegurar el token', () async {
      await p.activado();
      final escritura = Completer<void>();
      p.celular.token.retencion = escritura.future;
      // Una escritura del token sigue pendiente al salir.
      unawaited(
        p.c.read(sessionTokenProvider.notifier).renovar(() async => 'nuevo'),
      );
      await pumpEventQueue();
      unawaited(p.auth.signOut());
      await pumpEventQueue();
      expect(p.usuario, isNull);
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.preferencia, isNotNull);

      escritura.complete();
      await pumpEventQueue();
      expect(await p.celular.token.read(), isNull);
      expect(p.preferencia, isNull);
    });

    test('si no se pudo cerrar, al reabrir sigue protegida', () async {
      final senal = _SenalRota();
      await p.abrir(senal: senal);
      await p.entrar();
      await p.acceso.activar();
      p.celular.token.borradosFallidos = 99;
      await p.auth.signOut();
      expect(
        p.c.read(motivoCierreSesionProvider),
        MotivoCierreSesion.sesionSinBorrar,
      );
      expect(p.preferencia, isNotNull);

      await p.abrir(senal: senal);
      expect(p.cobertura, CoberturaAcceso.bloqueo);
      expect(p.usuario, isNull);
    });

    test('un cierre lento no toca lo que activó quien entró después', () async {
      await p.activado();
      final salida = Completer<void>();
      p.celular.token.retencion = salida.future;
      unawaited(
        p.c.read(sessionTokenProvider.notifier).renovar(() async => 'nuevo'),
      );
      await pumpEventQueue();
      final cierre = p.auth.signOut();
      final ingreso = p.entrar('jperez');
      await pumpEventQueue();
      p.celular.token.retencion = null;
      salida.complete();
      await ingreso;
      await p.acceso.activar();
      await cierre;
      await pumpEventQueue();
      expect(p.usuario, 'jperez');
      expect(p.preferencia, isNotNull);
      expect(p.estado, isA<AccesoDesbloqueado>());
    });

    test('salir y volver a entrar enseguida no hereda el acceso', () async {
      await p.activado();
      p.acceso.alCerrarSesion();
      await p.entrar();
      expect(p.estado, isA<AccesoDesactivado>());
      expect(p.preferencia, isNull);
    });
  });

  group('reinstalación en iPhone', () {
    late MemoryInstallationMarkerStore marca;
    setUp(() {
      marca = MemoryInstallationMarkerStore();
      p.celular.marca = marca;
    });

    /// El Keychain sobrevive; las preferencias, no.
    Future<void> reinstalar() async {
      marca.value = null;
      await (await SharedPreferences.getInstance()).clear();
      await p.abrir();
    }

    test('el token anterior no se restaura', () async {
      await p.activado();
      final antes = p.peticiones('/auth/me');
      await reinstalar();
      expect(p.usuario, isNull);
      expect(p.c.read(authViewModelProvider).hasValue, isTrue);
      expect(await p.celular.token.read(), isNull);
      expect(p.peticiones('/auth/me'), antes);
    });

    test(
      'tampoco tras un login fallido, que ya marca la instalación',
      () async {
        await p.activado();
        await reinstalar();
        await p.c.read(installationStorageProvider).ensureIdentity();
        await expectLater(
          p.auth.signIn('mgarcia', 'incorrecta'),
          throwsA(isA<AppException>()),
        );
        expect(marca.value, isNotNull);
        await p.abrir();
        expect(p.usuario, isNull);
      },
    );

    test('actualizar la app conserva sesión, identidad y acceso', () async {
      await p.activado();
      final id = p.celular.installationId;
      await p.abrir();
      expect(p.cobertura, CoberturaAcceso.bloqueo);
      await p.acceso.desbloquear();
      await pumpEventQueue();
      expect(p.usuario, 'mgarcia');
      expect(p.celular.installationId, id);
    });

    test('si no se puede saber, se reintenta y no se borra nada', () async {
      await p.abrir();
      await p.entrar();
      p.celular.identidad.readError = StateError('bloqueado');
      await p.abrir();
      expect(p.c.read(authViewModelProvider).hasError, isTrue);
      expect(await p.celular.token.read(), isNotNull);
      p.celular.identidad.readError = null;
      p.c.invalidate(authViewModelProvider);
      await pumpEventQueue();
      expect(p.usuario, 'mgarcia');
    });
  });

  test('entrar con otra cuenta elimina la asociación anterior', () async {
    await p.activado();
    p.acceso.bloquear();
    p.auth.usarContrasena();
    await p.entrar('jperez');
    expect(p.preferencia, isNull);
    expect(p.estado, isA<AccesoDesactivado>());
    expect(await p.acceso.tomarOferta(), isTrue);
  });

  test('la misma cuenta con contraseña conserva el acceso', () async {
    await p.activado();
    p.acceso.bloquear();
    p.auth.usarContrasena();
    await p.entrar();
    expect(p.estado, isA<AccesoDesbloqueado>());
  });

  test('sin huella ni rostro en el celular, la contraseña lo retira', () async {
    await p.activado();
    p.acceso.bloquear();
    p.sensor.respuesta = const LocalAuthException(
      code: LocalAuthExceptionCode.noBiometricsEnrolled,
    );
    await p.acceso.desbloquear();
    expect(p.estado, isA<AccesoConError>());
    p.auth.usarContrasena();
    await p.entrar();
    expect(p.estado, isA<AccesoDesactivado>());
  });

  test('un fallo técnico del sensor no retira el acceso', () async {
    await p.activado();
    p.acceso.bloquear();
    p.sensor.respuesta = const LocalAuthException(
      code: LocalAuthExceptionCode.deviceError,
    );
    await p.acceso.desbloquear();
    expect(p.estado, isA<AccesoConError>());
    p.auth.usarContrasena();
    await p.entrar();
    expect(p.estado, isA<AccesoDesbloqueado>());
    expect(p.preferencia, isNotNull);
  });

  for (final (caso, valor) in [
    ('activado en otra instalación', '3|otra'),
    ('preferencia dañada', '3'),
    ('preferencia dañada sin instalación', '3|'),
  ]) {
    test('$caso: se pide la contraseña', () async {
      await p.activado();
      await p.c
          .read(sharedPreferencesProvider)
          .setString(LocalAccesoBiometricoRepository.clave, valor);
      await p.abrir();
      expect(p.usuario, isNull);
      expect(p.cobertura, CoberturaAcceso.ninguna);
      expect(p.preferencia, isNull);
      expect(await p.celular.token.read(), isNull);
      expect(p.sensor.dialogos, 0);
    });
  }

  group('oferta', () {
    test('una vez por ingreso y nunca más tras «Ahora no»', () async {
      await p.abrir();
      await p.entrar();
      expect(await p.acceso.tomarOferta(), isTrue);
      expect(await p.acceso.tomarOferta(), isFalse);
      await p.acceso.rechazarOferta();
      await p.auth.signOut();
      await p.entrar();
      expect(await p.acceso.tomarOferta(), isFalse);
    });

    test('ni al restaurar la sesión ni sin biometría registrada', () async {
      p.sensor.registradas = [];
      await p.abrir();
      await p.entrar();
      expect(await p.acceso.tomarOferta(), isFalse);
      p.sensor.registradas = [BiometricType.face];
      await p.abrir();
      expect(p.usuario, 'mgarcia');
      expect(await p.acceso.tomarOferta(), isFalse);
    });
  });
}
