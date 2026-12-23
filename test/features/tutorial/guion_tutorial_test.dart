import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/tutorial/domain/guion_tutorial.dart';
import 'package:man_power_app/shared/domain/tutorial/objetivo_tutorial.dart';

List<ObjetivoTutorial> _objetivos({
  bool tieneEmpleado = true,
  bool puedeVerVacaciones = true,
  bool puedeSolicitar = true,
  bool conMascota = true,
}) => [
  for (final p in guionTutorial(
    tieneEmpleado: tieneEmpleado,
    puedeVerVacaciones: puedeVerVacaciones,
    puedeSolicitar: puedeSolicitar,
    conMascota: conMascota,
  ))
    p.objetivo,
];

void main() {
  const completo = [
    ObjetivoTutorial.tarjetaHoy,
    ObjetivoTutorial.marcarAsistencia,
    ObjetivoTutorial.saldoVacaciones,
    ObjetivoTutorial.solicitarVacaciones,
    ObjetivoTutorial.selectorAsistencias,
    ObjetivoTutorial.preferencias,
    ObjetivoTutorial.mascotaFlotante,
  ];

  test('con todo, son siete pasos en orden', () {
    expect(_objetivos(), completo);
  });

  test('sin empleado solo quedan preferencias y avisos', () {
    expect(_objetivos(tieneEmpleado: false), [
      ObjetivoTutorial.preferencias,
      ObjetivoTutorial.mascotaFlotante,
    ]);
  });

  test('no enseña lo que la persona no tiene permitido', () {
    expect(
      _objetivos(puedeSolicitar: false),
      [...completo]..remove(ObjetivoTutorial.solicitarVacaciones),
    );
    expect(
      _objetivos(puedeVerVacaciones: false),
      [...completo]..remove(ObjetivoTutorial.saldoVacaciones),
    );
  });

  test('con la mascota apagada termina en la campana', () {
    expect(_objetivos(conMascota: false), [
      ...completo.take(6),
      ObjetivoTutorial.campanaAvisos,
    ]);
  });

  test('saluda por el primer nombre, si lo hay', () {
    expect(bienvenidaTutorial(' Jairo Luis '), contains('¡Hola, Jairo!'));
    expect(bienvenidaTutorial(' '), startsWith('¡Hola! '));
  });
}
