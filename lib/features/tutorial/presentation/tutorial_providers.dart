import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/storage/preferences.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../../avisos/presentation/avisos_providers.dart';
import '../data/local_tutorial_repository.dart';
import '../domain/guion_tutorial.dart';
import '../domain/paso_tutorial.dart';
import '../domain/tutorial_repository.dart';

final tutorialRepositoryProvider = Provider<TutorialRepository>(
  (ref) => LocalTutorialRepository(ref.watch(sharedPreferencesProvider)),
);

/// Los pasos de la cuenta que está dentro. Sin sesión, ninguno.
final guionTutorialProvider = Provider.autoDispose<List<PasoTutorial>>((ref) {
  final usuario = ref.watch(authViewModelProvider).value;
  if (usuario == null) return const [];
  return guionTutorial(
    tieneEmpleado: usuario.tieneEmpleado,
    puedeVerVacaciones: usuario.puede(PermisoVacaciones.ver),
    puedeSolicitar: usuario.puede(PermisoVacaciones.crear),
    conMascota: ref.watch(mostrarMascotaProvider),
  );
});
