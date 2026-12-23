import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/intento_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/envio_marcacion_view_model.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_state.dart';
import 'package:man_power_app/features/marcacion_movil/presentation/marcacion_view_model.dart';

import '../../../support/fake_device_services.dart';
import '../../../support/reloj_negocio.dart';
import '../dobles.dart';
import 'harness.dart';

/// Contenedor con la pantalla abierta (ver [_Pantalla.cerrar]).
class _Pantalla {
  _Pantalla(this.contenedor, this.repo, this.equipo, this.historial);

  final ProviderContainer contenedor;
  final RepositorioDoble repo;
  final FakeDeviceServices equipo;
  final Registros historial;
  late ProviderSubscription<MarcacionState> suscripcion;

  MarcacionState get estado => suscripcion.read();
  MarcacionViewModel get vm =>
      contenedor.read(marcacionViewModelProvider.notifier);
  EnvioMarcacion get envio => contenedor.read(envioMarcacionViewModelProvider);
  int veces(String llamada) => repo.llamadas.where((l) => l == llamada).length;

  /// La hoja está a la vista: como ella, avisa de cada resultado que pinta.
  bool aLaVista = true;

  Future<void> abrir() async {
    aLaVista = true;
    void pintar(MarcacionState s) {
      if (aLaVista) vm.alMostrarEnvio(s.envio);
    }

    suscripcion = contenedor.listen(
      marcacionViewModelProvider,
      (_, s) => Future.microtask(() => pintar(s)),
    );
    await pumpEventQueue();
    pintar(estado);
  }

  Future<void> cerrar() async {
    suscripcion.close();
    await pumpEventQueue();
  }

  Future<void> marcar() async {
    await vm.marcar();
    await pumpEventQueue();
  }

  Future<void> otraSesion() async {
    await contenedor.read(sessionTokenProvider.notifier).iniciar('otra');
    await pumpEventQueue();
  }
}

Future<_Pantalla> _crear({
  RepositorioDoble? repo,
  FakeDeviceServices? equipo,
}) async {
  final r = repo ?? RepositorioDoble();
  final e = equipo ?? FakeDeviceServices();
  final h = Registros();
  final contenedor = ProviderContainer(
    retry: (_, _) => null,
    overrides: [
      ...await overridesMarcacion(repositorio: r, equipo: e, historial: h),
      tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
    ],
  );
  addTearDown(contenedor.dispose);
  final pantalla = _Pantalla(contenedor, r, e, h);
  await contenedor.read(sessionTokenProvider.notifier).iniciar('token');
  await pantalla.abrir();
  return pantalla;
}

/// Repositorio cuyo contexto o envío se pueden retener.
class _Lento extends RepositorioDoble {
  Completer<void>? esperaContexto;
  Completer<void>? esperaEnvio;

  @override
  Future<ContextoMarcacion> obtenerContexto() async {
    await esperaContexto?.future;
    return super.obtenerContexto();
  }

  @override
  Future<ResultadoMarcacion> registrar(SolicitudMarcacion solicitud) async {
    await esperaEnvio?.future;
    return super.registrar(solicitud);
  }
}

void main() {
  test('abre con contexto, posición y botón activo', () async {
    final p = await _crear();
    expect(p.estado.ubicacion, isA<UbicacionLista>());
    expect(p.estado.puedeMarcar, isTrue);
    expect(p.equipo.escuchas, 1);
  });

  test('sin permiso se explica antes: ni diálogo ni GPS solos', () async {
    final equipo = FakeDeviceServices()
      ..bloqueo = CausaUbicacion.permisoDenegado;
    final p = await _crear(equipo: equipo);
    expect(p.estado.ubicacion, isA<PermisoPendiente>());
    p.vm.reintentar();
    await pumpEventQueue();
    expect(p.estado.ubicacion, isA<PermisoPendiente>());
    expect(equipo.dialogosPermiso, 0);
    expect(equipo.encendidos, 0);

    await p.vm.permitirUbicacion();
    await pumpEventQueue();
    expect(equipo.dialogosPermiso, 1);
    expect(p.estado.ubicacion, isA<UbicacionLista>());
  });

  test('«solo esta vez» caducado o revocado: vuelve a explicarse', () async {
    final p = await _crear();
    p.vm.alOcultar();
    p.equipo.bloqueo = CausaUbicacion.permisoDenegado;
    p.vm.alVolver();
    await pumpEventQueue();
    expect(p.estado.ubicacion, isA<PermisoPendiente>());
    expect(p.equipo.dialogosPermiso, 0);
  });

  test('tras negarlo, «Permitir» vuelve a preguntar enseguida', () async {
    final equipo = FakeDeviceServices()
      ..bloqueo = CausaUbicacion.permisoDenegado
      ..respuestaPermiso = CausaUbicacion.permisoDenegado;
    final p = await _crear(equipo: equipo);
    await p.vm.permitirUbicacion();
    expect(
      (p.estado.ubicacion as UbicacionBloqueada).causa,
      CausaUbicacion.permisoDenegado,
    );
    equipo.respuestaPermiso = null;
    await p.vm.permitirUbicacion();
    await pumpEventQueue();
    expect(equipo.dialogosPermiso, 2);
    expect(p.estado.ubicacion, isA<UbicacionLista>());
  });

  test('salir con el diálogo abierto no enciende el GPS', () async {
    final equipo = FakeDeviceServices()
      ..bloqueo = CausaUbicacion.permisoDenegado
      ..esperaPermiso = Completer<void>();
    final p = await _crear(equipo: equipo);
    final dialogo = p.vm.permitirUbicacion();
    await p.cerrar();
    equipo.esperaPermiso!.complete();
    await dialogo;
    await pumpEventQueue();
    expect(equipo.encendidos, 0);
  });

  test('el GPS se apaga con la pantalla abierta: se avisa la causa', () async {
    final p = await _crear();
    p.equipo.fallar(CausaUbicacion.gpsApagado);
    await pumpEventQueue();
    expect(
      (p.estado.ubicacion as UbicacionBloqueada).causa,
      CausaUbicacion.gpsApagado,
    );
    expect(p.equipo.escuchas, 0);
    expect(p.estado.puedeMarcar, isFalse);

    p.equipo.bloqueo = null;
    p.vm.reintentarUbicacion();
    await pumpEventQueue();
    expect(p.estado.ubicacion, isA<UbicacionLista>());
    expect(p.equipo.dialogosPermiso, 0);
  });

  test('un resultado visto no reaparece al volver a la app', () async {
    final p = await _crear();
    await p.marcar();
    expect(p.envio, isA<Registrada>());
    p.vm.alOcultar();
    p.vm.alVolver();
    await pumpEventQueue();
    expect((p.envio as SinEnviar).aviso, isNull);
    expect(p.estado.puedeMarcar, isTrue);
  });

  test(
    'un resultado que llegó con la app oculta se muestra al volver',
    () async {
      final repo = _Lento()..esperaEnvio = Completer<void>();
      final p = await _crear(repo: repo);
      final envio = p.vm.marcar();
      await pumpEventQueue();
      p.vm.alOcultar();
      repo.esperaEnvio!.complete();
      await envio;
      await pumpEventQueue();
      p.vm.alVolver();
      await pumpEventQueue();
      expect(p.estado.envio, isA<Registrada>());

      // Ya visto: la próxima vez se retira.
      p.vm.alOcultar();
      p.vm.alVolver();
      await pumpEventQueue();
      expect(p.estado.envio, isA<SinEnviar>());
    },
  );

  test(
    'un resultado que llega mientras se cierra la hoja se ve al reabrir',
    () async {
      final repo = _Lento()..esperaEnvio = Completer<void>();
      final p = await _crear(repo: repo);
      final envio = p.vm.marcar();
      await pumpEventQueue();
      // Cerrándose: el ViewModel sigue vivo, pero nadie ve lo que publica.
      p.aLaVista = false;
      repo.esperaEnvio!.complete();
      await envio;
      await pumpEventQueue();
      await p.cerrar();
      await p.abrir();
      expect(p.estado.envio, isA<Registrada>());
      await p.cerrar();
      await p.abrir();
      expect(p.estado.envio, isA<SinEnviar>());
    },
  );

  test('a medianoche se pide el contexto del día nuevo', () async {
    final reloj = RelojDePrueba.instalar(telefono: inicio);
    final p = await _crear();
    final dia = p.contenedor.read(businessDayProvider.notifier);
    final antes = p.veces('contexto');
    reloj.avanzar(const Duration(days: 1));
    dia.check();
    await pumpEventQueue();
    expect(p.veces('contexto'), antes + 1);

    // Con la app oculta no se pide nada; al volver, una sola vez.
    p.vm.alOcultar();
    reloj.avanzar(const Duration(days: 1));
    dia.check();
    await pumpEventQueue();
    expect(p.veces('contexto'), antes + 1);
    p.vm.alVolver();
    await pumpEventQueue();
    expect(p.veces('contexto'), antes + 2);
  });

  test('doble pulsación: una sola operación', () async {
    final p = await _crear();
    final primera = p.vm.marcar();
    expect(p.envio, isA<Preparando>());
    expect(p.estado.puedeMarcar, isFalse);
    final segunda = p.vm.marcar();
    await Future.wait([primera, segunda]);
    await pumpEventQueue();
    expect(p.veces('registrar'), 1);
    expect(p.envio, isA<Registrada>());
  });

  test(
    'cancelar la huella: vuelve a como estaba, sin aviso ni envío',
    () async {
      final p = await _crear();
      p.equipo.esperaBiometria = Completer<void>();
      p.equipo.biometriaDa = ResultadoBiometria.cancelada;
      final envio = p.vm.marcar();
      await pumpEventQueue();
      expect(p.envio, isA<VerificandoBiometria>());
      p.equipo.esperaBiometria!.complete();
      await envio;
      await pumpEventQueue();
      expect((p.envio as SinEnviar).aviso, isNull);
      expect(p.veces('registrar'), 0);
      expect(p.estado.puedeMarcar, isTrue);
    },
  );

  for (final (biometria, tipo) in [
    (ResultadoBiometria.noReconocida, isA<BiometriaNoVerificada>()),
    (ResultadoBiometria.noDisponible, isA<BiometriaNoDisponible>()),
    (ResultadoBiometria.ocupada, isA<BiometriaOcupada>()),
    (ResultadoBiometria.bloqueada, isA<BiometriaBloqueada>()),
  ]) {
    test('biometría ${biometria.name}: sin envío ni recarga, y se '
        'reintenta', () async {
      final p = await _crear();
      final antes = p.veces('contexto');
      p.equipo.biometriaDa = biometria;
      await p.marcar();
      expect((p.envio as EnvioFallido).error, tipo);
      expect(p.veces('desafio') + p.veces('registrar'), 0);
      expect(p.veces('contexto'), antes);
      expect(p.estado.puedeMarcar, isTrue);

      p.equipo.biometriaDa = ResultadoBiometria.verificada;
      await p.marcar();
      expect(p.envio, isA<Registrada>());
      expect(p.veces('registrar'), 1);
    });
  }

  test('cada marca pide su propia huella; abrir la hoja, no', () async {
    final p = await _crear();
    expect(p.equipo.biometrias, 0);
    p.repo.respuestas.add(resultado(EstadoMarca.valida));
    await p.marcar();
    await p.marcar();
    expect(p.veces('registrar'), 2);
    expect(p.equipo.biometrias, 2);
  });

  for (final estado in [
    EstadoMarca.valida,
    EstadoMarca.pendiente,
    EstadoMarca.rechazada,
  ]) {
    test('201 ${estado.codigo}: registrada y contexto de nuevo', () async {
      final p = await _crear(
        repo: RepositorioDoble(respuestas: [resultado(estado)]),
      );
      final antes = p.veces('contexto');
      await p.marcar();
      expect((p.envio as Registrada).resultado!.estado, estado);
      // Una antes del desafío y otra al refrescar.
      expect(p.veces('contexto'), antes + 2);
    });
  }

  group('respuesta perdida', () {
    test('sin ninguna marca nueva se permite otro intento', () async {
      final p = await _crear(
        repo: RepositorioDoble(respuestas: [const SinRespuestaConcluyente()]),
      );
      await p.marcar();
      expect((p.envio as SinEnviar).aviso, contains('volver a marcar'));
      expect(p.estado.puedeMarcar, isTrue);

      // El aviso ya se vio: no vuelve en la siguiente visita.
      await p.cerrar();
      await p.abrir();
      expect((p.envio as SinEnviar).aviso, isNull);
    });

    test('si la marca aparece, se muestra como registrada', () async {
      final repo = RepositorioDoble(
        respuestas: [const SinRespuestaConcluyente()],
      );
      repo.alEnviar = () => repo.actual = contexto(
        ultima: marca(inicio.add(const Duration(seconds: 1))),
      );
      final p = await _crear(repo: repo);
      await p.marcar();
      expect((p.envio as Registrada).recuperada, isNotNull);
    });

    test(
      'comprobación fallida: no se puede marcar, se puede comprobar',
      () async {
        final repo = RepositorioDoble(
          respuestas: [const SinRespuestaConcluyente()],
        );
        repo.alEnviar = () =>
            repo.falloContexto = const SinRespuestaConcluyente.sinRed();
        final p = await _crear(repo: repo);
        await p.marcar();
        expect(
          (p.envio as PorConfirmar).aviso,
          contains('No pudimos comprobarla'),
        );
        expect(p.estado.puedeMarcar, isFalse);
        await p.marcar();
        expect(p.veces('registrar'), 1);

        repo.falloContexto = null;
        await p.vm.comprobar();
        await pumpEventQueue();
        expect(p.envio, isA<SinEnviar>());
      },
    );

    test('incierta: sigue por confirmar', () async {
      final repo = RepositorioDoble(
        respuestas: [const SinRespuestaConcluyente()],
      );
      final p = await _crear(repo: repo);
      repo.alEnviar = () => repo.actual = contexto(
        ultima: marca(
          inicio.add(const Duration(seconds: 30)),
          fuente: FuenteMarca.biometrico,
        ),
      );
      p.historial.marcas = [
        marca(inicio.add(const Duration(seconds: 1))),
        marca(inicio.add(const Duration(seconds: 3))),
      ];
      await p.marcar();
      expect(
        (p.envio as PorConfirmar).aviso,
        contains('No pudimos confirmarla'),
      );
      expect(p.historial.consultas, 1);
    });

    test(
      'se conserva al cerrar la pantalla y se borra al cerrar sesión',
      () async {
        final repo = RepositorioDoble(
          respuestas: [const SinRespuestaConcluyente()],
        );
        repo.alEnviar = () =>
            repo.falloContexto = const SinRespuestaConcluyente.sinRed();
        final p = await _crear(repo: repo);
        await p.marcar();
        await p.cerrar();
        expect(p.envio, isA<PorConfirmar>());
        expect(p.contenedor.read(marcaPorConfirmarProvider), isTrue);
        await p.abrir();
        expect(p.estado.envio, isA<PorConfirmar>());

        await p.contenedor.read(sessionTokenProvider.notifier).cerrar();
        await pumpEventQueue();
        expect(p.envio, isA<SinEnviar>());
      },
    );
  });

  test('desafío vencido: un solo reintento', () async {
    final p = await _crear(
      repo: RepositorioDoble(
        respuestas: [const NonceUsadoOVencido(), resultado(EstadoMarca.valida)],
      ),
    );
    await p.marcar();
    expect(p.envio, isA<Registrada>());
    expect(p.veces('desafio'), 2);
  });

  test('desafío vencido dos veces: se informa', () async {
    final p = await _crear(
      repo: RepositorioDoble(
        respuestas: [const NonceUsadoOVencido(), const NonceUsadoOVencido()],
      ),
    );
    await p.marcar();
    expect((p.envio as EnvioFallido).error, isA<NonceUsadoOVencido>());
    expect(p.veces('registrar'), 2);
  });

  test('429: se informa y se actualiza el contexto', () async {
    final p = await _crear(
      repo: RepositorioDoble(respuestas: [const MarcaMuySeguida()]),
    );
    final antes = p.veces('contexto');
    await p.marcar();
    expect((p.envio as EnvioFallido).error, isA<MarcaMuySeguida>());
    expect(p.veces('contexto'), antes + 2);
  });

  test('deshabilitada al enviar: se apaga el GPS y el botón', () async {
    final repo = RepositorioDoble(respuestas: [const MarcacionDeshabilitada()]);
    repo.alEnviar = () => repo.actual = contexto(habilitada: false);
    final p = await _crear(repo: repo);
    await p.marcar();
    expect(p.envio, isA<EnvioFallido>());
    expect(p.estado.contexto!.habilitada, isFalse);
    expect(p.estado.puedeMarcar, isFalse);
    expect(p.equipo.escuchas, 0);
  });

  test('otra sesión mientras se busca la posición: se descarta', () async {
    final equipo = FakeDeviceServices()
      ..edadEnVivo = const Duration(minutes: 1)
      ..esperaPosicion = Completer<void>();
    final p = await _crear(equipo: equipo);
    final envio = p.vm.marcar();
    await pumpEventQueue();
    expect(equipo.posicionesPedidas, 1);
    await p.otraSesion();
    equipo.esperaPosicion!.complete();
    await envio;
    await pumpEventQueue();
    expect(p.envio, isA<SinEnviar>());
    expect(p.veces('registrar'), 0);
  });

  test('otra sesión durante la firma: no se envía', () async {
    final equipo = FakeDeviceServices()..esperaFirma = Completer<void>();
    final p = await _crear(equipo: equipo);
    final envio = p.vm.marcar();
    await pumpEventQueue();
    await p.otraSesion();
    equipo.esperaFirma!.complete();
    await envio;
    await pumpEventQueue();
    expect(p.envio, isA<SinEnviar>());
    expect(p.veces('registrar'), 0);
  });

  test('otra sesión durante la huella: no usa la red', () async {
    final equipo = FakeDeviceServices()..esperaBiometria = Completer<void>();
    final p = await _crear(equipo: equipo);
    final envio = p.vm.marcar();
    await pumpEventQueue();
    await p.otraSesion();
    equipo.esperaBiometria!.complete();
    await envio;
    await pumpEventQueue();
    expect(p.envio, isA<SinEnviar>());
    expect(p.veces('desafio'), 0);
  });

  for (final (nombre, respuesta) in [
    ('registrada', resultado(EstadoMarca.valida)),
    ('perdida', const SinRespuestaConcluyente()),
  ]) {
    test('otra sesión durante el envío ($nombre): no la ve', () async {
      final repo = _Lento()
        ..respuestas.clear()
        ..respuestas.add(respuesta)
        ..esperaEnvio = Completer<void>();
      final p = await _crear(repo: repo);
      final envio = p.vm.marcar();
      await pumpEventQueue();
      expect(p.envio, isA<Enviando>());
      await p.otraSesion();
      expect(p.envio, isA<SinEnviar>());
      repo.esperaEnvio!.complete();
      await envio;
      await pumpEventQueue();
      expect(p.envio, isA<SinEnviar>());
      // La cuenta nueva puede marcar: el bloqueo era de la otra sesión.
      repo.esperaEnvio = null;
      repo.respuestas.add(resultado(EstadoMarca.valida));
      await p.marcar();
      expect(p.envio, isA<Registrada>());
    });
  }

  test('otra sesión no ve el contexto de la anterior mientras carga', () async {
    final repo = _Lento();
    repo.actual = contexto(ultima: marca(inicio));
    final p = await _crear(repo: repo);
    expect(p.estado.contexto!.ultimaMarca, isNotNull);
    repo.esperaContexto = Completer<void>();
    await p.otraSesion();
    expect(p.estado.contexto, isNull);
    expect(p.estado.cargando, isTrue);
    expect(p.estado.ubicacion, isA<UbicacionSinComprobar>());
    expect(p.equipo.escuchas, 0);
    repo.esperaContexto!.complete();
    await pumpEventQueue();
    expect(p.estado.contexto, isNotNull);
  });

  test('sin red antes de enviar: error, nunca «por confirmar»', () async {
    final repo = RepositorioDoble();
    final p = await _crear(repo: repo);
    repo.falloContexto = const SinRespuestaConcluyente.sinRed();
    await p.marcar();
    expect(
      (p.envio as EnvioFallido).error.message,
      'Necesitas conexión para marcar.',
    );
    expect(p.veces('registrar'), 0);

    repo
      ..falloContexto = null
      ..alDesafiar = () => throw const SinRespuestaConcluyente.sinRed();
    await p.marcar();
    expect(p.envio, isA<EnvioFallido>());
    expect(p.veces('registrar'), 0);
    // El contexto sigue siendo el mismo: se puede reintentar sin recargarlo.
    expect(p.estado.puedeMarcar, isTrue);
  });

  test('cerrar la pantalla durante el envío no lo interrumpe', () async {
    final equipo = FakeDeviceServices()..esperaFirma = Completer<void>();
    final p = await _crear(equipo: equipo);
    final envio = p.vm.marcar();
    await pumpEventQueue();
    await p.cerrar();
    expect(equipo.escuchas, 0);
    equipo.esperaFirma!.complete();
    await envio;
    expect(p.envio, isA<Registrada>());

    // Al volver se ve el resultado una vez.
    await p.abrir();
    expect(p.estado.envio, isA<Registrada>());
    await p.cerrar();
    await p.abrir();
    expect(p.estado.envio, isA<SinEnviar>());
  });

  test('segundo plano apaga el GPS y volver lo enciende', () async {
    final p = await _crear();
    final antes = p.veces('contexto');
    p.vm.alOcultar();
    expect(p.equipo.escuchas, 0);
    expect(p.estado.puedeMarcar, isFalse);
    p.vm.alVolver();
    await pumpEventQueue();
    expect(p.equipo.escuchas, 1);
    expect(p.veces('contexto'), antes + 1);
  });

  test('permiso bloqueado: al volver de Ajustes se revisa', () async {
    final equipo = FakeDeviceServices()
      ..bloqueo = CausaUbicacion.permisoBloqueado;
    final p = await _crear(equipo: equipo);
    expect(p.estado.ubicacion, isA<UbicacionBloqueada>());

    await p.vm.abrirAjustes(CausaUbicacion.permisoBloqueado);
    p.vm.alOcultar();
    equipo.bloqueo = null;
    p.vm.alVolver();
    await pumpEventQueue();
    expect(p.estado.ubicacion, isA<UbicacionLista>());
    expect(equipo.ajustesAbiertos, hasLength(1));
    expect(equipo.dialogosPermiso, 0);
  });

  test('entrar y salir repetidamente no deja el GPS encendido', () async {
    final p = await _crear();
    for (var i = 0; i < 5; i++) {
      await p.cerrar();
      expect(p.equipo.escuchas, 0);
      await p.abrir();
      expect(p.equipo.escuchas, 1);
    }
  });
}
