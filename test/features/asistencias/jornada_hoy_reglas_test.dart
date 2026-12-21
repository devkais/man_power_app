import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/domain/jornada_en_vivo.dart';
import 'package:man_power_app/core/utils/clock_time.dart';

TramoJornada _tramo(int numero, ClockTime inicio, ClockTime fin) =>
    TramoJornada(
      numero: numero,
      nombre: 'Tramo $numero',
      inicioEsperado: inicio,
      finEsperado: fin,
      minutosEsperados: 0,
      minutosTrabajados: 0,
      minutosAtraso: 0,
      minutosSalidaAnticipada: 0,
      estado: EstadoTramo.completo,
    );

void main() {
  final tramos = [
    _tramo(
      1,
      const ClockTime(hour: 7, minute: 30),
      const ClockTime(hour: 12, minute: 0),
    ),
    _tramo(
      2,
      const ClockTime(hour: 13, minute: 0),
      const ClockTime(hour: 16, minute: 30),
    ),
  ];

  group('minutosRequeridos', () {
    test('usa los minutos exigibles que informa la API', () {
      expect(minutosRequeridos(exigibles: 450, tramos: tramos), 450);
    });

    test('sin exigibles, suma la duración de los tramos', () {
      expect(minutosRequeridos(exigibles: 0, tramos: tramos), 270 + 210);
    });

    test('sin exigibles ni tramos, 8 horas', () {
      expect(minutosRequeridos(exigibles: 0, tramos: const []), 480);
    });
  });

  test(
    'marcasEsperadas: entrada y salida de cada tramo; la entrada del día manda',
    () {
      expect(marcasEsperadas(tramos), [450, 720, 780, 990]);
      expect(
        marcasEsperadas(
          tramos,
          entradaEsperada: const ClockTime(hour: 8, minute: 0),
        ),
        [480, 720, 780, 990],
      );
      expect(marcasEsperadas(const []), isEmpty);
    },
  );

  test('EstadoJornadaHoy según las marcas registradas', () {
    expect(EstadoJornadaHoy.de(const [null, null]), EstadoJornadaHoy.sinMarcas);
    expect(
      EstadoJornadaHoy.de(const [450, null, null, null]),
      EstadoJornadaHoy.enJornada,
    );
    expect(
      EstadoJornadaHoy.de(const [450, 720, null, null]),
      EstadoJornadaHoy.enPausa,
    );
    expect(
      EstadoJornadaHoy.de(const [450, 720, 780, 990]),
      EstadoJornadaHoy.completa,
    );
  });
}
