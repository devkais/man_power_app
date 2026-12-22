import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/core/utils/server_clock.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/marcacion_movil/domain/contexto_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/desafio_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/evaluacion_geocerca.dart';
import 'package:man_power_app/features/marcacion_movil/domain/geocerca.dart';
import 'package:man_power_app/features/marcacion_movil/domain/resultado_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/servicios_marcacion.dart';
import 'package:man_power_app/features/marcacion_movil/domain/ubicacion_marcacion.dart';

import '../../support/reloj_negocio.dart';

/// Grados de latitud equivalentes a [metros].
double grados(double metros) => metros / 6371000 * 180 / math.pi;

final ahora = DateTime.utc(2026, 12, 11, 12);

MomentoTelefono momento(DateTime utc, [Duration crono = Duration.zero]) =>
    MomentoTelefono(utc: utc, monotonico: crono);

UbicacionMarcacion posicion({
  double latitud = -17.7833,
  double longitud = -63.1821,
  double precision = 10,
  Duration edad = Duration.zero,
  Duration alRecibir = Duration.zero,
}) => UbicacionMarcacion(
  latitud: latitud,
  longitud: longitud,
  precisionMetros: precision,
  recibidaEn: momento(ahora.subtract(edad)),
  edadAlRecibir: alRecibir,
  simulada: false,
);

Geocerca sucursal(
  String nombre, {
  double metrosAlNorte = 0,
  double radio = 50,
  double precisionMaxima = 50,
}) => Geocerca(
  nombre: nombre,
  latitud: -17.7833 + grados(metrosAlNorte),
  longitud: -63.1821,
  radioMetros: radio,
  precisionMaximaMetros: precisionMaxima,
);

void main() {
  group('decisión de geocerca (radio 50, precisión máxima 50)', () {
    for (final (distancia, precision, esperado) in [
      (20.0, 5.0, DecisionGeocerca.permitir),
      (48.0, 8.0, DecisionGeocerca.permitir),
      (50.0, 10.0, DecisionGeocerca.permitir),
      (55.0, 10.0, DecisionGeocerca.advertir),
      (70.0, 20.0, DecisionGeocerca.advertir),
      (71.0, 20.0, DecisionGeocerca.bloquear),
      (30.0, 80.0, DecisionGeocerca.advertir),
      (420.0, 15.0, DecisionGeocerca.bloquear),
    ]) {
      test('$distancia m ± $precision m → ${esperado.name}', () {
        expect(
          decidirGeocerca(
            distancia: distancia,
            precision: precision,
            radio: 50,
            precisionMaxima: 50,
          ),
          esperado,
        );
      });
    }

    test('usa los valores configurados, no 50 m fijos', () {
      DecisionGeocerca decidir(double radio, double maxima) => decidirGeocerca(
        distancia: 90,
        precision: 25,
        radio: radio,
        precisionMaxima: maxima,
      );
      expect(decidir(50, 50), DecisionGeocerca.bloquear);
      expect(decidir(100, 50), DecisionGeocerca.permitir);
      expect(decidir(100, 20), DecisionGeocerca.advertir);
    });
  });

  test('bordes exactos: igual al límite nunca empeora la decisión', () {
    DecisionGeocerca d(double distancia, double precision) => decidirGeocerca(
      distancia: distancia,
      precision: precision,
      radio: 50,
      precisionMaxima: 50,
    );
    expect(d(50, 50), DecisionGeocerca.permitir);
    expect(d(50.001, 50), DecisionGeocerca.advertir);
    expect(d(50, 50.001), DecisionGeocerca.advertir);
    expect(d(60.1, 10.1), DecisionGeocerca.advertir);
    expect(d(60.102, 10.1), DecisionGeocerca.bloquear);
    expect(d(50, 0), DecisionGeocerca.permitir);
    expect(d(50.001, 0), DecisionGeocerca.bloquear);
  });

  group('evaluación por sucursales', () {
    test('Haversine', () {
      expect(distanciaMetros(0, 0, grados(100), 0), closeTo(100, 1e-6));
      expect(
        distanciaMetros(-17.7833, -63.1821, -17.7502, -63.1704),
        closeTo(3883, 5),
      );
    });

    test('elige la más cercana y aplica su radio', () {
      final r = evaluarGeocercas([
        sucursal('Norte', metrosAlNorte: 3000, radio: 5000),
        sucursal('Centro', metrosAlNorte: 100, radio: 40),
      ], posicion())!;
      // Aunque Norte «cubriría» la posición, decide la más cercana.
      expect(r.geocerca.nombre, 'Centro');
      expect(r.distancia, closeTo(100, 0.01));
      expect(r.decision, DecisionGeocerca.bloquear);
    });

    test('sucursales muy cercanas entre sí', () {
      final r = evaluarGeocercas([
        sucursal('A', metrosAlNorte: 12),
        sucursal('B', metrosAlNorte: -8),
      ], posicion())!;
      expect(r.geocerca.nombre, 'B');
      expect(r.decision, DecisionGeocerca.permitir);
    });

    test('sin geocercas o mal configuradas no hay dónde marcar', () {
      expect(evaluarGeocercas(const [], posicion()), isNull);
      expect(evaluarGeocercas([sucursal('X', radio: -1)], posicion()), isNull);
    });

    test('radio 0: se evalúa como el servidor, no se salta a otra', () {
      final r = evaluarGeocercas([
        sucursal('Cero', metrosAlNorte: 30, radio: 0),
        sucursal('Lejana', metrosAlNorte: 40),
      ], posicion())!;
      expect(r.geocerca.nombre, 'Cero');
      expect(r.decision, DecisionGeocerca.bloquear);
    });
  });

  group('ubicación', () {
    List<ProblemaUbicacion> problemas(UbicacionMarcacion u) =>
        u.problemas(momento(ahora));

    test('válida', () => expect(problemas(posicion()), isEmpty));

    test('coordenadas inválidas', () {
      for (final u in [
        posicion(latitud: 91),
        posicion(longitud: -181),
        posicion(latitud: double.nan),
      ]) {
        expect(problemas(u), [ProblemaUbicacion.coordenadasInvalidas]);
      }
    });

    test('precisión negativa o fuera del contrato', () {
      for (final p in [-1.0, 100001.0, double.infinity]) {
        expect(problemas(posicion(precision: p)), [
          ProblemaUbicacion.precisionInvalida,
        ]);
      }
    });

    test('antigua, también si el reloj del teléfono retrocedió', () {
      expect(problemas(posicion(edad: antiguedadMaximaUbicacion)), isEmpty);
      for (final edad in [
        const Duration(seconds: 31),
        const Duration(minutes: -2),
      ]) {
        expect(problemas(posicion(edad: edad)), [ProblemaUbicacion.antigua]);
      }
    });
  });

  group('antigüedad de la posición', () {
    test('la guardada en caché es antigua aunque se reciba ahora', () {
      expect(
        posicion(alRecibir: const Duration(minutes: 2))
            .problemas(momento(ahora)),
        [ProblemaUbicacion.antigua],
      );
    });

    test('suma la edad que traía y el tiempo en la app', () {
      final u = posicion(
        alRecibir: const Duration(seconds: 20),
        edad: const Duration(seconds: 11),
      );
      expect(u.edad(momento(ahora)), const Duration(seconds: 31));
      expect(u.problemas(momento(ahora)), [ProblemaUbicacion.antigua]);
    });

    test('hora del teléfono atrasada: cuenta el cronómetro', () {
      // Pasaron 40 s, pero la hora del teléfono dice que solo 5.
      final u = posicion(edad: const Duration(seconds: 5));
      expect(u.problemas(momento(ahora, const Duration(seconds: 40))), [
        ProblemaUbicacion.antigua,
      ]);
    });

    test('teléfono suspendido (cronómetro detenido): cuenta la hora', () {
      final u = posicion(edad: const Duration(minutes: 5));
      expect(u.problemas(momento(ahora)), [ProblemaUbicacion.antigua]);
    });
  });

  test('RelojDeNegocio: la hora del teléfono nunca se corrige', () {
    final prueba = RelojDePrueba.instalar(
      telefono: ahora.add(const Duration(minutes: 10)),
    );
    prueba.reloj.acceptSample(
      serverUtc: ahora,
      latency: Duration.zero,
      source: ServerTimeSource.context,
    );
    const reloj = RelojDeNegocio();
    expect(reloj.sincronizado, isTrue);
    expect(reloj.servidorUtc(), ahora);
    expect(reloj.momento().utc, ahora.add(const Duration(minutes: 10)));
    expect(reloj.momento().monotonico, greaterThanOrEqualTo(Duration.zero));
  });

  group('contexto', () {
    Map<String, dynamic> json([Map<String, dynamic> extra = const {}]) => {
      'horaServidor': '2026-12-11T11:58:03.000Z',
      'habilitada': true,
      'geocercas': [
        {
          'sucursalId': 3,
          'nombre': 'Sucursal Centro',
          'latitud': -17.7833,
          'longitud': -63.1821,
          'radioMetros': 80,
          'precisionMaximaMetros': 30,
        },
      ],
      'biometriaRequerida': 'NINGUNA',
      'horarioHoy': [
        {'horaInicio': '08:00', 'horaFin': '12:00'},
      ],
      'ultimaMarca': null,
      ...extra,
    };

    test('lee los campos del contrato', () {
      final c = ContextoMarcacion.fromJson(json());
      expect(c.horaServidor, DateTime.utc(2026, 12, 11, 11, 58, 3));
      expect(c.habilitada, isTrue);
      expect(c.geocercas.single.radioMetros, 80);
      expect(c.geocercas.single.precisionMaximaMetros, 30);
      expect(c.requiereBiometria, isFalse);
      expect(c.horarioHoy.single.inicio, const ClockTime(hour: 8, minute: 0));
      expect(c.ultimaMarca, isNull);
    });

    test('última marca del reloj, sin estado', () {
      final c = ContextoMarcacion.fromJson(
        json({
          'ultimaMarca': {
            'fechaMarcacion': '2026-12-11T11:55:00.000Z',
            'fuente': 'BIOMETRICO',
            'estado': null,
          },
        }),
      );
      expect(c.ultimaMarca!.fuente, FuenteMarca.biometrico);
      expect(c.ultimaMarca!.estado, isNull);
    });

    test('conserva valores desconocidos', () {
      final c = ContextoMarcacion.fromJson(
        json({
          'biometriaRequerida': 'REMOTA',
          'horarioHoy': [
            {'horaInicio': '??', 'horaFin': '12:00'},
          ],
          'ultimaMarca': {
            'fechaMarcacion': '2026-12-11T11:55:00.000Z',
            'fuente': 'RELOJ_NUEVO',
            'estado': 'EN_AUDITORIA',
          },
        }),
      );
      expect(c.biometria, BiometriaRequerida.desconocida);
      expect(c.biometriaCodigo, 'REMOTA');
      expect(c.requiereBiometria, isTrue);
      expect(c.horarioHoy, isEmpty);
      expect(c.ultimaMarca!.fuenteCodigo, 'RELOJ_NUEVO');
      expect(c.ultimaMarca!.estadoCodigo, 'EN_AUDITORIA');
      expect(c.ultimaMarca!.estado, EstadoMarca.desconocido);
    });

    test('una sucursal sin radio o precisión no impide usar las demás', () {
      final buena = (json()['geocercas'] as List).single as Map;
      final c = ContextoMarcacion.fromJson(
        json({
          'geocercas': [
            {...buena, 'radioMetros': null},
            {...buena}..remove('precisionMaximaMetros'),
            {...buena, 'latitud': '-17.7'},
            {...buena, 'longitud': 181},
            {...buena, 'nombre': 'Buena', 'radioMetros': 62.5},
          ].map(Map<String, dynamic>.from).toList(),
        }),
      );
      expect(c.geocercas.single.nombre, 'Buena');
      expect(c.geocercas.single.radioMetros, 62.5);
    });

    test('sin habilitada ni horario no se asume nada', () {
      final c = ContextoMarcacion.fromJson(
        json()
          ..remove('habilitada')
          ..['horarioHoy'] = <dynamic>[],
      );
      expect(c.habilitada, isFalse);
      expect(c.horarioHoy, isEmpty);
    });
  });

  test('desafío: vence según la hora del servidor', () {
    final d = DesafioMarcacion.fromJson({
      'nonce': 'n',
      'expiraEn': '2026-12-11T11:59:03.000Z',
    });
    expect(DesafioMarcacion.vigencia, const Duration(seconds: 60));
    expect(d.vencido(DateTime.utc(2026, 12, 11, 11, 59, 2)), isFalse);
    expect(d.vencido(DateTime.utc(2026, 12, 11, 11, 59, 3)), isTrue);
  });

  test('resultado: conserva estado y motivos desconocidos', () {
    final r = ResultadoMarcacion.fromJson({
      'id': 'a',
      'estado': 'EN_AUDITORIA',
      'fechaMarcacion': '2026-12-11T11:58:03.000Z',
      'sucursal': null,
      'sucursalId': null,
      'distanciaMetros': null,
      'radioMetros': null,
      'motivos': ['MOTIVO_NUEVO'],
      'mensaje': 'En auditoría',
    });
    expect(r.estado, EstadoMarca.desconocido);
    expect(r.estadoCodigo, 'EN_AUDITORIA');
    expect(r.motivos, ['MOTIVO_NUEVO']);
    expect(textoMotivoMarca(r.motivos.single), 'MOTIVO_NUEVO');
    expect(r.mensaje, 'En auditoría');
  });

  test('errores HTTP → errores tipados', () {
    ErrorMarcacion de(int http, [String? codigo]) =>
        ErrorMarcacion.desdeRespuesta(estadoHttp: http, codigo: codigo);
    expect(de(409, 'NONCE_USADO_O_VENCIDO'), isA<NonceUsadoOVencido>());
    expect(de(429, 'MARCA_MUY_SEGUIDA'), isA<MarcaMuySeguida>());
    expect(de(403, 'MARCACION_DESHABILITADA'), isA<MarcacionDeshabilitada>());
    expect(de(403, 'FIRMA_INVALIDA'), isA<FirmaInvalida>());
    for (final (http, codigo, motivo) in [
      (401, 'EQUIPO_BLOQUEADO', MotivoEquipo.bloqueado),
      (403, 'EQUIPO_REQUERIDO', MotivoEquipo.requerido),
      (409, 'EQUIPO_NO_COINCIDE', MotivoEquipo.noCoincide),
    ]) {
      expect((de(http, codigo) as EquipoNoAutorizado).motivo, motivo);
    }
    expect(de(502), isA<SinRespuestaConcluyente>());
    expect(de(408), isA<SinRespuestaConcluyente>());
    // Límite general de peticiones: concluyente, no se guardó.
    expect(de(429), isA<MarcacionRechazadaPorServidor>());
    expect(
      ErrorMarcacion.desdeRespuesta(
        estadoHttp: 429,
        codigo: 'MARCA_MUY_SEGUIDA',
        mensaje: 'Demasiados intentos.',
      ).message,
      'Ya registraste una marca hace un momento.',
    );
    expect(
      de(401, 'EQUIPO_BLOQUEADO').message,
      'Este celular ya no está habilitado. Contacta a RRHH.',
    );
    final otro = de(403, 'EMPLEADO_NO_VINCULADO');
    expect(
      (otro as MarcacionRechazadaPorServidor).codigo,
      'EMPLEADO_NO_VINCULADO',
    );
    expect(de(400), isA<MarcacionRechazadaPorServidor>());
  });
}
