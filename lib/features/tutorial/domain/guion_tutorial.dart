import '../../../shared/domain/tutorial/objetivo_tutorial.dart';
import 'paso_tutorial.dart';

/// Se sube solo para que todos vuelvan a ver el tutorial, también quien ya lo
/// vio. No es la versión de la app.
const versionTutorial = 1;

/// Saluda por el primer nombre, como la mascota en Perfil.
String bienvenidaTutorial(String nombre) {
  final primero = nombre.trim().split(' ').first;
  return '¡Hola${primero.isEmpty ? '' : ', $primero'}! ¿Te muestro la app?';
}

/// Los pasos en orden, solo con lo que la persona tiene en su app. Siempre
/// hay al menos dos: preferencias y avisos.
List<PasoTutorial> guionTutorial({
  required bool tieneEmpleado,
  required bool puedeVerVacaciones,
  required bool puedeSolicitar,
  required bool conMascota,
}) => List.unmodifiable([
  if (tieneEmpleado) ...const [
    PasoTutorial(
      ObjetivoTutorial.tarjetaHoy,
      'Aquí ves tus horas y marcas de hoy.',
    ),
    PasoTutorial(
      ObjetivoTutorial.marcarAsistencia,
      'Aquí marcas, con tu huella o rostro.',
    ),
  ],
  if (tieneEmpleado && puedeVerVacaciones)
    const PasoTutorial(
      ObjetivoTutorial.saldoVacaciones,
      'Estos son tus días de vacaciones.',
    ),
  if (tieneEmpleado && puedeSolicitar)
    const PasoTutorial(
      ObjetivoTutorial.solicitarVacaciones,
      'Con el + pides vacaciones.',
    ),
  if (tieneEmpleado)
    const PasoTutorial(
      ObjetivoTutorial.selectorAsistencias,
      'Revisa tu mes día por día.',
    ),
  const PasoTutorial(
    ObjetivoTutorial.preferencias,
    'Activa tu huella o rostro y el modo\u00A0oscuro.',
  ),
  if (conMascota)
    const PasoTutorial(
      ObjetivoTutorial.mascotaFlotante,
      'Tócame para ver tus avisos.',
    )
  else
    const PasoTutorial(
      ObjetivoTutorial.campanaAvisos,
      'Aquí están tus avisos.',
    ),
]);
