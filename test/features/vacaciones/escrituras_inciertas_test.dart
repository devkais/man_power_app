/// Envíos de vacaciones con la app real sobre el backend falso: respuestas que
/// no dicen si se guardó, renovación de la sesión y cambio de cuenta.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/notifications/local_notifications.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/vacaciones/domain/borrador_solicitud.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/presentation/anulacion_solicitud_view_model.dart';
import 'package:man_power_app/features/vacaciones/presentation/solicitud_vacaciones_view_model.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_providers.dart';
import 'package:man_power_app/features/vacaciones/presentation/vacaciones_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';
import '../../support/reloj_negocio.dart';

const _nueva = (modo: ModoSolicitud.nueva, original: null);
const _crear = '/vacaciones/solicitudes';
const _historial = '/vacaciones/mis-solicitudes';
const _cuenta = '/vacaciones/mi-cuenta';

/// Backend falso que anota las peticiones recibidas.
class _Red implements ApiTransport {
  final backend = conEquipoAprobado(FakeApiBackend(latency: Duration.zero));
  final peticiones = <(String, String)>[];

  int veces(String metodo, String ruta) =>
      peticiones.where((p) => p == (metodo, ruta)).length;

  @override
  Future<ApiResponse> send(ApiRequest r) {
    peticiones.add((r.method, r.path));
    return backend.send(r);
  }
}

class _App {
  _App(this.red, this.tel, this.c);
  final _Red red;
  final RelojDePrueba tel;
  final ProviderContainer c;

  SolicitudVacacionesState estado([FormularioSolicitud f = _nueva]) =>
      c.read(solicitudVacacionesViewModelProvider(f));
  SolicitudVacacionesViewModel vm([FormularioSolicitud f = _nueva]) =>
      c.read(solicitudVacacionesViewModelProvider(f).notifier);

  /// Abre el formulario, como la hoja en pantalla.
  void abrir(FormularioSolicitud f) {
    c.listen(solicitudVacacionesViewModelProvider(f), (_, _) {});
    c.listen(contextoSolicitudProvider(f), (_, _) {});
  }

  /// La siguiente respuesta de [ruta]; con [guardar], tras procesarla.
  void responder(
    ApiResponse respuesta, {
    String metodo = 'POST',
    String ruta = _crear,
    bool guardar = true,
  }) => red.backend.interceptarSiguiente(metodo, ruta, (procesar) {
    if (guardar) expect(procesar().isSuccess, isTrue);
    return respuesta;
  });

  /// Empieza una renovación que no termina hasta completar el resultado.
  Completer<void> renovar() {
    final fin = Completer<void>();
    red.backend.interceptarSiguiente('POST', '/auth/refresh', (procesar) async {
      await fin.future;
      return procesar();
    });
    unawaited(c.read(authViewModelProvider.notifier).renovarSesion());
    return fin;
  }
}

/// [cuentaCaida]: la primera carga falla y no se llega a conocer el historial.
Future<_App> _iniciar({
  FormularioSolicitud formulario = _nueva,
  bool cuentaCaida = false,
}) async {
  final tel = RelojDePrueba.instalar();
  final red = _Red();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      ...appOverrides(
        prefs: prefs,
        config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
      ),
      apiTransportProvider.overrideWithValue(red),
      tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
      localNotificationsProvider.overrideWithValue(
        const SilentLocalNotifications(),
      ),
      equipoDePrueba(),
    ],
  );
  addTearDown(c.dispose);
  await c.read(authViewModelProvider.future);
  await c.read(authViewModelProvider.notifier).signIn('mgarcia', 'secreto');
  final app = _App(red, tel, c);
  if (cuentaCaida) {
    app.responder(_error500, metodo: 'GET', ruta: _cuenta, guardar: false);
  }
  app.abrir(formulario);
  final carga = c.read(vacacionesViewModelProvider.future);
  await (cuentaCaida
      ? expectLater(carga, throwsA(isA<ApiException>()))
      : carga);
  return app;
}

/// La app con la hoja de anular abierta sobre la solicitud más reciente.
class _Anulacion {
  _Anulacion(this.app, this.solicitud);
  final _App app;
  final SolicitudVacaciones solicitud;

  static Future<_Anulacion> iniciar() async {
    final app = await _iniciar();
    final datos = await app.c.read(vacacionesViewModelProvider.future);
    final a = _Anulacion(app, datos.solicitudes.first);
    app.c.listen(anulacionSolicitudViewModelProvider(a.solicitud), (_, _) {});
    return a;
  }

  String get ruta => '$_historial/${solicitud.id}/anular';
  int get envios => app.red.veces('POST', ruta);
  int get consultas => app.red.veces('GET', _historial);
  EnvioSolicitud get estado =>
      app.c.read(anulacionSolicitudViewModelProvider(solicitud));
  AnulacionSolicitudViewModel get vm =>
      app.c.read(anulacionSolicitudViewModelProvider(solicitud).notifier);
  SinConfirmar? get sinConfirmar => (estado as PorConfirmar).motivo;

  void responder(ApiResponse r, {bool guardar = true}) =>
      app.responder(r, ruta: ruta, guardar: guardar);

  void historial(ApiResponse r) =>
      app.responder(r, metodo: 'GET', ruta: _historial, guardar: false);

  /// El historial, con [cambiar] aplicado a la solicitud.
  void alterarHistorial(void Function(List<dynamic> lista) cambiar) =>
      app.red.backend.interceptarSiguiente('GET', _historial, (procesar) {
        final lista = jsonDecode(procesar().body) as List<dynamic>;
        cambiar(lista);
        return ApiResponse(200, jsonEncode(lista));
      });

  Future<void> permisos(List<PermisoVacaciones> permisos) {
    app.red.backend.auth.cambiarPermisos('mgarcia', [
      for (final p in permisos) p.clave,
    ]);
    return app.c.read(authViewModelProvider.notifier).renovarSesion();
  }
}

const _error500 = ApiResponse(500, '{"message":"Error interno"}');

void main() {
  group('respuestas que no dicen si se guardó', () {
    for (final (nombre, respuesta) in const [
      ('500', _error500),
      ('408', ApiResponse(408, '')),
      ('201 que no es JSON', ApiResponse(201, '<html>')),
      ('201 vacío', ApiResponse(201, '')),
      ('201 con otra estructura', ApiResponse(201, '{"ok":true}')),
      ('201 con una lista', ApiResponse(201, '[]')),
    ]) {
      test('$nombre: se confirma por el historial sin reenviar', () async {
        final app = await _iniciar();
        app.responder(respuesta);
        await app.vm().enviar('Viaje');
        final envio = app.estado().envio;
        expect(envio, isA<Confirmada>());
        expect((envio as Confirmada).pudoExistir, isFalse);
        expect(app.red.veces('POST', _crear), 1);
        // La pantalla también se actualiza.
        final datos = await app.c.read(vacacionesViewModelProvider.future);
        expect(datos.porId(envio.solicitud.id), isNotNull);
      });
    }

    test('500 sin guardar: queda por confirmar y se puede reenviar', () async {
      final app = await _iniciar();
      app.responder(_error500, guardar: false);
      final borrador = app.estado().borrador;
      await app.vm().enviar('Viaje');
      expect(
        (app.estado().envio as PorConfirmar).motivo,
        SinConfirmar.noAparece,
      );
      expect(app.estado().ocupado, isFalse);
      expect(app.estado().borrador, same(borrador));

      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<Confirmada>());
    });

    for (final estado in ['APROBADA', 'RECHAZADA']) {
      test(
        'si RRHH ya la dejó $estado al comprobar, también aparece',
        () async {
          final app = await _iniciar();
          app.red.backend.interceptarSiguiente('POST', _crear, (procesar) {
            final creada = jsonDecode(procesar().body) as Map<String, dynamic>;
            app.red.backend.resolverSolicitud(creada['id'] as int, estado);
            return _error500;
          });
          await app.vm().enviar('Viaje');
          final envio = app.estado().envio;
          expect(envio, isA<Confirmada>());
          expect((envio as Confirmada).solicitud.estado.codigo, estado);
          expect(envio.pudoExistir, isTrue, reason: 'ya no está en PENDIENTE');
        },
      );
    }

    test('reprogramar con 500 se confirma por el vínculo', () async {
      final repo = (await _iniciar()).c.read(vacacionesRepositoryProvider);
      final original = (await repo.obtenerSolicitudes()).first;
      final f = (modo: ModoSolicitud.reprogramar, original: original);
      final app = await _iniciar(formulario: f);
      app.vm(f).elegirRango(DateTime(2027, 2, 1), DateTime(2027, 2, 2));
      app.responder(_error500, ruta: '$_historial/${original.id}/reprogramar');
      await app.vm(f).enviar('Cambio de fechas');
      final envio = app.estado(f).envio as Confirmada;
      expect(envio.solicitud.reprogramadaDesdeId, original.id);
    });

    test('editar quitando el motivo con 408 se confirma', () async {
      final repo = (await _iniciar()).c.read(vacacionesRepositoryProvider);
      final original = (await repo.obtenerSolicitudes()).first;
      final f = (modo: ModoSolicitud.editar, original: original);
      final app = await _iniciar(formulario: f);
      app.responder(
        const ApiResponse(408, ''),
        metodo: 'PATCH',
        ruta: '$_historial/${original.id}',
      );
      await app.vm(f).enviar('');
      final envio = app.estado(f).envio as Confirmada;
      expect(envio.solicitud.motivoSolicitud, isNull);
      expect(envio.pudoExistir, isFalse);
    });

    test('un 4xx sigue siendo un rechazo con su mensaje', () async {
      final app = await _iniciar();
      for (final status in [400, 403, 404, 409]) {
        app.responder(
          ApiResponse(status, '{"message":"Motivo $status"}'),
          guardar: false,
        );
        await app.vm().enviar('Viaje');
        expect(
          (app.estado().envio as EnvioRechazado).mensaje,
          'Motivo $status',
        );
        // Solo un 404 o un 409 recargan la pantalla.
        await pumpEventQueue();
        expect(app.red.veces('GET', _historial), switch (status) {
          404 => 2,
          409 => 3,
          _ => 1,
        });
      }
      app.responder(const ApiResponse(429, ''), guardar: false);
      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<EnvioRechazado>());
      expect(app.red.veces('GET', _historial), 3);
    });

    test('anular también lo distingue', () async {
      final app = await _iniciar();
      final repo = app.c.read(vacacionesRepositoryProvider);
      final id = (await repo.obtenerSolicitudes()).first.id;
      app.responder(_error500, ruta: '$_historial/$id/anular');
      await expectLater(
        repo.anularSolicitud(id, motivo: 'Cambio'),
        throwsA(isA<EscrituraSinConfirmar>()),
      );
      await expectLater(
        repo.anularSolicitud(id, motivo: 'Cambio'),
        throwsA(isA<ApiException>()),
      );
    });
  });

  group('comprobar', () {
    for (final (nombre, respuesta) in const [
      ('no es JSON', ApiResponse(200, '<html>')),
      ('tiene otra estructura', ApiResponse(200, '[{"id":"x"}]')),
      ('falla', _error500),
    ]) {
      test('si el historial $nombre, se puede comprobar otra vez', () async {
        final app = await _iniciar();
        app
          ..responder(_error500)
          ..responder(
            respuesta,
            metodo: 'GET',
            ruta: _historial,
            guardar: false,
          );
        await app.vm().enviar('Viaje');
        final envio = app.estado().envio as PorConfirmar;
        expect(envio.comprobando, isFalse);
        expect(envio.motivo, SinConfirmar.sinConexion);

        await app.vm().comprobar('Viaje');
        expect(app.estado().envio, isA<Confirmada>());
        expect(app.red.veces('POST', _crear), 1);
      });
    }

    test('no necesita el saldo', () async {
      final app = await _iniciar();
      app
        ..responder(_error500)
        ..responder(_error500, metodo: 'GET', ruta: _cuenta, guardar: false);
      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<Confirmada>());
    });

    test('sin haber cargado el historial antes, no se atribuye', () async {
      final app = await _iniciar(cuentaCaida: true);
      app.responder(_error500);
      await app.vm().enviar('Viaje');
      expect((app.estado().envio as Confirmada).pudoExistir, isTrue);
    });

    test('sin permiso para ver no consulta el historial', () async {
      final app = await _iniciar();
      app.red.backend.auth.cambiarPermisos('mgarcia', [
        PermisoVacaciones.crear.clave,
      ]);
      await app.c.read(authViewModelProvider.notifier).renovarSesion();
      final antes = app.red.veces('GET', _historial);
      app.responder(_error500);
      await app.vm().enviar('Viaje');
      expect(
        (app.estado().envio as PorConfirmar).motivo,
        SinConfirmar.sinHistorial,
      );
      expect(app.red.veces('GET', _historial), antes);
    });
  });

  group('reenviar con un envío por confirmar', () {
    void historial(_App app, ApiResponse r) =>
        app.responder(r, metodo: 'GET', ruta: _historial, guardar: false);
    SinConfirmar? motivo(_App app, [FormularioSolicitud f = _nueva]) =>
        (app.estado(f).envio as PorConfirmar).motivo;

    /// Formulario sobre la solicitud más reciente.
    Future<(_App, FormularioSolicitud)> sobreExistente(
      ModoSolicitud modo,
    ) async {
      final repo = (await _iniciar()).c.read(vacacionesRepositoryProvider);
      final original = (await repo.obtenerSolicitudes()).first;
      final f = (modo: modo, original: original);
      return (await _iniciar(formulario: f), f);
    }

    for (final (nombre, caido) in const [
      ('caído', _error500),
      ('ilegible', ApiResponse(200, '<html>')),
    ]) {
      test('historial $nombre: no se escribe y se puede comprobar', () async {
        final app = await _iniciar();
        app.responder(_error500);
        historial(app, caido);
        await app.vm().enviar('Viaje');
        expect(app.estado().puedeReenviar, isFalse);

        historial(app, caido);
        // Aceptar el riesgo solo vale sin permiso para ver.
        await app.vm().enviar('Viaje', sinComprobar: true);
        expect(motivo(app), SinConfirmar.sinConexion);
        expect(app.estado().ocupado, isFalse);
        expect(app.red.veces('POST', _crear), 1);

        await app.vm().comprobar('Viaje');
        expect(app.estado().envio, isA<Confirmada>());
        expect(app.red.veces('POST', _crear), 1);
      });
    }

    test('si se guardó después de comprobar, se confirma', () async {
      final app = await _iniciar();
      app.responder(_error500, guardar: false);
      await app.vm().enviar('Viaje');
      expect(motivo(app), SinConfirmar.noAparece);
      expect(app.estado().puedeReenviar, isTrue);

      // Llega tarde al servidor y la pantalla se recarga ya con ella.
      await app.c
          .read(vacacionesRepositoryProvider)
          .solicitarVacaciones(
            dias: app.estado().borrador.dias,
            motivo: 'Viaje',
          );
      app.c.invalidate(vacacionesViewModelProvider);
      await app.c.read(vacacionesViewModelProvider.future);
      final escrituras = app.red.veces('POST', _crear);
      final consultas = app.red.veces('GET', _historial);

      final primero = app.vm().enviar('Viaje');
      final segundo = app.vm().enviar('Viaje');
      await Future.wait([primero, segundo]);
      final envio = app.estado().envio as Confirmada;
      expect(envio.pudoExistir, isFalse);
      expect(envio.cambiosSinEnviar, isFalse);
      expect(app.red.veces('POST', _crear), escrituras);
      expect(app.red.veces('GET', _historial), consultas + 1);
    });

    test('un doble toque con el historial sin ella escribe una vez', () async {
      final app = await _iniciar();
      app.responder(_error500, guardar: false);
      await app.vm().enviar('Viaje');
      await Future.wait([app.vm().enviar('Viaje'), app.vm().enviar('Viaje')]);
      expect(app.estado().envio, isA<Confirmada>());
      expect(app.red.veces('POST', _crear), 2);
    });

    test('si el reenvío se rechaza, la anterior se sigue buscando', () async {
      final app = await _iniciar();
      app.responder(_error500, guardar: false);
      await app.vm().enviar('Viaje');
      // La primera aparece entre la consulta y la segunda escritura.
      app.red.backend.interceptarSiguiente('GET', _historial, (procesar) async {
        final antes = procesar();
        await app.c
            .read(vacacionesRepositoryProvider)
            .solicitarVacaciones(
              dias: app.estado().borrador.dias,
              motivo: 'Viaje',
            );
        return antes;
      });
      // El servidor la rechaza por solapada: la anterior sigue pendiente de
      // comprobar.
      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<EnvioRechazado>());
      await app.c.read(vacacionesViewModelProvider.future);
      final escrituras = app.red.veces('POST', _crear);
      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<Confirmada>());
      expect(app.red.veces('POST', _crear), escrituras);
    });

    test('con el borrador cambiado, no se da por enviado', () async {
      for (final reenviar in [true, false]) {
        final app = await _iniciar();
        app.responder(_error500);
        historial(app, _error500);
        await app.vm().enviar('Viaje');
        app.vm().elegirRango(DateTime(2027, 3, 1), DateTime(2027, 3, 2));
        await (reenviar
            ? app.vm().enviar('Viaje')
            : app.vm().comprobar('Viaje'));
        final envio = app.estado().envio as Confirmada;
        expect(envio.cambiosSinEnviar, isTrue);
        expect(envio.solicitud.fechaDesde, isNot(DateTime(2027, 3, 1)));
        expect(app.red.veces('POST', _crear), 1);
      }
    });

    test('con el borrador cambiado y la anterior ausente, se envía', () async {
      final app = await _iniciar();
      app.responder(_error500, guardar: false);
      await app.vm().enviar('Viaje');
      app.vm().elegirRango(DateTime(2027, 3, 1), DateTime(2027, 3, 2));
      await app.vm().enviar('Viaje');
      final envio = app.estado().envio as Confirmada;
      expect(envio.solicitud.fechaDesde, DateTime(2027, 3, 1));
      expect(envio.cambiosSinEnviar, isFalse);
    });

    test('editar con el historial caído no repite la escritura', () async {
      final (app, f) = await sobreExistente(ModoSolicitud.editar);
      final ruta = '$_historial/${f.original!.id}';
      app.responder(_error500, metodo: 'PATCH', ruta: ruta);
      historial(app, _error500);
      await app.vm(f).enviar('Otro motivo');
      historial(app, _error500);
      await app.vm(f).enviar('Otro motivo');
      expect(motivo(app, f), SinConfirmar.sinConexion);
      expect(app.red.veces('PATCH', ruta), 1);

      await app.vm(f).enviar('Otro motivo');
      expect(app.estado(f).envio, isA<Confirmada>());
      expect(app.red.veces('PATCH', ruta), 1);
    });

    test('editar otra vez tras guardarse la anterior envía lo nuevo', () async {
      final (app, f) = await sobreExistente(ModoSolicitud.editar);
      final ruta = '$_historial/${f.original!.id}';
      app.responder(_error500, metodo: 'PATCH', ruta: ruta);
      historial(app, _error500);
      await app.vm(f).enviar('Primer motivo');
      await app.vm(f).enviar('Segundo motivo');
      final envio = app.estado(f).envio as Confirmada;
      expect(envio.solicitud.motivoSolicitud, 'Segundo motivo');
      expect(envio.cambiosSinEnviar, isFalse);
      expect(app.red.veces('PATCH', ruta), 2);
    });

    test('reprogramar con el historial caído no repite', () async {
      final (app, f) = await sobreExistente(ModoSolicitud.reprogramar);
      final ruta = '$_historial/${f.original!.id}/reprogramar';
      app.vm(f).elegirRango(DateTime(2027, 2, 1), DateTime(2027, 2, 2));
      app.responder(_error500, ruta: ruta);
      historial(app, _error500);
      await app.vm(f).enviar('Cambio de fechas');
      await app.vm(f).enviar('Cambio de fechas');
      expect(app.estado(f).envio, isA<Confirmada>());
      expect(app.red.veces('POST', ruta), 1);
    });

    for (final con403 in [true, false]) {
      test('sin poder ver el historial (403: $con403), solo se reenvía si la '
          'persona lo acepta', () async {
        final app = await _iniciar();
        const prohibido = ApiResponse(403, '{"message":"Sin permiso"}');
        if (!con403) {
          app.red.backend.auth.cambiarPermisos('mgarcia', [
            PermisoVacaciones.crear.clave,
          ]);
          await app.c.read(authViewModelProvider.notifier).renovarSesion();
        }
        app.responder(_error500, guardar: false);
        if (con403) historial(app, prohibido);
        await app.vm().enviar('Viaje');
        expect(motivo(app), SinConfirmar.sinHistorial);
        expect(app.estado().puedeReenviar, isTrue);
        expect(app.estado().reenvioSinComprobar, isTrue);

        if (con403) historial(app, prohibido);
        await app.vm().enviar('Viaje');
        expect(motivo(app), SinConfirmar.sinHistorial);
        expect(app.red.veces('POST', _crear), 1);

        if (con403) historial(app, prohibido);
        await app.vm().enviar('Viaje', sinComprobar: true);
        expect(app.estado().envio, isA<Confirmada>());
        expect(app.red.veces('POST', _crear), 2);
      });
    }

    test('con otra sesión se descarta sin escribir', () async {
      final app = await _iniciar();
      app.responder(_error500);
      historial(app, _error500);
      await app.vm().enviar('Viaje');
      await app.c
          .read(sessionTokenProvider.notifier)
          .iniciar(app.red.backend.auth.iniciarPrueba(username: 'jperez'));
      await app.c.read(vacacionesViewModelProvider.future);
      final antes = app.red.veces('GET', _historial);
      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<SinEnviar>());
      expect(app.red.veces('GET', _historial), antes);
      expect(app.red.veces('POST', _crear), 1);
    });
  });

  group('un 2xx que no corresponde a lo pedido no confirma', () {
    Future<void> comprobarRespuesta(
      Map<String, Object?> cambios, {
      required String accion,
    }) async {
      final app = await _iniciar();
      final repo = app.c.read(vacacionesRepositoryProvider);
      final id = (await repo.obtenerSolicitudes()).first.id;
      final dias = diasDelRango(DateTime(2027, 2, 1), DateTime(2027, 2, 2));
      final (metodo, ruta, escribir) = switch (accion) {
        'crear' => (
          'POST',
          _crear,
          () => repo.solicitarVacaciones(dias: dias, motivo: 'Viaje'),
        ),
        'editar' => (
          'PATCH',
          '$_historial/$id',
          () => repo.editarSolicitud(id, dias: dias, motivo: 'Viaje'),
        ),
        'anular' => (
          'POST',
          '$_historial/$id/anular',
          () => repo.anularSolicitud(id, motivo: 'Viaje'),
        ),
        _ => (
          'POST',
          '$_historial/$id/reprogramar',
          () => repo.reprogramarSolicitud(id, dias: dias, motivo: 'Viaje'),
        ),
      };
      app.red.backend.interceptarSiguiente(metodo, ruta, (procesar) {
        final cuerpo = jsonDecode(procesar().body) as Map<String, dynamic>;
        return ApiResponse(
          200,
          jsonEncode({
            ...cuerpo,
            for (final c in cambios.entries)
              c.key: c.value == 'ORIGINAL' ? id : c.value,
          }),
        );
      });
      await expectLater(escribir(), throwsA(isA<EscrituraSinConfirmar>()));
    }

    for (final accion in ['crear', 'editar', 'anular', 'reprogramar']) {
      for (final (nombre, cambios) in <(String, Map<String, Object?>)>[
        ('sin estado', {'estado': null}),
        ('estado desconocido', {'estado': 'EN_TRAMITE'}),
        ('sin días', {'dias': null}),
        ('días vacíos', {'dias': <Object>[]}),
        if (accion == 'editar' || accion == 'anular')
          ('otro ID', {'id': 99999}),
        if (accion == 'reprogramar') ...[
          ('otro vínculo', {'reprogramadaDesdeId': 99999}),
          ('sin vínculo', {'reprogramadaDesdeId': null}),
          ('el ID de la original', {'id': 'ORIGINAL'}),
        ],
      ]) {
        test(
          '$accion: $nombre',
          () => comprobarRespuesta(cambios, accion: accion),
        );
      }
    }

    test('unos días distintos de los enviados sí confirman', () async {
      final app = await _iniciar();
      app.red.backend.interceptarSiguiente('POST', _crear, (procesar) {
        final cuerpo = jsonDecode(procesar().body) as Map<String, dynamic>;
        (cuerpo['dias'] as List<dynamic>).removeLast();
        return ApiResponse(201, jsonEncode(cuerpo));
      });
      expect(app.estado().borrador.dias, hasLength(2));
      await app.vm().enviar('Viaje');
      final envio = app.estado().envio as Confirmada;
      expect(envio.solicitud.dias, hasLength(1));
    });
  });

  group('estado desconocido en el historial', () {
    test('al crear se encuentra, sin afirmar que está PENDIENTE', () async {
      final app = await _iniciar();
      app.responder(_error500);
      app.red.backend.interceptarSiguiente('GET', _historial, (procesar) {
        final lista = jsonDecode(procesar().body) as List<dynamic>;
        (lista.first as Map<String, dynamic>)['estado'] = 'EN_TRAMITE';
        return ApiResponse(200, jsonEncode(lista));
      });
      await app.vm().enviar('Viaje');
      final envio = app.estado().envio as Confirmada;
      expect(envio.solicitud.estado, EstadoSolicitud.desconocido);
      expect(envio.pudoExistir, isTrue);
    });

    test('al anular no se dice que sigue sin cambios', () async {
      final a = await _Anulacion.iniciar();
      a
        ..responder(_error500)
        ..alterarHistorial((lista) {
          for (final s in lista.cast<Map<String, dynamic>>()) {
            if (s['id'] == a.solicitud.id) s['estado'] = 'EN_TRAMITE';
          }
        });
      await a.vm.anular('Cambio de planes');
      expect(a.sinConfirmar, SinConfirmar.sinConexion);
      await a.vm.comprobar();
      expect(a.estado, isA<Confirmada>());
      expect(a.envios, 1);
    });
  });

  test('las consultas ilegibles dan un error de la app', () async {
    final app = await _iniciar();
    final repo = app.c.read(vacacionesRepositoryProvider);
    for (final cuerpo in ['<html>', '', '{"saldo":{}}', '[1]']) {
      for (final ruta in [_cuenta, _historial]) {
        app.responder(
          ApiResponse(200, cuerpo),
          metodo: 'GET',
          ruta: ruta,
          guardar: false,
        );
      }
      await expectLater(
        repo.obtenerCuenta(),
        throwsA(isA<RespuestaIlegible>()),
      );
      await expectLater(
        repo.obtenerSolicitudes(),
        throwsA(isA<RespuestaIlegible>()),
      );
    }
  });

  group('renovación de la sesión en curso', () {
    test('espera, conserva el borrador y envía una sola vez', () async {
      final app = await _iniciar();
      app.vm().elegirJornada(JornadaVacacion.completa);
      final borrador = app.estado().borrador;
      final fin = app.renovar();
      final primero = app.vm().enviar('Viaje');
      final segundo = app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<Enviando>());
      await pumpEventQueue();
      expect(app.red.veces('POST', _crear), 0);
      fin.complete();
      await Future.wait([primero, segundo]);
      expect(app.estado().envio, isA<Confirmada>());
      expect(app.estado().borrador, same(borrador));
      expect(app.red.veces('POST', _crear), 1);
    });

    test('si revoca el permiso, no se envía nada', () async {
      final app = await _iniciar();
      final fin = app.renovar();
      final envio = app.vm().enviar('Viaje');
      app.red.backend.auth.cambiarPermisos('mgarcia', [
        PermisoVacaciones.ver.clave,
      ]);
      fin.complete();
      await envio;
      expect(app.red.veces('POST', _crear), 0);
      expect(app.estado().envio, isA<SinEnviar>());
      expect(
        app.c.read(contextoSolicitudProvider(_nueva)).bloqueo,
        BloqueoSolicitud.sinPermiso,
      );
    });

    test('si pasa la medianoche, se revalidan las fechas', () async {
      final app = await _iniciar();
      final inicio = app.estado().borrador.inicio;
      final fin = app.renovar();
      final envio = app.vm().enviar('Viaje');
      app.tel.avanzar(const Duration(hours: 14));
      app.red.backend.reloj.avanzar(const Duration(hours: 14));
      fin.complete();
      await envio;
      expect(app.red.veces('POST', _crear), 0);
      expect(app.estado().envio, isA<SinEnviar>());
      expect(app.estado().borrador.inicio, inicio);
      expect(
        app.c.read(contextoSolicitudProvider(_nueva)).bloqueo,
        BloqueoSolicitud.fechaPasada,
      );
    });

    test('si la sesión termina mientras espera, no se envía', () async {
      final app = await _iniciar();
      final fin = app.renovar();
      final envio = app.vm().enviar('Viaje');
      await app.c.read(authViewModelProvider.notifier).signOut();
      await envio;
      fin.complete();
      await pumpEventQueue();
      expect(app.red.veces('POST', _crear), 0);
      expect(app.estado().envio, isA<SinEnviar>());
    });

    test(
      'bloqueado al reenviar, el envío anterior sigue por confirmar',
      () async {
        final app = await _iniciar();
        app.responder(_error500, guardar: false);
        await app.vm().enviar('Viaje');
        app.tel.avanzar(const Duration(hours: 14));
        app.red.backend.reloj.avanzar(const Duration(hours: 14));
        await app.vm().enviar('Viaje');
        expect(app.estado().envio, isA<PorConfirmar>());
        expect(app.red.veces('POST', _crear), 1);
      },
    );
  });

  group('cambio de sesión durante el envío', () {
    for (final (nombre, seCorta) in [
      ('responde tarde', false),
      ('se corta', true),
    ]) {
      test('si $nombre, se descarta sin mirar la otra cuenta', () async {
        final app = await _iniciar();
        final respuesta = Completer<void>();
        app.red.backend.interceptarSiguiente('POST', _crear, (procesar) async {
          final r = procesar();
          await respuesta.future;
          if (seCorta) throw TimeoutException('');
          return r;
        });
        final envio = app.vm().enviar('Viaje');
        await pumpEventQueue();
        // Entra otra cuenta en el mismo teléfono.
        await app.c
            .read(sessionTokenProvider.notifier)
            .iniciar(app.red.backend.auth.iniciarPrueba(username: 'jperez'));
        await app.c.read(vacacionesViewModelProvider.future);
        final antes = app.red.veces('GET', _historial);
        respuesta.complete();
        await envio;
        expect(app.estado().envio, isA<SinEnviar>());
        expect(app.red.veces('GET', _historial), antes);
      });
    }
  });

  group('máximo de fechas', () {
    List<DiaSolicitud> dias(int n) => [
      for (var i = 0; i < n; i++)
        DiaSolicitud(
          fecha: DateTime(2027, 1, 1 + i),
          jornada: JornadaVacacion.manana,
        ),
    ];

    test('entre 1 y 366, sin repetir', () {
      expect(validarFechas(const []), ErrorFechas.ninguna);
      for (final n in [1, 365, 366]) {
        expect(validarFechas(dias(n)), isNull);
      }
      expect(validarFechas(dias(367)), ErrorFechas.demasiadas);
      expect(validarFechas([...dias(2), ...dias(1)]), ErrorFechas.repetidas);
    });

    test('se avisa antes de enviar y no se envía', () async {
      final app = await _iniciar();
      // 366 y 367 días hábiles desde el lunes 4 de enero de 2027.
      final inicio = DateTime(2027, 1, 4);
      final fin366 = DateTime(2028, 5, 29);
      app.vm().elegirRango(inicio, fin366.add(const Duration(days: 1)));
      expect(app.estado().borrador.dias, hasLength(367));
      expect(
        app.c.read(contextoSolicitudProvider(_nueva)).bloqueo,
        BloqueoSolicitud.demasiadasFechas,
      );
      await app.vm().enviar('Viaje');
      expect(app.red.veces('POST', _crear), 0);
      expect(app.estado().envio, isA<SinEnviar>());

      app.vm().elegirRango(inicio, fin366);
      expect(app.estado().borrador.dias, hasLength(366));
      await app.vm().enviar('Viaje');
      expect(app.estado().envio, isA<Confirmada>());
    });

    for (final modo in [ModoSolicitud.editar, ModoSolicitud.reprogramar]) {
      test('también al ${modo.name} conservando los días', () async {
        final base =
            (await (await _iniciar()).c
                    .read(vacacionesRepositoryProvider)
                    .obtenerSolicitudes())
                .first;
        for (final (d, bloqueo) in [
          (dias(366), null),
          (dias(367), BloqueoSolicitud.demasiadasFechas),
          ([...dias(1), ...dias(1)], BloqueoSolicitud.fechasRepetidas),
        ]) {
          final original = SolicitudVacaciones(
            id: base.id,
            cuentaId: base.cuentaId,
            empleadoId: base.empleadoId,
            empleadoNombre: base.empleadoNombre,
            tipoVacacionId: base.tipoVacacionId,
            tipoVacacionCodigo: base.tipoVacacionCodigo,
            tipoVacacionNombre: base.tipoVacacionNombre,
            descuentaSaldo: true,
            origen: base.origen,
            estado: base.estado,
            cantidadDias: totalDias(d),
            fechaDesde: d.first.fecha,
            fechaHasta: d.last.fecha,
            fechaCreacion: base.fechaCreacion,
            dias: d,
          );
          final f = (modo: modo, original: original);
          final app = await _iniciar(formulario: f);
          expect(app.c.read(contextoSolicitudProvider(f)).bloqueo, bloqueo);
        }
      });
    }
  });

  group('anular', () {
    test('respuesta normal: anulada sin consultar para comprobar', () async {
      final a = await _Anulacion.iniciar();
      await a.vm.anular('Cambio de planes');
      final envio = a.estado as Confirmada;
      expect(envio.solicitud.estado, EstadoSolicitud.anulada);
      expect(a.envios, 1);
      final datos = await a.app.c.read(vacacionesViewModelProvider.future);
      expect(datos.porId(a.solicitud.id)!.estado, EstadoSolicitud.anulada);
    });

    for (final (nombre, respuesta) in const [
      ('500', _error500),
      ('408', ApiResponse(408, '')),
      ('201 ilegible', ApiResponse(201, '<html>')),
      ('red caída', null),
    ]) {
      test('$nombre tras guardarla: la confirma el historial', () async {
        final a = await _Anulacion.iniciar();
        a.app.red.backend.interceptarSiguiente('POST', a.ruta, (procesar) {
          expect(procesar().isSuccess, isTrue);
          return respuesta ?? (throw TimeoutException(''));
        });
        await a.vm.anular('Cambio de planes');
        expect(a.estado, isA<Confirmada>());
        expect(a.envios, 1);
        // La pantalla también se actualiza.
        final datos = await a.app.c.read(vacacionesViewModelProvider.future);
        expect(datos.porId(a.solicitud.id)!.estado, EstadoSolicitud.anulada);
      });
    }

    for (final estado in ['PENDIENTE', 'EN_TRAMITE']) {
      test('un 201 que dice $estado no es un éxito', () async {
        final a = await _Anulacion.iniciar();
        a.app.red.backend.interceptarSiguiente('POST', a.ruta, (procesar) {
          final cuerpo = jsonDecode(procesar().body) as Map<String, dynamic>;
          return ApiResponse(201, jsonEncode({...cuerpo, 'estado': estado}));
        });
        final antes = a.consultas;
        await a.vm.anular('Cambio de planes');
        // Se confirmó por el historial, no por esa respuesta.
        expect(a.consultas, greaterThan(antes));
        expect(
          (a.estado as Confirmada).solicitud.estado,
          EstadoSolicitud.anulada,
        );
      });
    }

    test('no guardada: no se anuncia y se puede volver a anular', () async {
      final a = await _Anulacion.iniciar();
      a.responder(_error500, guardar: false);
      await a.vm.anular('Cambio de planes');
      expect(a.sinConfirmar, SinConfirmar.sinCambios);
      expect(a.estado.ocupado, isFalse);
      expect(a.envios, 1);

      await a.vm.anular('Cambio de planes');
      expect(a.estado, isA<Confirmada>());
      expect(a.envios, 2);
    });

    test('si se guardó después de comprobar, no se reenvía', () async {
      final a = await _Anulacion.iniciar();
      a.responder(_error500, guardar: false);
      await a.vm.anular('Cambio de planes');
      await a.app.c
          .read(vacacionesRepositoryProvider)
          .anularSolicitud(a.solicitud.id, motivo: 'Cambio de planes');
      final antes = a.envios;
      await a.vm.anular('Cambio de planes');
      expect(a.estado, isA<Confirmada>());
      expect(a.envios, antes);
    });

    test('si el historial la muestra rechazada, no se reenvía', () async {
      final a = await _Anulacion.iniciar();
      a.responder(_error500, guardar: false);
      a.app.red.backend.resolverSolicitud(a.solicitud.id, 'RECHAZADA');
      await a.vm.anular('Cambio de planes');
      expect(a.sinConfirmar, SinConfirmar.sinCambios);
      await a.vm.anular('Cambio de planes');
      expect(a.estado, isA<EnvioRechazado>());
      expect(a.envios, 1);
    });

    test('ausente del historial: sigue por confirmar y no reenvía', () async {
      final a = await _Anulacion.iniciar();
      void quitar(List<dynamic> lista) =>
          lista.removeWhere((s) => (s as Map)['id'] == a.solicitud.id);
      a
        ..responder(_error500)
        ..alterarHistorial(quitar);
      await a.vm.anular('Cambio de planes');
      expect(a.sinConfirmar, SinConfirmar.noAparece);

      a.alterarHistorial(quitar);
      await a.vm.anular('Cambio de planes');
      expect(a.sinConfirmar, SinConfirmar.noAparece);
      expect(a.envios, 1);

      await a.vm.comprobar();
      expect(a.estado, isA<Confirmada>());
    });

    for (final (nombre, respuesta) in const [
      ('caído', _error500),
      ('ilegible', ApiResponse(200, '<html>')),
    ]) {
      test('historial $nombre: se puede comprobar de nuevo', () async {
        final a = await _Anulacion.iniciar();
        a
          ..responder(_error500)
          ..historial(respuesta);
        await a.vm.anular('Cambio de planes');
        expect(a.sinConfirmar, SinConfirmar.sinConexion);
        expect(a.estado.ocupado, isFalse);

        await a.vm.comprobar();
        expect(a.estado, isA<Confirmada>());
        expect(a.envios, 1);
      });
    }

    test('sin permiso para ver: por confirmar, sin consultar', () async {
      final a = await _Anulacion.iniciar();
      await a.permisos([PermisoVacaciones.anular]);
      final antes = a.consultas;
      a.responder(_error500);
      await a.vm.anular('Cambio de planes');
      expect(a.sinConfirmar, SinConfirmar.sinHistorial);
      expect(a.consultas, antes);

      // Si se lo devuelven, puede comprobarlo.
      await a.permisos(PermisoVacaciones.values);
      await a.vm.comprobar();
      expect(a.estado, isA<Confirmada>());
      expect(a.envios, 1);
    });

    test('un 4xx muestra el mensaje de ManPower', () async {
      final a = await _Anulacion.iniciar();
      final antes = a.consultas;
      for (final status in [400, 403, 404, 409]) {
        a.responder(
          ApiResponse(status, '{"message":"Motivo $status"}'),
          guardar: false,
        );
        await a.vm.anular('Cambio de planes');
        expect((a.estado as EnvioRechazado).mensaje, 'Motivo $status');
        if (status < 404) expect(a.consultas, antes);
      }
    });

    test('409 porque RRHH ya la resolvió: la pantalla se actualiza', () async {
      final a = await _Anulacion.iniciar();
      a.app.red.backend.resolverSolicitud(a.solicitud.id, 'RECHAZADA');
      a.responder(
        const ApiResponse(409, '{"message":"Ya fue resuelta"}'),
        guardar: false,
      );
      await a.vm.anular('Cambio de planes');
      expect((a.estado as EnvioRechazado).mensaje, 'Ya fue resuelta');
      final datos = await a.app.c.read(vacacionesViewModelProvider.future);
      expect(datos.porId(a.solicitud.id)!.estado, EstadoSolicitud.rechazada);
    });

    test('espera la renovación y un doble toque envía una vez', () async {
      final a = await _Anulacion.iniciar();
      final fin = a.app.renovar();
      final primero = a.vm.anular('Cambio de planes');
      final segundo = a.vm.anular('Cambio de planes');
      expect(a.estado, isA<Enviando>());
      await pumpEventQueue();
      expect(a.envios, 0);
      fin.complete();
      await Future.wait([primero, segundo]);
      expect(a.estado, isA<Confirmada>());
      expect(a.envios, 1);
    });

    test('si la renovación revoca el permiso, no se envía', () async {
      final a = await _Anulacion.iniciar();
      final fin = a.app.renovar();
      final envio = a.vm.anular('Cambio de planes');
      a.app.red.backend.auth.cambiarPermisos('mgarcia', [
        PermisoVacaciones.ver.clave,
      ]);
      fin.complete();
      await envio;
      expect(a.estado, isA<EnvioRechazado>());
      expect(a.envios, 0);
    });

    test('si la sesión termina durante la espera, no se envía', () async {
      final a = await _Anulacion.iniciar();
      final fin = a.app.renovar();
      final envio = a.vm.anular('Cambio de planes');
      await a.app.c.read(authViewModelProvider.notifier).signOut();
      await envio;
      fin.complete();
      await pumpEventQueue();
      expect(a.envios, 0);
      expect(a.estado, isA<SinEnviar>());
    });

    for (final seCorta in [false, true]) {
      test('otra cuenta durante el envío (se corta: $seCorta): se descarta '
          'sin consultar', () async {
        final a = await _Anulacion.iniciar();
        final respuesta = Completer<void>();
        a.app.red.backend.interceptarSiguiente('POST', a.ruta, (
          procesar,
        ) async {
          final r = procesar();
          await respuesta.future;
          if (seCorta) throw TimeoutException('');
          return r;
        });
        final envio = a.vm.anular('Cambio de planes');
        await pumpEventQueue();
        await a.app.c
            .read(sessionTokenProvider.notifier)
            .iniciar(a.app.red.backend.auth.iniciarPrueba(username: 'jperez'));
        await a.app.c.read(vacacionesViewModelProvider.future);
        final antes = a.consultas;
        respuesta.complete();
        await envio;
        expect(a.estado, isA<SinEnviar>());
        expect(a.consultas, antes);
      });
    }

    test('otra cuenta con la anulación por confirmar: se descarta', () async {
      final a = await _Anulacion.iniciar();
      a
        ..responder(_error500)
        ..historial(_error500);
      await a.vm.anular('Cambio de planes');
      await a.app.c
          .read(sessionTokenProvider.notifier)
          .iniciar(a.app.red.backend.auth.iniciarPrueba(username: 'jperez'));
      await a.app.c.read(vacacionesViewModelProvider.future);
      final antes = a.consultas;
      await a.vm.comprobar();
      expect(a.estado, isA<SinEnviar>());
      expect(a.consultas, antes);
    });
  });
}
