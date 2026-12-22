import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/domain/jornada_en_vivo.dart';

int h(int hora, int min) => hora * 60 + min;

TramoJornada _tramo(
  int n,
  ClockTime ini,
  ClockTime fin, {
  ClockTime? ent,
  ClockTime? sal,
  FuenteMarca? entF,
  FuenteMarca? salF,
  int trabajados = 0,
}) => TramoJornada(
  numero: n,
  nombre: 'Tramo $n',
  inicioEsperado: ini,
  finEsperado: fin,
  entradaRegistrada: ent,
  salidaRegistrada: sal,
  entradaFuente: entF,
  salidaFuente: salF,
  minutosEsperados: 0,
  minutosTrabajados: trabajados,
  minutosAtraso: 0,
  minutosSalidaAnticipada: 0,
  estado: EstadoTramo.incompleto,
);

DiaAsistencia _dia(List<TramoJornada> tramos) => DiaAsistencia(
  fecha: DateTime(2026, 12, 8),
  estado: EstadoAsistencia.enCurso,
  estadoCodigo: 'EN_CURSO',
  tramos: tramos,
);

const _m1 = ClockTime(hour: 7, minute: 30);
const _f1 = ClockTime(hour: 12, minute: 0);
const _m2 = ClockTime(hour: 13, minute: 0);
const _f2 = ClockTime(hour: 16, minute: 30);

Marcacion _marca(
  int hora,
  int min, {
  FuenteMarca fuente = FuenteMarca.movil,
  EstadoMarca? estado = EstadoMarca.valida,
}) => Marcacion(
  instante: DateTime.utc(2026, 12, 8, hora + 4, min),
  fuente: fuente,
  estado: fuente == FuenteMarca.movil ? estado : null,
);

void main() {
  group('jornada oficial', () {
    test('usa los minutos de los tramos que calculó ManPower', () {
      final j = JornadaEnVivo.calcular(
        dia: _dia([
          _tramo(
            1,
            _m1,
            _f1,
            ent: const ClockTime(hour: 7, minute: 25),
            sal: const ClockTime(hour: 12, minute: 3),
            entF: FuenteMarca.biometrico,
            salF: FuenteMarca.movil,
            trabajados: 270, // el servidor acota a su horario
          ),
          _tramo(2, _m2, _f2),
        ]),
        registrosDeHoy: const [],
      );
      expect(j.origen, OrigenJornada.oficial);
      expect(j.minutosEn(h(14, 0)), 270);
      expect(j.esProvisional, isFalse);
      expect(j.tieneTramoAbierto, isFalse);
      expect(j.fuentes.first, FuenteMarca.biometrico);
      expect(j.fuentes[1], FuenteMarca.movil);
      expect(j.marcas, [h(7, 25), h(12, 3), null, null]);
    });

    test(
      'el tramo abierto cuenta en vivo y se identifica como provisional',
      () {
        final j = JornadaEnVivo.calcular(
          dia: _dia([
            _tramo(
              1,
              _m1,
              _f1,
              ent: const ClockTime(hour: 7, minute: 30),
              sal: const ClockTime(hour: 12, minute: 0),
              trabajados: 270,
            ),
            _tramo(2, _m2, _f2, ent: const ClockTime(hour: 13, minute: 5)),
          ]),
          registrosDeHoy: const [],
        );
        expect(j.origen, OrigenJornada.oficial);
        expect(j.tieneTramoAbierto, isTrue);
        expect(j.esProvisional, isTrue);
        expect(j.minutosEn(h(14, 5)), 270 + 60);
        expect(j.minutosEn(h(14, 6)), 270 + 61);
        expect(j.minutosProvisionalesEn(h(14, 5)), 60);
      },
    );

    test('lo oficial manda aunque haya más marcas válidas sin computar', () {
      final j = JornadaEnVivo.calcular(
        dia: _dia([
          _tramo(
            1,
            _m1,
            _f1,
            ent: const ClockTime(hour: 7, minute: 30),
            sal: const ClockTime(hour: 12, minute: 0),
            trabajados: 270,
          ),
        ]),
        // VALIDA anterior a la vigencia: no figura en el reporte.
        registrosDeHoy: [_marca(13, 5)],
        registrosCompletos: true,
      );
      expect(j.origen, OrigenJornada.oficial);
      expect(j.minutosEn(h(15, 0)), 270);
    });

    test('tramos sin ninguna marca no son utilizables', () {
      final dia = _dia([_tramo(1, _m1, _f1), _tramo(2, _m2, _f2)]);
      expect(JornadaEnVivo.tieneTramosOficiales(dia), isFalse);
      final j = JornadaEnVivo.calcular(dia: dia, registrosDeHoy: const []);
      expect(j.origen, OrigenJornada.estimacion);
      expect(j.minutosEn(h(10, 0)), 0);
      expect(j.hayMarcas, isFalse);
    });
  });

  group('estimación', () {
    test('suma reloj, válidas y aprobadas; el tramo abierto va en vivo', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [
          _marca(7, 30, fuente: FuenteMarca.biometrico),
          _marca(12, 0, estado: EstadoMarca.valida),
          _marca(13, 0, estado: EstadoMarca.aprobada),
        ],
        posiciones: 4,
      );
      expect(j.origen, OrigenJornada.estimacion);
      expect(j.marcas, [h(7, 30), h(12, 0), h(13, 0), null]);
      expect(j.fuentes, [
        FuenteMarca.biometrico,
        FuenteMarca.movil,
        FuenteMarca.movil,
        null,
      ]);
      expect(j.minutosEn(h(14, 0)), 270 + 60);
      expect(j.esProvisional, isTrue);
      expect(j.minutosProvisionalesEn(h(14, 0)), 330);
    });

    test('marcar en el reloj y en el celular cuenta como una sola marca', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [
          _marca(7, 30, fuente: FuenteMarca.biometrico),
          _marca(7, 32),
          _marca(12, 0),
          _marca(12, 4, fuente: FuenteMarca.biometrico),
          _marca(13, 0),
          _marca(13, 15), // último minuto de la ventana
        ],
        posiciones: 4,
      );
      // Entrada: la más temprana. Salida: la más tardía.
      expect(j.marcas, [h(7, 30), h(12, 4), h(13, 0), null]);
      expect(j.fuentes.take(2), [
        FuenteMarca.biometrico,
        FuenteMarca.biometrico,
      ]);
      expect(j.registros, hasLength(3));
      expect(j.estado, EstadoJornadaHoy.enJornada);
      expect(j.minutosEn(h(14, 0)), 274 + 60);
    });

    test('fuera de la ventana son marcas distintas', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [_marca(7, 30), _marca(7, 46)],
      );
      expect(j.marcasRegistradas, 2);
      expect(j.minutosEn(h(9, 0)), 16);
    });

    test('una pendiente no arrastra ni reemplaza a la marca válida', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [
          _marca(7, 20, estado: EstadoMarca.pendiente),
          _marca(7, 30),
        ],
      );
      expect(j.marcas.first, h(7, 30));
    });

    test('las pendientes, rechazadas y desconocidas no suman tiempo', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [
          _marca(7, 30),
          _marca(8, 0, estado: EstadoMarca.pendiente),
          _marca(9, 0, estado: EstadoMarca.rechazada),
          _marca(10, 0, estado: EstadoMarca.desconocido),
          _marca(11, 0, fuente: FuenteMarca.desconocida),
        ],
      );
      expect(j.marcasRegistradas, 1);
      expect(j.minutosEn(h(11, 30)), 240);
      expect(j.marcasEnRevision, 1);
    });

    test('sin marcas candidatas el tiempo es cero, no insuficiente', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [_marca(8, 0, estado: EstadoMarca.pendiente)],
      );
      expect(j.origen, OrigenJornada.estimacion);
      expect(j.minutosEn(h(9, 0)), 0);
      expect(j.marcasEnRevision, 1);
      expect(j.estado, EstadoJornadaHoy.sinMarcas);
      expect(j.esEstimada, isFalse);
    });
  });

  group('información insuficiente', () {
    test('registros incompletos: no hay cifra', () {
      final j = JornadaEnVivo.calcular(
        registrosDeHoy: [_marca(7, 30)],
        registrosCompletos: false,
      );
      expect(j.origen, OrigenJornada.insuficiente);
      expect(j.minutosEn(h(9, 0)), isNull);
      expect(j.minutosProvisionalesEn(h(9, 0)), isNull);
      // No saber no es lo mismo que "Sin marcar".
      expect(j.estado, isNull);
    });

    test('registros que no se pudieron leer: no hay cifra', () {
      final j = JornadaEnVivo.calcular(registrosDeHoy: null);
      expect(j.origen, OrigenJornada.insuficiente);
      expect(j.minutosEn(h(9, 0)), isNull);
    });

    test('con tramos oficiales no hacen falta los registros', () {
      final j = JornadaEnVivo.calcular(
        dia: _dia([
          _tramo(
            1,
            _m1,
            _f1,
            ent: const ClockTime(hour: 7, minute: 30),
            sal: const ClockTime(hour: 12, minute: 0),
            trabajados: 270,
          ),
        ]),
        registrosDeHoy: null,
      );
      expect(j.origen, OrigenJornada.oficial);
      expect(j.minutosEn(h(13, 0)), 270);
    });
  });
}
