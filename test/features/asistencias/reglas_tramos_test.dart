import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/core/utils/clock_time.dart';

TramoJornada _tramo(
  int numero,
  ClockTime inicio,
  ClockTime fin, {
  ClockTime? entrada,
  ClockTime? salida,
}) => TramoJornada(
  numero: numero,
  nombre: 'Tramo $numero',
  inicioEsperado: inicio,
  finEsperado: fin,
  entradaRegistrada: entrada,
  salidaRegistrada: salida,
  minutosEsperados: 0,
  minutosTrabajados: 0,
  minutosAtraso: 0,
  minutosSalidaAnticipada: 0,
  estado: EstadoTramo.completo,
);

void main() {
  const h0800 = ClockTime(hour: 8, minute: 0);
  const h1200 = ClockTime(hour: 12, minute: 0);
  const h1300 = ClockTime(hour: 13, minute: 0);
  const h1700 = ClockTime(hour: 17, minute: 0);

  group('pausaEntreTramos', () {
    test('es el hueco entre el primer y el segundo tramo', () {
      expect(
        pausaEntreTramos([_tramo(1, h0800, h1200), _tramo(2, h1300, h1700)]),
        (h1200, h1300),
      );
    });

    test('no hay pausa con un solo tramo o con tramos seguidos', () {
      expect(pausaEntreTramos([_tramo(1, h0800, h1200)]), isNull);
      expect(
        pausaEntreTramos([_tramo(1, h0800, h1200), _tramo(2, h1200, h1700)]),
        isNull,
      );
    });
  });

  test('marcasFaltantes cuenta entradas y salidas sin registrar', () {
    expect(
      marcasFaltantes([
        _tramo(1, h0800, h1200, entrada: h0800, salida: h1200),
        _tramo(2, h1300, h1700, entrada: h1300),
        _tramo(3, h1300, h1700),
      ]),
      3,
    );
  });
}
