import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/domain/registros_periodo.dart';

Map<String, dynamic> _json(String ruta) => jsonDecode(
  File('test/support/contrato/asistencias/$ruta.json').readAsStringSync(),
) as Map<String, dynamic>;

Map<String, dynamic> _marca({
  String instante = '2026-12-08T12:00:00.000Z',
  Object? fuente = 'MOVIL',
  Object? estado = 'VALIDA',
  List<String> motivos = const [],
}) => {
  'fechaMarcacion': instante,
  'fuente': fuente,
  'dispositivo': null,
  'sucursal': 'Sucursal Centro',
  'estado': estado,
  'motivos': motivos,
};

Map<String, dynamic> _tramo(Map<String, dynamic> extra) => {
  'numeroTramo': 1,
  'nombreTramo': 'Mañana',
  'horaInicioEsperada': '07:30',
  'horaFinEsperada': '12:00:00',
  'entradaRegistrada': null,
  'salidaRegistrada': null,
  'minutosEsperados': 270,
  'minutosTrabajados': 0,
  'minutosAtraso': 0,
  'minutosSalidaAnticipada': 0,
  'estado': 'INCOMPLETO',
  ...extra,
};

PaginaMarcaciones _pagina(
  int page,
  int total,
  List<Marcacion> data, {
  int? totalPages,
}) => PaginaMarcaciones(
  data: data,
  total: total,
  page: page,
  limit: 100,
  totalPages: totalPages ?? (total / 100).ceil(),
);

Marcacion _m(int dia, int hora, [int minuto = 0]) => Marcacion(
  instante: DateTime.utc(2026, 12, dia, hora + 4, minuto),
  fuente: FuenteMarca.movil,
  estado: EstadoMarca.valida,
);

void main() {
  group('Marcacion', () {
    test('lee fuente, estado, sucursal y motivos del contrato nuevo', () {
      final datos = _json('marcaciones_mixtas')['data'] as List<dynamic>;
      final movil = Marcacion.fromJson(datos.first as Map<String, dynamic>);
      final reloj = Marcacion.fromJson(datos.last as Map<String, dynamic>);
      expect(movil.fuente, FuenteMarca.movil);
      expect(movil.estado, EstadoMarca.pendiente);
      expect(movil.etiquetaEstado, 'En revisión');
      expect(movil.sucursal, 'Sucursal Centro');
      expect(movil.motivos, ['PRECISION_BAJA']);
      expect(movil.candidataParaEstimacion, isFalse);
      expect(reloj.fuente, FuenteMarca.biometrico);
      expect(reloj.estado, isNull);
      expect(reloj.etiquetaEstado, isNull);
      expect(reloj.dispositivo, 'Recepción');
      expect(reloj.candidataParaEstimacion, isTrue);
    });

    test('el contrato original (solo fecha y dispositivo) es biométrico', () {
      final m = Marcacion.fromJson({
        'fechaMarcacion': '2026-12-08T12:00:00.000Z',
        'dispositivo': 'Recepción',
      });
      expect(m.fuente, FuenteMarca.biometrico);
      expect(m.estado, isNull);
      expect(m.motivos, isEmpty);
      expect(m.candidataParaEstimacion, isTrue);
      expect(m.fecha, DateTime(2026, 12, 8, 8));
    });

    test('fuente o estado desconocidos se representan de forma segura', () {
      final f = Marcacion.fromJson(_marca(fuente: 'QR'));
      expect(f.fuente, FuenteMarca.desconocida);
      expect(f.fuenteCodigo, 'QR');
      expect(f.candidataParaEstimacion, isFalse);
      final e = Marcacion.fromJson(_marca(estado: 'EN_AUDITORIA'));
      expect(e.estado, EstadoMarca.desconocido);
      expect(e.etiquetaEstado, 'EN_AUDITORIA');
      expect(e.candidataParaEstimacion, isFalse);
    });

    test(
      'solo cuentan para estimar el reloj y las móviles válidas o aprobadas',
      () {
        bool candidata(String estado) =>
            Marcacion.fromJson(_marca(estado: estado)).candidataParaEstimacion;
        expect(candidata('VALIDA'), isTrue);
        expect(candidata('APROBADA'), isTrue);
        expect(candidata('PENDIENTE'), isFalse);
        expect(candidata('RECHAZADA'), isFalse);
        expect(candidata('OTRA'), isFalse);
        expect(
          Marcacion.fromJson(_marca(fuente: 'MANUAL')).candidataParaEstimacion,
          isFalse,
        );
      },
    );

    test('conserva el instante con toda su precisión', () {
      final m = Marcacion.fromJson(
        _marca(instante: '2026-12-08T12:00:07.123Z'),
      );
      expect(m.instante, DateTime.utc(2026, 12, 8, 12, 0, 7, 123));
      expect(m.fecha, DateTime(2026, 12, 8, 8, 0, 7));
    });
  });

  group('horas de los contratos', () {
    test('HH:mm, HH:mm:ss, ISO con Z y con desplazamiento van a Bolivia', () {
      const ocho = ClockTime(hour: 8, minute: 0);
      expect(BusinessClock.parseTime('08:00'), ocho);
      expect(BusinessClock.parseTime('08:00:00'), ocho);
      expect(BusinessClock.parseTime('2026-12-11T12:00:00Z'), ocho);
      expect(BusinessClock.parseTime('2026-12-11T12:00:00.000Z'), ocho);
      expect(BusinessClock.parseTime('2026-12-11T08:00:00-04:00'), ocho);
      expect(BusinessClock.parseTime('2026-12-11T09:00:00-03:00'), ocho);
      expect(BusinessClock.parseTime('2026-12-11T14:00:00+02:00'), ocho);
    });

    test('null o vacío es un dato no disponible', () {
      expect(BusinessClock.parseTimeOrNull(null), isNull);
      expect(BusinessClock.parseTimeOrNull(''), isNull);
    });

    test('un formato inválido es un error controlado', () {
      for (final malo in [
        '8am',
        '25:00',
        '08:61',
        'hoy',
        '2026-12-11T12:00:00',
      ]) {
        expect(
          () => BusinessClock.parseTime(malo),
          throwsA(isA<FormatException>()),
          reason: malo,
        );
      }
    });

    test('un tramo acepta horas locales o instantes ISO', () {
      final t = TramoJornada.fromJson(
        _tramo({
          'entradaRegistrada': '2026-12-11T11:58:00.000Z',
          'salidaRegistrada': '12:03:10',
        }),
      );
      expect(t.entradaRegistrada, const ClockTime(hour: 7, minute: 58));
      expect(t.salidaRegistrada, const ClockTime(hour: 12, minute: 3));
      expect(t.finEsperado, const ClockTime(hour: 12, minute: 0));
    });
  });

  group('TramoJornada', () {
    test('lee la fuente de la entrada y de la salida', () {
      final t = TramoJornada.fromJson(
        _tramo({
          'entradaRegistrada': '07:58',
          'salidaRegistrada': '12:03',
          'entradaFuente': 'MOVIL',
          'salidaFuente': 'MANUAL',
        }),
      );
      expect(t.entradaFuente, FuenteMarca.movil);
      expect(t.salidaFuente, FuenteMarca.manual);
    });

    test('sin marca no hay fuente; sin el campo (original) es biométrico', () {
      final original = TramoJornada.fromJson(
        _tramo({'entradaRegistrada': '07:58'}),
      );
      expect(original.entradaFuente, FuenteMarca.biometrico);
      expect(original.salidaFuente, isNull);
      final nuevo = TramoJornada.fromJson(
        _tramo({'entradaFuente': null, 'salidaFuente': 'BIOMETRICO'}),
      );
      expect(nuevo.entradaFuente, isNull);
      expect(nuevo.salidaFuente, isNull);
      final rara = TramoJornada.fromJson(
        _tramo({'entradaRegistrada': '07:58', 'entradaFuente': 'QR'}),
      );
      expect(rara.entradaFuente, FuenteMarca.desconocida);
    });
  });

  group('ReporteAsistencias', () {
    test('marcasPendientes: el contrato nuevo la informa; el original no', () {
      expect(
        ReporteAsistencias.fromJson(_json('reporte_actualizado'))
            .marcasPendientes,
        0,
      );
      expect(
        ReporteAsistencias.fromJson(_json('reporte_original')).marcasPendientes,
        isNull,
      );
    });

    test('el reporte actualizado lee los tramos con sus fuentes', () {
      final r = ReporteAsistencias.fromJson(_json('reporte_actualizado'));
      final t = r.dias.single.tramos.single;
      expect(t.entradaFuente, FuenteMarca.manual);
      expect(t.salidaFuente, FuenteMarca.biometrico);
      expect(t.entradaRegistrada, isNotNull);
    });

    test(
      'dispositivoVinculado=false no se interpreta como sin marcaciones',
      () {
        final json = _json('reporte_actualizado')
          ..['dispositivoVinculado'] = false;
        final r = ReporteAsistencias.fromJson(json);
        expect(r.dispositivoVinculado, isFalse);
        expect(r.dias.single.tramos.single.entradaRegistrada, isNotNull);
        expect(r.dias.single.cantidadMarcaciones, greaterThan(0));
      },
    );
  });

  group('ResumenAsistencias', () {
    test('conserva la identidad del contrato original', () {
      final r = ReporteAsistencias.fromJson(_json('reporte_original')).resumen;
      expect(r.empleadoId, 118);
      expect(r.nombre, isNotEmpty);
      expect(r.apellido, isNotEmpty);
      expect(r.ci, isNotEmpty);
    });

    test('el contrato nuevo puede no traerla', () {
      final r = ReporteAsistencias.fromJson(_json('reporte_actualizado'))
          .resumen;
      expect(r.empleadoId, isNull);
      expect(r.nombre, isNull);
      expect(r.apellido, isNull);
      expect(r.ci, isNull);
    });
  });

  group('instantes de la jornada', () {
    DiaAsistencia dia(Object? entrada) {
      final json = _json('reporte_actualizado');
      final d = (json['dias'] as List<dynamic>).single as Map<String, dynamic>;
      return DiaAsistencia.fromJson({...d, 'entradaRegistrada': entrada});
    }

    test('Z y desplazamiento explícito se convierten a Bolivia', () {
      final ocho = DateTime(2026, 12, 8, 8);
      expect(dia('2026-12-08T12:00:00.000Z').entradaRegistrada, ocho);
      expect(dia('2026-12-08T14:00:00+02:00').entradaRegistrada, ocho);
      // La medianoche de Bolivia manda, no la de UTC.
      expect(
        dia('2026-12-09T03:59:00Z').entradaRegistrada,
        DateTime(2026, 12, 8, 23, 59),
      );
    });

    test('null es no disponible; sin zona es un error, no hora local', () {
      expect(dia(null).entradaRegistrada, isNull);
      expect(() => dia('2026-12-08T12:00:00'), throwsFormatException);
      expect(() => dia('ayer'), throwsFormatException);
    });
  });

  test('los últimos 14 días van por calendario', () {
    final p = PeriodoAsistencia.ultimosDias(DateTime(2026, 11, 5, 18, 30), 14);
    expect(p.inicio, DateTime(2026, 10, 23));
    expect(p.fin, DateTime(2026, 11, 5));
  });

  group('RegistrosPeriodo.consolidar', () {
    final dia8 = PeriodoAsistencia(
      DateTime(2026, 12, 8),
      DateTime(2026, 12, 8),
    );

    test('reúne las páginas, ordena por instante y queda completo', () {
      final r = RegistrosPeriodo.consolidar(dia8, [
        _pagina(1, 3, [_m(8, 7), _m(8, 9)], totalPages: 2),
        _pagina(2, 3, [_m(8, 8)], totalPages: 2),
      ]);
      expect(r.completo, isTrue);
      expect(r.marcas.map((m) => m.fecha.hour), [9, 8, 7]);
      expect(r.total, 3);
    });

    test('un periodo vacío está completo', () {
      final r = RegistrosPeriodo.consolidar(dia8, [
        _pagina(1, 0, const [], totalPages: 0),
      ]);
      expect(r.completo, isTrue);
      expect(r.marcas, isEmpty);
    });

    test('faltan páginas: incompleto', () {
      final r = RegistrosPeriodo.consolidar(dia8, [
        _pagina(1, 150, [_m(8, 7)], totalPages: 2),
      ]);
      expect(r.completo, isFalse);
    });

    test('páginas con totales distintos o desordenadas: incompleto', () {
      expect(
        RegistrosPeriodo.consolidar(dia8, [
          _pagina(1, 2, [_m(8, 7)], totalPages: 2),
          _pagina(2, 3, [_m(8, 8)], totalPages: 2),
        ]).completo,
        isFalse,
      );
      expect(
        RegistrosPeriodo.consolidar(dia8, [
          _pagina(1, 2, [_m(8, 7)], totalPages: 2),
          _pagina(1, 2, [_m(8, 8)], totalPages: 2),
        ]).completo,
        isFalse,
      );
    });

    test('marcas de fuera del periodo: se descartan y queda incompleto', () {
      final r = RegistrosPeriodo.consolidar(dia8, [
        _pagina(1, 2, [_m(8, 7), _m(9, 7)]),
      ]);
      expect(r.completo, isFalse);
      expect(r.marcas, hasLength(1));
    });

    test('una marca repetida entre páginas no se duplica: incompleto', () {
      // Total coherente (3), pero la página 2 repite la última de la 1: hay
      // otra marca que no llegó.
      final r = RegistrosPeriodo.consolidar(dia8, [
        _pagina(1, 3, [_m(8, 9), _m(8, 8)], totalPages: 2),
        _pagina(2, 3, [_m(8, 8)], totalPages: 2),
      ]);
      expect(r.completo, isFalse);
      expect(r.marcas.map((m) => m.fecha.hour), [9, 8]);
      expect(r.inconsistencias.single, contains('se repiten entre páginas'));
    });

    test('menos marcas que el total informado: incompleto', () {
      expect(
        RegistrosPeriodo.consolidar(dia8, [
          _pagina(1, 5, [_m(8, 7)]),
        ]).completo,
        isFalse,
      );
    });
  });
}
