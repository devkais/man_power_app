import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/registrar_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';

import 'dobles.dart';

void main() {
  late RepositorioDoble repo;
  late TelefonoDoble telefono;
  Object? sesion;
  Future<void>? renovacion;

  setUp(() {
    renovacion = null;
    repo = RepositorioDoble();
    telefono = TelefonoDoble();
    sesion = 'sesion-1';
  });

  RegistrarMarcacion caso() => RegistrarMarcacion(
    repositorio: repo,
    firma: telefono,
    biometria: telefono,
    ubicacion: telefono,
    reloj: telefono,
    sesionActual: () => sesion,
    renovacionEnCurso: () => renovacion,
  );

  Future<DesenlaceMarcacion> marcar([ContextoMarcacion? pantalla]) =>
      caso()(contexto: pantalla ?? contexto(), posicion: telefono.posicion());

  Future<ErrorMarcacion> error([ContextoMarcacion? pantalla]) async =>
      (await marcar(pantalla) as MarcacionNoRealizada).error;

  for (final estado in [
    EstadoMarca.valida,
    EstadoMarca.pendiente,
    EstadoMarca.rechazada,
  ]) {
    test('201 ${estado.codigo}: registrada con el mensaje', () async {
      repo = RepositorioDoble(respuestas: [resultado(estado)]);
      final r = await marcar() as MarcacionRegistrada;
      expect(r.resultado.estado, estado);
      expect(r.resultado.mensaje, 'mensaje del servidor');
      expect(repo.llamadas, ['contexto', 'desafio', 'registrar']);
      expect(repo.enviadas.single.firma, 'firma001');
      expect(
        repo.enviadas.single.peticion.cadenaCanonica,
        telefono.firmadas.single,
      );
    });
  }

  test(
    'nonce vencido una vez: otro envío completo, firmado de nuevo',
    () async {
      repo = RepositorioDoble(
        respuestas: [const NonceUsadoOVencido(), resultado(EstadoMarca.valida)],
      );
      telefono.alFirmar = () => telefono.dispositivo = telefono.dispositivo.add(
        const Duration(seconds: 3),
      );
      expect(await marcar(), isA<MarcacionRegistrada>());
      final [a, b] = repo.enviadas;
      expect([a.peticion.nonce, b.peticion.nonce], ['nonce-1', 'nonce-2']);
      // La hora es la del momento de firmar: una vieja sumaría desfase.
      expect(a.peticion.fechaHoraTelefono, '2026-12-11T11:58:00Z');
      expect(b.peticion.fechaHoraTelefono, '2026-12-11T11:58:03Z');
      expect(telefono.firmadas, [
        a.peticion.cadenaCanonica,
        b.peticion.cadenaCanonica,
      ]);
      expect(b.firma, 'firma002');
      // La posición seguía siendo reciente.
      expect(telefono.posiciones, 0);
      expect(repo.llamadas, [
        'contexto',
        'desafio',
        'registrar',
        'desafio',
        'registrar',
      ]);
    },
  );

  test(
    'nonce vencido tras un minuto: la posición también se renueva',
    () async {
      repo = RepositorioDoble(
        respuestas: [const NonceUsadoOVencido(), resultado(EstadoMarca.valida)],
      );
      repo.alEnviar = () {
        telefono
          ..dispositivo = inicio.add(const Duration(seconds: 61))
          ..latitud = centro.latitud + 0.0001;
      };
      expect(await marcar(), isA<MarcacionRegistrada>());
      expect(telefono.posiciones, 1);
      expect(
        [for (final s in repo.enviadas) s.peticion.latitudTexto],
        ['-17.783300', '-17.783200'],
      );
    },
  );

  test('nonce vencido y el empleado ya se alejó: no se repite', () async {
    repo = RepositorioDoble(respuestas: [const NonceUsadoOVencido()]);
    repo.alEnviar = () {
      telefono
        ..dispositivo = inicio.add(const Duration(seconds: 61))
        ..latitud = centro.latitud + 0.01;
    };
    expect(await error(), isA<FueraDeRadio>());
    expect(repo.enviadas, hasLength(1));
  });

  test('sin red al renovar el desafío: no quedó ninguna marca', () async {
    repo = RepositorioDoble(respuestas: [const NonceUsadoOVencido()]);
    repo.alEnviar = () =>
        repo.alDesafiar = () => throw const SinRespuestaConcluyente.sinRed();
    final e = await error();
    expect(e, isA<SinRespuestaConcluyente>());
    expect(e.message, 'Necesitas conexión para marcar.');
  });

  test('nonce vencido dos veces: no hay tercer intento', () async {
    repo = RepositorioDoble(
      respuestas: [const NonceUsadoOVencido(), const NonceUsadoOVencido()],
    );
    expect(await error(), isA<NonceUsadoOVencido>());
    expect(repo.enviadas, hasLength(2));
  });

  test('desafío ya vencido antes de enviar: se renueva una vez', () async {
    telefono.servidor = inicio.add(const Duration(seconds: 90));
    expect(await marcar(), isA<MarcacionRegistrada>());
    expect(repo.enviadas.single.peticion.nonce, 'nonce-2');
  });

  test(
    'vencido antes de enviar y otra vez en el servidor: se detiene',
    () async {
      telefono.servidor = inicio.add(const Duration(seconds: 90));
      repo = RepositorioDoble(respuestas: [const NonceUsadoOVencido()]);
      expect(await error(), isA<NonceUsadoOVencido>());
      expect(repo.llamadas.where((l) => l == 'desafio'), hasLength(2));
      expect(repo.enviadas, hasLength(1));
    },
  );

  test('sin hora del servidor no se juzga el vencimiento', () async {
    telefono
      ..sincronizado = false
      ..servidor = inicio.add(const Duration(days: 1));
    await marcar();
    expect(repo.enviadas.single.peticion.nonce, 'nonce-1');
  });

  for (final fallo in const <ErrorMarcacion>[
    MarcaMuySeguida(),
    MarcacionDeshabilitada(),
    FirmaInvalida(),
    MarcacionRechazadaPorServidor('x', estadoHttp: 403),
  ]) {
    test('${fallo.runtimeType} al enviar: tipado y sin reintento', () async {
      repo = RepositorioDoble(respuestas: [fallo]);
      expect(await error(), same(fallo));
      expect(repo.enviadas, hasLength(1));
    });
  }

  for (final fallo in <Object>[
    const SinRespuestaConcluyente(),
    Exception('cuerpo ilegible'),
  ]) {
    test('respuesta perdida (${fallo.runtimeType}): por confirmar', () async {
      final previa = marca(inicio.subtract(const Duration(hours: 1)));
      repo = RepositorioDoble(
        actual: contexto(ultima: previa),
        respuestas: [fallo],
      );
      repo.alEnviar = () =>
          telefono.dispositivo = inicio.add(const Duration(seconds: 20));
      final intento = (await marcar() as MarcacionPorConfirmar).intento;
      expect(intento.sesion, 'sesion-1');
      expect(intento.referenciaServidor, inicio);
      expect(intento.hasta, inicio.add(const Duration(seconds: 20)));
      expect(intento.diaDeNegocio, DateTime(2026, 12, 11));
      expect(intento.ultimaMarcaConocida, same(previa));
      expect(repo.enviadas, hasLength(1));
    });
  }

  test('el intervalo cuenta todo lo que tarda tras el contexto', () async {
    // El desafío tarda 50 s en llegar.
    repo = RepositorioDoble(respuestas: [const SinRespuestaConcluyente()]);
    repo.alDesafiar = () =>
        telefono.dispositivo = inicio.add(const Duration(seconds: 50));
    repo.alEnviar = () =>
        telefono.dispositivo = inicio.add(const Duration(seconds: 80));
    final intento = (await marcar() as MarcacionPorConfirmar).intento;
    expect(intento.desde, inicio);
    expect(intento.hasta, inicio.add(const Duration(seconds: 80)));
  });

  test(
    'teléfono 10 min adelantado: hora real e intervalo del servidor',
    () async {
      telefono.dispositivo = inicio.add(const Duration(minutes: 10));
      repo = RepositorioDoble(respuestas: [const SinRespuestaConcluyente()]);
      repo.alEnviar = () => telefono.dispositivo = telefono.dispositivo.add(
        const Duration(seconds: 20),
      );
      final intento = (await marcar() as MarcacionPorConfirmar).intento;
      expect(
        repo.enviadas.single.peticion.fechaHoraTelefono,
        '2026-12-11T12:08:00Z',
      );
      expect(intento.desde, inicio);
      expect(intento.hasta, inicio.add(const Duration(seconds: 20)));
    },
  );

  test(
    'hora del teléfono atrasada durante el envío: intervalo completo',
    () async {
      repo = RepositorioDoble(respuestas: [const SinRespuestaConcluyente()]);
      repo.alEnviar = () => telefono
        ..dispositivo = inicio.subtract(const Duration(seconds: 5))
        ..monotonico = const Duration(seconds: 40);
      final intento = (await marcar() as MarcacionPorConfirmar).intento;
      expect(intento.duracion, const Duration(seconds: 40));
    },
  );

  test('cambio de sesión durante el envío: se descarta', () async {
    repo.alEnviar = () => sesion = 'sesion-2';
    expect(await marcar(), isA<MarcacionDescartada>());
  });

  test('cambio de sesión con respuesta perdida: se descarta', () async {
    repo = RepositorioDoble(respuestas: [const SinRespuestaConcluyente()]);
    repo.alEnviar = () => sesion = null;
    expect(await marcar(), isA<MarcacionDescartada>());
  });

  test('cambio de sesión con nonce vencido: no se renueva', () async {
    repo = RepositorioDoble(respuestas: [const NonceUsadoOVencido()]);
    repo.alEnviar = () => sesion = 'sesion-2';
    expect(await marcar(), isA<MarcacionDescartada>());
    expect(repo.llamadas.where((l) => l == 'desafio'), hasLength(1));
  });

  test('cambio de sesión durante la firma: no se envía', () async {
    telefono.alFirmar = () => sesion = 'sesion-2';
    expect(await marcar(), isA<MarcacionDescartada>());
    expect(repo.enviadas, isEmpty);
  });

  test('cambio de sesión durante la biometría: no usa la red', () async {
    telefono.alVerificar = () => sesion = 'sesion-2';
    expect(await marcar(), isA<MarcacionDescartada>());
    expect(repo.llamadas, isEmpty);
  });

  test('cambio de sesión al pedir el desafío: no se firma', () async {
    repo.alDesafiar = () => sesion = 'sesion-2';
    expect(await marcar(), isA<MarcacionDescartada>());
    expect(telefono.firmadas, isEmpty);
    expect(repo.enviadas, isEmpty);
  });

  test('sin sesión no hace nada', () async {
    sesion = null;
    expect(await marcar(), isA<MarcacionDescartada>());
    expect(repo.llamadas, isEmpty);
  });

  test('fallo al firmar: no se envía', () async {
    telefono.falloFirma = Exception('llave');
    expect(await error(), isA<FalloPreparacion>());
    expect(repo.enviadas, isEmpty);
  });

  test(
    'posición antigua del sistema: se rechaza aunque acabe de llegar',
    () async {
      telefono.edadPosicion = const Duration(minutes: 3);
      final e = await error() as UbicacionNoDisponible;
      expect(e.causa, CausaUbicacion.sinPosicion);
      expect(e.problemas, [ProblemaUbicacion.antigua]);
      // Se pidió otra, que también venía de la caché.
      expect(telefono.posiciones, 1);
      expect(repo.llamadas, isEmpty);
    },
  );

  test(
    'posición con datos imposibles: no se confunde con «sin sucursales»',
    () {
      final e = impedimentoDeMarcacion(
        contexto(),
        UbicacionMarcacion(
          latitud: double.nan,
          longitud: 0,
          precisionMetros: -1,
          recibidaEn: telefono.momento(),
          edadAlRecibir: Duration.zero,
          simulada: false,
        ),
      );
      expect((e! as UbicacionNoDisponible).problemas, [
        ProblemaUbicacion.coordenadasInvalidas,
        ProblemaUbicacion.precisionInvalida,
      ]);
    },
  );

  test('requisitos de la pantalla: no usa la red', () async {
    expect(
      await error(contexto(habilitada: false)),
      isA<MarcacionDeshabilitada>(),
    );
    expect(await error(contexto(geocercas: const [])), isA<SinGeocercas>());
    telefono.latitud = centro.latitud + 0.01;
    expect(await error(), isA<FueraDeRadio>());
    expect(repo.llamadas, isEmpty);
    expect(telefono.biometrias, 0, reason: 'no se molesta al empleado');
  });

  test('el contexto cambió con la pantalla abierta: se revalida', () async {
    repo.actual = contexto(habilitada: false);
    expect(await error(), isA<MarcacionDeshabilitada>());
    repo.actual = contexto(geocercas: const []);
    expect(await error(), isA<SinGeocercas>());
    expect(repo.llamadas, ['contexto', 'contexto']);
  });

  test('una sola verificación por pulsación, antes de usar la red', () async {
    telefono.alVerificar = () => expect(repo.llamadas, isEmpty);
    expect(await marcar(), isA<MarcacionRegistrada>());
    expect(telefono.biometrias, 1);
  });

  test(
    'desafío vencido: el reintento aprovecha la misma verificación',
    () async {
      repo = RepositorioDoble(
        respuestas: [const NonceUsadoOVencido(), resultado(EstadoMarca.valida)],
      );
      expect(await marcar(), isA<MarcacionRegistrada>());
      expect(repo.enviadas, hasLength(2));
      expect(telefono.biometrias, 1);
    },
  );

  test('cada marca exige su propia verificación', () async {
    repo = RepositorioDoble(
      respuestas: [
        resultado(EstadoMarca.valida),
        resultado(EstadoMarca.valida),
      ],
    );
    final registrar = caso();
    await registrar(contexto: contexto());
    await registrar(contexto: contexto());
    expect(repo.enviadas, hasLength(2));
    expect(telefono.biometrias, 2);
  });

  test(
    'app suspendida a mitad: la verificación caduca y no se envía',
    () async {
      repo.alDesafiar = () => telefono.dispositivo = telefono.dispositivo.add(
        vigenciaVerificacion + const Duration(seconds: 1),
      );
      expect(await error(), isA<BiometriaNoVerificada>());
      expect(repo.enviadas, isEmpty);
    },
  );

  void pasan(int segundos) => telefono.dispositivo = telefono.dispositivo.add(
    Duration(seconds: segundos),
  );

  test('un desafío lento envejece la posición: se firma otra', () async {
    repo.alDesafiar = () {
      if (telefono.posiciones > 0) return;
      telefono.latitud = centro.latitud + 0.0001;
      pasan(31);
    };
    expect(await marcar(), isA<MarcacionRegistrada>());
    expect(telefono.posiciones, 1);
    expect(repo.enviadas.single.peticion.latitudTexto, '-17.783200');
    expect(repo.llamadas, ['contexto', 'desafio', 'registrar']);
  });

  test('envejece al firmar: se prepara otro envío completo', () async {
    var firmas = 0;
    telefono.alFirmar = () {
      if (firmas++ == 0) pasan(31);
    };
    expect(await marcar(), isA<MarcacionRegistrada>());
    expect(repo.enviadas.single.peticion.nonce, 'nonce-2');
    expect(repo.enviadas.single.firma, 'firma002');
    expect(telefono.posiciones, 1);
  });

  test('envejece las dos veces: no se envía', () async {
    telefono.alFirmar = () => pasan(31);
    expect(await error(), isA<UbicacionNoDisponible>());
    expect(repo.enviadas, isEmpty);
  });

  test('envejece esperando la renovación de la sesión: otro envío', () async {
    telefono.alFirmar = () => renovacion = Future(() {
      pasan(31);
      renovacion = null;
      telefono.alFirmar = null;
    });
    expect(await marcar(), isA<MarcacionRegistrada>());
    expect(repo.enviadas.single.peticion.nonce, 'nonce-2');
  });

  test('la sesión termina esperando la renovación: se descarta', () async {
    telefono.alFirmar = () => renovacion = Future(() => sesion = 'otra');
    expect(await marcar(), isA<MarcacionDescartada>());
    expect(repo.enviadas, isEmpty);
  });

  for (final (biometria, tipo) in [
    (ResultadoBiometria.cancelada, isA<BiometriaCancelada>()),
    (ResultadoBiometria.noReconocida, isA<BiometriaNoVerificada>()),
    (ResultadoBiometria.noDisponible, isA<BiometriaNoDisponible>()),
    (ResultadoBiometria.ocupada, isA<BiometriaOcupada>()),
    (ResultadoBiometria.bloqueada, isA<BiometriaBloqueada>()),
  ]) {
    test('biometría ${biometria.name}: no usa la red y el siguiente intento '
        'sirve', () async {
      telefono.biometriaDa = biometria;
      expect(await error(), tipo);
      expect(repo.llamadas, isEmpty);

      telefono.biometriaDa = ResultadoBiometria.verificada;
      expect(await marcar(), isA<MarcacionRegistrada>());
      expect(repo.enviadas, hasLength(1));
    });
  }

  test('fallo técnico de la biometría: no envía nada', () async {
    telefono.falloBiometria = const FalloBiometria();
    final e = await error();
    expect(e.message, 'No pudimos iniciar la verificación.');
    expect(repo.llamadas, isEmpty);
  });

  test('posición envejecida tras el diálogo: se pide otra', () async {
    telefono.alVerificar = () =>
        telefono.dispositivo = inicio.add(const Duration(minutes: 1));
    await marcar();
    expect(telefono.posiciones, 1);
    expect(
      repo.enviadas.single.peticion.fechaHoraTelefono,
      '2026-12-11T11:59:00Z',
    );
  });

  test('doble pulsación: una sola marca', () async {
    final registrar = caso();
    final primera = registrar(contexto: contexto());
    final segunda = await registrar(contexto: contexto());
    expect((segunda as MarcacionNoRealizada).error, isA<MarcacionEnCurso>());
    expect(await primera, isA<MarcacionRegistrada>());
    expect(repo.enviadas, hasLength(1));
  });
}
