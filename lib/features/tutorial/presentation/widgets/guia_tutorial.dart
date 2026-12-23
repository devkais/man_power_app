import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../../shared/presentation/mascota/mascota_avatar.dart';
import '../tutorial_state.dart';
import '../tutorial_view_model.dart';
import 'foco_tutorial.dart';
import 'nube_tutorial.dart';

/// La mascota explicando [estado] junto a [foco]. Dónde está cada cosa lo mide
/// `app/tutorial/`.
class GuiaTutorial extends ConsumerWidget {
  const GuiaTutorial({
    super.key,
    required this.estado,
    required this.foco,
    required this.radio,
    required this.semilla,
    required this.abrirAvisos,
  });

  /// `TutorialBienvenida` o `TutorialEnPaso`.
  final TutorialState estado;
  final Rect foco;
  final double radio;
  final String semilla;

  /// La mascota dice «Tócame»: tocarla termina y abre los avisos.
  final VoidCallback abrirAvisos;

  /// Alto que necesita la mascota con su globo.
  static double altoNube(BuildContext context) => NubeTutorial.alto(context);

  static GestoMascota gestoDe(ObjetivoTutorial objetivo) => switch (objetivo) {
    ObjetivoTutorial.tarjetaHoy ||
    ObjetivoTutorial.preferencias => GestoMascota.guino,
    ObjetivoTutorial.marcarAsistencia ||
    ObjetivoTutorial.solicitarVacaciones => GestoMascota.feliz,
    ObjetivoTutorial.saldoVacaciones => GestoMascota.sorprendida,
    ObjetivoTutorial.selectorAsistencias => GestoMascota.pensativa,
    ObjetivoTutorial.mascotaFlotante ||
    ObjetivoTutorial.campanaAvisos => GestoMascota.carino,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final vm = ref.read(tutorialViewModelProvider.notifier);
    void Function() con(Future<void> Function() accion) => () {
      HapticFeedback.selectionClick();
      accion();
    };

    switch (estado) {
      case TutorialInactivo():
        return const SizedBox.shrink();
      case TutorialBienvenida(:final frase):
        return FocoTutorial(
          rect: foco,
          radio: radio,
          nube: NubeTutorial(
            frase: frase,
            semilla: semilla,
            gesto: GestoMascota.feliz,
            principal: 'Empezar',
            alPrincipal: con(vm.empezar),
            secundario: 'Ahora no',
            alSecundario: con(vm.ahoraNo),
          ),
        );
      case TutorialEnPaso(
        :final paso,
        :final avance,
        :final guion,
        :final indice,
        :final esUltimo,
      ):
        final enSuLugar = paso.objetivo == ObjetivoTutorial.mascotaFlotante;
        return FocoTutorial(
          rect: foco,
          radio: radio,
          alTocarObjetivo: esUltimo
              ? con(() async {
                  await vm.siguiente();
                  abrirAvisos();
                })
              : null,
          nube: NubeTutorial(
            frase: paso.frase,
            avance: avance,
            paso: indice,
            pasos: guion.length,
            semilla: enSuLugar ? null : semilla,
            hablaDesde: foco.center.dx,
            gesto: gestoDe(paso.objetivo),
            principal: esUltimo ? 'Listo' : 'Siguiente',
            alPrincipal: con(vm.siguiente),
            secundario: esUltimo ? null : 'Saltar',
            alSecundario: con(vm.saltar),
          ),
        );
    }
  }
}
