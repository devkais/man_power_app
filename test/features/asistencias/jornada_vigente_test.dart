import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/domain/asistencias_repository.dart';
import 'package:man_power_app/features/asistencias/domain/jornada_en_vivo.dart';
import 'package:man_power_app/features/asistencias/domain/registros_periodo.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/inicio/presentation/jornada_hoy_view_model.dart';

import '../../support/reloj_negocio.dart';

const _sinRed = NetworkException();

/// ManPower por día consultado: entrada a las 07:30 en los tramos si el día
/// está en [conTramos], y una marca del reloj a esa hora si está en [conMarca].
class _Repo implements AsistenciasRepository {
  final conTramos = <DateTime>{};
  final conMarca = <DateTime>{};
  final incompletos = <DateTime>{};
  Object? falloReporte;
  Object? falloRegistros;

  /// Retiene la respuesta del reporte que termina ese día.
  final retenidos = <DateTime, Completer<void>>{};
  final periodos = <PeriodoAsistencia>[];

  @override
  Future<ReporteAsistencias> obtenerReporte(PeriodoAsistencia periodo) async {
    periodos.add(periodo);
    if (falloReporte case final fallo?) throw fallo;
    await retenidos[periodo.fin]?.future;
    return ReporteAsistencias(
      periodo: periodo,
      diasPeriodo: 14,
      empleado: EmpleadoAsistencia.fromJson(const {
        'id': 1042,
        'nombre': 'Mariana',
        'apellido': 'García',
      }),
      resumen: const ResumenAsistencias(
        diasExigibles: 0,
        diasSinMarcacion: 0,
        diasMarcacionIncompleta: 0,
        diasConAtraso: 0,
        cantidadAtrasos: 0,
        minutosAtraso: 0,
        minutosTrabajados: 0,
        diasSinCalcular: 0,
        diasSinHorario: 0,
        diasEnCurso: 0,
        diasNoLaborables: 0,
      ),
      dias: [
        for (final d in conTramos)
          if (!d.isAfter(periodo.fin))
            DiaAsistencia(
              fecha: d,
              estado: EstadoAsistencia.enCurso,
              estadoCodigo: 'EN_CURSO',
              tramos: const [
                TramoJornada(
                  numero: 1,
                  nombre: 'Turno mañana',
                  inicioEsperado: ClockTime(hour: 7, minute: 30),
                  finEsperado: ClockTime(hour: 12, minute: 0),
                  minutosEsperados: 270,
                  minutosTrabajados: 0,
                  minutosAtraso: 0,
                  minutosSalidaAnticipada: 0,
                  estado: EstadoTramo.desconocido,
                  entradaRegistrada: ClockTime(hour: 7, minute: 30),
                ),
              ],
            ),
      ],
      controlAsistencia: true,
      dispositivoVinculado: true,
    );
  }

  @override
  Future<RegistrosPeriodo> obtenerRegistros(PeriodoAsistencia periodo) async {
    if (falloRegistros case final fallo?) throw fallo;
    final dia = periodo.fin;
    final marcas = [
      if (conMarca.contains(dia))
        Marcacion(
          instante: DateTime.utc(dia.year, dia.month, dia.day, 11, 30),
          fuente: FuenteMarca.biometrico,
          fuenteCodigo: 'BIOMETRICO',
        ),
    ];
    return RegistrosPeriodo(
      periodo: periodo,
      marcas: marcas,
      total: marcas.length,
      inconsistencias: incompletos.contains(dia) ? const ['Falta una.'] : [],
    );
  }

  @override
  Future<PaginaMarcaciones> obtenerMarcaciones(
    PeriodoAsistencia periodo, {
    int page = 1,
    int limit = registrosPorPaginaHistorial,
  }) => throw UnimplementedError();
}

class _Prueba {
  _Prueba({DateTime? telefono})
    : reloj = RelojDePrueba.instalar(telefono: telefono) {
    c = ProviderContainer(
      retry: (_, _) => null,
      overrides: [
        asistenciasRepositoryProvider.overrideWithValue(repo),
        tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
      ],
    );
    addTearDown(c.dispose);
  }

  final RelojDePrueba reloj;
  final repo = _Repo();
  late final ProviderContainer c;

  /// Como con Inicio y Perfil abiertos.
  Future<void> abrir() async {
    c
      ..listen(jornadaHoyViewModelProvider, (_, _) {})
      ..listen(jornadaHoyProvider, (_, _) {})
      ..listen(jornadaEnVivoProvider, (_, _) {});
    await pumpEventQueue();
  }

  Future<void> otroDia() async {
    reloj.avanzar(const Duration(days: 1));
    c.read(businessDayProvider.notifier).check();
    await pumpEventQueue();
  }

  Future<void> refrescar() async {
    c.read(refrescarAsistenciasProvider)();
    await pumpEventQueue();
  }

  AsyncValue<JornadaHoyState> get inicio => c.read(jornadaHoyViewModelProvider);

  /// Lo que leen Perfil y el detalle.
  DiaAsistencia? get dia => c.read(jornadaHoyProvider).value;
  JornadaEnVivo? get vivo => c.read(jornadaEnVivoProvider);
}

void main() {
  final ayer = DateTime(2026, 12, 8);
  final hoy = DateTime(2026, 12, 9);

  test('medianoche con red: la jornada pasa a ser la del día nuevo', () async {
    final p = _Prueba()..repo.conTramos.add(ayer);
    await p.abrir();
    expect(p.dia!.fecha, ayer);
    expect(p.vivo!.minutosEn(11 * 60), 210);

    await p.otroDia();
    expect(p.dia, isNull);
    expect(p.inicio.value!.hoy, hoy);
    expect(p.inicio.value!.dia, isNull);
    // Sin marcas, confirmado por el servidor.
    expect(p.vivo!.estado, EstadoJornadaHoy.sinMarcas);
    expect(p.vivo!.minutosEn(11 * 60), 0);
    // Los días anteriores siguen de referencia visual.
    expect(p.inicio.value!.referencia, hasLength(1));
  });

  test('medianoche sin red: nada de ayer se presenta como de hoy', () async {
    final p = _Prueba()
      ..repo.conTramos.add(ayer)
      ..repo.conMarca.add(ayer);
    await p.abrir();
    p.repo
      ..falloReporte = _sinRed
      ..falloRegistros = _sinRed;
    await p.otroDia();
    expect(p.dia, isNull);
    expect(p.vivo!.origen, OrigenJornada.insuficiente);
    expect(p.vivo!.estado, isNull);
    expect(p.vivo!.minutosEn(11 * 60), isNull);
    expect(p.inicio.hasError, isTrue);
    expect(p.inicio.hasValue, isFalse);

    // Al volver la red se recupera solo con actualizar.
    p.repo
      ..falloReporte = null
      ..falloRegistros = null
      ..conTramos.add(hoy);
    await p.refrescar();
    expect(p.dia!.fecha, hoy);
    expect(p.vivo!.origen, OrigenJornada.oficial);
  });

  test(
    'registros de ayer en memoria y error hoy: no es «sin marcas»',
    () async {
      final p = _Prueba()..repo.conMarca.add(ayer);
      await p.abrir();
      expect(p.vivo!.marcasRegistradas, 1);
      p.repo.falloRegistros = _sinRed;
      await p.otroDia();
      expect(p.c.read(registrosHoyProvider).hasValue, isFalse);
      expect(p.vivo!.origen, OrigenJornada.insuficiente);
      expect(p.inicio.value!.errorMarcaciones, isTrue);
      expect(p.inicio.value!.estado, isNull);
    },
  );

  test('distingue sin marcas confirmado de información incompleta', () async {
    final p = _Prueba();
    await p.abrir();
    expect(p.inicio.value!.errorMarcaciones, isFalse);
    expect(p.inicio.value!.estado, EstadoJornadaHoy.sinMarcas);

    p.repo.incompletos.add(ayer);
    await p.refrescar();
    expect(p.inicio.value!.errorMarcaciones, isFalse);
    expect(p.vivo!.origen, OrigenJornada.insuficiente);
    expect(p.inicio.value!.estado, isNull);
  });

  test('una recarga fallida del mismo día conserva lo de hoy', () async {
    final p = _Prueba()
      ..repo.conTramos.add(ayer)
      ..repo.conMarca.add(ayer);
    await p.abrir();
    expect(p.inicio.value!.sinActualizar, isFalse);
    p.repo
      ..falloReporte = _sinRed
      ..falloRegistros = _sinRed;
    await p.refrescar();
    expect(p.dia!.fecha, ayer);
    expect(p.inicio.hasError, isFalse);
    expect(p.inicio.value!.sinActualizar, isTrue);
    expect(p.inicio.value!.errorMarcaciones, isFalse);
    // El contador sigue con el tramo abierto.
    expect(p.vivo!.minutosEn(11 * 60), 210);
    expect(p.vivo!.minutosEn(11 * 60 + 1), 211);

    p.repo
      ..falloReporte = null
      ..falloRegistros = null;
    await p.refrescar();
    expect(p.inicio.value!.sinActualizar, isFalse);
  });

  test('la respuesta de ayer que llega tarde no se usa como hoy', () async {
    final p = _Prueba()..repo.conTramos.add(ayer);
    final deAyer = p.repo.retenidos[ayer] = Completer();
    final deHoy = p.repo.retenidos[hoy] = Completer();
    await p.abrir();
    expect(p.inicio.isLoading, isTrue);
    await p.otroDia();
    deAyer.complete();
    await pumpEventQueue();
    expect(p.dia, isNull);
    expect(p.vivo, isNull);
    expect(p.inicio.isLoading, isTrue);
    expect(p.inicio.hasValue, isFalse);

    p.repo.conTramos.add(hoy);
    deHoy.complete();
    await pumpEventQueue();
    expect(p.dia!.fecha, hoy);
  });

  for (final (nombre, ultimo) in [
    ('mes', DateTime(2026, 11, 30)),
    ('año', DateTime(2026, 12, 31)),
  ]) {
    test('cambio de $nombre: jornada y periodos del día nuevo', () async {
      final siguiente = DateTime(ultimo.year, ultimo.month, ultimo.day + 1);
      final p = _Prueba(
        telefono: DateTime.utc(ultimo.year, ultimo.month, ultimo.day, 15),
      );
      p.repo.conTramos.addAll([ultimo, siguiente]);
      await p.abrir();
      expect(p.dia!.fecha, ultimo);
      await p.otroDia();
      expect(p.dia!.fecha, siguiente);
      expect(p.repo.periodos.last.fin, siguiente);
      expect(
        p.c.read(periodoMesActualProvider),
        PeriodoAsistencia(siguiente, siguiente),
      );

      // Y sin red al cambiar, tampoco queda la anterior.
      p.repo.falloReporte = _sinRed;
      await p.otroDia();
      expect(p.dia, isNull);
    });
  }
}
