import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/comprobar_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/intento_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';

import 'dobles.dart';

void main() {
  late RepositorioDoble repo;
  late List<PeriodoAsistencia> consultas;
  var historial = <Marcacion>[];
  var completo = true;
  Object? falloHistorial;
  void Function()? alConsultar;
  Object? sesion;

  setUp(() {
    repo = RepositorioDoble();
    consultas = [];
    historial = [];
    completo = true;
    falloHistorial = null;
    alConsultar = null;
    sesion = 's';
  });

  final anterior = marca(inicio.subtract(const Duration(hours: 1)));
  final nueva = marca(inicio.add(const Duration(seconds: 3)));

  IntentoMarcacion intento({
    Marcacion? ultima,
    DateTime? desde,
    Duration duracion = const Duration(seconds: 15),
  }) => IntentoMarcacion(
    sesion: 's',
    referenciaServidor: desde ?? inicio,
    duracion: duracion,
    ultimaMarcaConocida: ultima,
  );

  Future<Comprobacion> comprobar(IntentoMarcacion i) => ComprobarMarcacion(
    repositorio: repo,
    sesionActual: () => sesion,
    consultarRegistros: (periodo) async {
      consultas.add(periodo);
      alConsultar?.call();
      if (falloHistorial case final fallo?) throw fallo;
      return registros(periodo, historial, completo: completo);
    },
  )(i);

  test('marca móvil nueva y coherente: recuperada', () async {
    repo.actual = contexto(ultima: nueva);
    final r = await comprobar(intento(ultima: anterior));
    expect((r as MarcacionRecuperada).marca, same(nueva));
    expect(consultas, isEmpty);
  });

  test('sigue la anterior: no se le atribuye', () async {
    repo.actual = contexto(ultima: anterior);
    expect(
      await comprobar(intento(ultima: anterior)),
      isA<MarcacionSinRegistro>(),
    );
  });

  test('sin marcas antes ni después: permite un nuevo intento', () async {
    expect(await comprobar(intento()), isA<MarcacionSinRegistro>());
    expect(consultas, isEmpty);
  });

  test('pendiente → aprobada con el mismo instante: es la anterior', () async {
    final pendiente = marca(
      inicio.subtract(const Duration(seconds: 2)),
      estado: EstadoMarca.pendiente,
    );
    repo.actual = contexto(
      ultima: marca(pendiente.instante, estado: EstadoMarca.aprobada),
    );
    expect(
      await comprobar(intento(ultima: pendiente)),
      isA<MarcacionSinRegistro>(),
    );
  });

  test(
    'la anterior con milisegundos en una sola consulta: es la misma',
    () async {
      final previa = marca(inicio.subtract(const Duration(milliseconds: 1345)));
      repo.actual = contexto(
        ultima: marca(inicio.subtract(const Duration(seconds: 2))),
      );
      expect(
        await comprobar(intento(ultima: previa)),
        isA<MarcacionSinRegistro>(),
      );
    },
  );

  test('bordes del intervalo, en milisegundos', () async {
    Future<Comprobacion> con(DateTime instante) {
      repo.actual = contexto(ultima: marca(instante));
      historial = [marca(instante)];
      return comprobar(intento());
    }

    const ms = Duration(milliseconds: 1);
    final desde = inicio.subtract(ComprobarMarcacion.margenAnterior);
    final hasta = inicio
        .add(const Duration(seconds: 15))
        .add(ComprobarMarcacion.margenPosterior);
    expect(await con(desde), isA<MarcacionRecuperada>());
    expect(await con(hasta), isA<MarcacionRecuperada>());
    expect(await con(desde.subtract(ms)), isA<MarcacionSinRegistro>());
    expect(await con(hasta.add(ms)), isA<MarcacionSinRegistro>());
  });

  test(
    'la marca recuperada puede ser un rechazo: conserva su estado',
    () async {
      repo.actual = contexto(
        ultima: marca(nueva.instante, estado: EstadoMarca.rechazada),
      );
      final r = await comprobar(intento()) as MarcacionRecuperada;
      expect(r.marca.estado, EstadoMarca.rechazada);
    },
  );

  test('última del reloj: busca en el historial', () async {
    final reloj = marca(
      inicio.add(const Duration(seconds: 8)),
      fuente: FuenteMarca.biometrico,
    );
    repo.actual = contexto(ultima: reloj);
    historial = [reloj, nueva, anterior];
    final r = await comprobar(intento(ultima: anterior));
    expect((r as MarcacionRecuperada).marca, same(nueva));
    expect(
      consultas.single,
      PeriodoAsistencia(DateTime(2026, 12, 11), DateTime(2026, 12, 11)),
    );
  });

  test('última del reloj sin marca móvil nueva: sin registro', () async {
    final reloj = marca(
      inicio.add(const Duration(seconds: 8)),
      fuente: FuenteMarca.biometrico,
    );
    repo.actual = contexto(ultima: reloj);
    historial = [reloj, anterior];
    expect(
      await comprobar(intento(ultima: anterior)),
      isA<MarcacionSinRegistro>(),
    );
  });

  test('marca móvil fuera del intervalo: no se atribuye', () async {
    final tardia = marca(inicio.add(const Duration(minutes: 10)));
    repo.actual = contexto(
      ultima: tardia,
      hora: inicio.add(const Duration(minutes: 11)),
    );
    historial = [tardia];
    expect(await comprobar(intento()), isA<MarcacionSinRegistro>());
    expect(consultas, hasLength(1));
  });

  test('cruce de medianoche: consulta ambos días', () async {
    // 23:59:50 del 11 en Bolivia.
    final desde = DateTime.utc(2026, 12, 12, 3, 59, 50);
    final registrada = marca(desde.add(const Duration(seconds: 5)));
    repo.actual = contexto(hora: desde.add(const Duration(minutes: 1)));
    historial = [registrada];
    final r = await comprobar(intento(desde: desde));
    expect((r as MarcacionRecuperada).marca, same(registrada));
    expect(
      consultas.single,
      PeriodoAsistencia(DateTime(2026, 12, 11), DateTime(2026, 12, 12)),
    );
  });

  test('intento cerca de medianoche: nunca consulta un día futuro', () async {
    // 23:59:50: el intervalo termina mañana, pero en el servidor aún es hoy.
    final desde = DateTime.utc(2026, 12, 12, 3, 59, 50);
    repo.actual = contexto(
      hora: desde.add(const Duration(seconds: 5)),
      ultima: marca(desde, fuente: FuenteMarca.biometrico),
    );
    await comprobar(intento(desde: desde, duracion: const Duration(hours: 10)));
    expect(
      consultas.single,
      PeriodoAsistencia(DateTime(2026, 12, 11), DateTime(2026, 12, 11)),
    );
  });

  test('comprobado días después: consulta solo los días del intento', () async {
    repo.actual = contexto(hora: inicio.add(const Duration(days: 90)));
    historial = [nueva];
    expect(await comprobar(intento()), isA<MarcacionRecuperada>());
    expect(
      consultas.single,
      PeriodoAsistencia(DateTime(2026, 12, 11), DateTime(2026, 12, 11)),
    );
  });

  test('varias candidatas: incierto', () async {
    repo.actual = contexto(
      ultima: marca(inicio, fuente: FuenteMarca.biometrico),
    );
    historial = [nueva, marca(inicio.add(const Duration(seconds: 70)))];
    expect(await comprobar(intento()), isA<MarcacionIncierta>());
  });

  test('fuente desconocida en el intervalo: incierto', () async {
    final rara = marca(nueva.instante, fuente: FuenteMarca.desconocida);
    repo.actual = contexto(ultima: rara);
    historial = [rara];
    expect(await comprobar(intento()), isA<MarcacionIncierta>());
  });

  test('falla el contexto: se puede volver a comprobar', () async {
    repo.falloContexto = const SinRespuestaConcluyente();
    expect(await comprobar(intento()), isA<ComprobacionFallida>());
    repo
      ..falloContexto = null
      ..actual = contexto(ultima: nueva);
    expect(await comprobar(intento()), isA<MarcacionRecuperada>());
  });

  test('falla el historial: fallida', () async {
    repo.actual = contexto(
      ultima: marca(inicio, fuente: FuenteMarca.biometrico),
    );
    falloHistorial = const SinRespuestaConcluyente();
    expect(await comprobar(intento()), isA<ComprobacionFallida>());
  });

  test('registros incompletos: ni «sin marca» ni incierta', () async {
    repo.actual = contexto(
      ultima: marca(inicio, fuente: FuenteMarca.biometrico),
    );
    completo = false;
    expect(await comprobar(intento()), isA<HistorialIncompleto>());
    // Tampoco se atribuye una encontrada: podría haber otra.
    historial = [nueva];
    expect(await comprobar(intento()), isA<HistorialIncompleto>());
    // Se puede volver a comprobar.
    completo = true;
    expect(await comprobar(intento()), isA<MarcacionRecuperada>());
  });

  test('cambia la sesión al consultar el historial: descartada', () async {
    repo.actual = contexto(
      ultima: marca(inicio, fuente: FuenteMarca.biometrico),
    );
    historial = [nueva];
    alConsultar = () => sesion = 'otra';
    expect(await comprobar(intento()), isA<ComprobacionDescartada>());
    // Tampoco si además falla.
    sesion = 's';
    falloHistorial = const SinRespuestaConcluyente();
    expect(await comprobar(intento()), isA<ComprobacionDescartada>());
  });

  test('otra sesión: descartada', () async {
    sesion = 'otra';
    expect(await comprobar(intento()), isA<ComprobacionDescartada>());
    expect(repo.llamadas, isEmpty);
  });
}
