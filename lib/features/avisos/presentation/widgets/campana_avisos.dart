import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../avisos_providers.dart';
import '../bandeja_sheet.dart';
import 'mascota_flotante.dart';

/// Campana de avisos para el encabezado. Solo aparece con la mascota
/// apagada ("Mostrar mascota" en Perfil): así los avisos siguen a mano.
class CampanaAvisos extends ConsumerWidget {
  const CampanaAvisos({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(mostrarMascotaProvider)) return const SizedBox.shrink();
    final noLeidos = ref.watch(avisosNoLeidosProvider);
    return Padding(
      padding: const EdgeInsets.only(left: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          AnclaTutorial(
            objetivo: ObjetivoTutorial.campanaAvisos,
            radio: AppRadius.xl,
            child: CircleIconButton(
              icon: noLeidos > 0
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_none_rounded,
              semanticLabel: noLeidos == 0
                  ? 'Avisos, sin avisos nuevos'
                  : 'Avisos, $noLeidos sin leer',
              onPressed: () => showBandejaAvisos(context),
            ),
          ),
          if (noLeidos > 0)
            Positioned(
              top: -6,
              right: -8,
              child: IgnorePointer(child: ContadorAvisos(valor: noLeidos)),
            ),
        ],
      ),
    );
  }
}
