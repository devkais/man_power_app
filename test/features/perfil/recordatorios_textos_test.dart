import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/asistencias/public/domain.dart';
import 'package:man_power_app/features/perfil/domain/recordatorios.dart';
import 'package:man_power_app/features/perfil/presentation/recordatorios_sync.dart';

void main() {
  test('el recordatorio de entrada sirve para el reloj y el celular', () {
    final avisos = recordatoriosDeJornada(
      const Recordatorios(
        entradaManana: true,
        almuerzo: false,
        estadoVacaciones: false,
      ),
      [
        TramoJornada.fromJson(const {
          'numeroTramo': 1,
          'nombreTramo': 'Mañana',
          'horaInicioEsperada': '07:30',
          'horaFinEsperada': '12:00',
          'minutosEsperados': 270,
          'minutosTrabajados': 0,
          'minutosAtraso': 0,
          'minutosSalidaAnticipada': 0,
          'estado': 'INCOMPLETO',
        }),
      ],
    ).values.nonNulls;
    expect(avisos, isNotEmpty);
    for (final a in avisos) {
      expect(a.cuerpo, 'Entrada 07:30. Recuerda registrar tu asistencia.');
    }
  });
}
