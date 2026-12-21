import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/domain/avisos/aviso.dart';
import 'avisos_providers.dart';
import 'widgets/ejecutar_accion_aviso.dart';

/// Abre la bandeja con todos los avisos vigentes.
Future<void> showBandejaAvisos(BuildContext context) =>
    showAppBottomSheet<void>(
      context,
      builder: (_) => const BandejaAvisosSheet(),
    );

/// Abre un aviso: lo marca como leído y ejecuta su acción. [context] debe
/// seguir montado (p. ej. el del navegador raíz).
void abrirAviso(BuildContext context, Aviso aviso) {
  final container = ProviderScope.containerOf(context, listen: false);
  container.read(estadosAvisosProvider.notifier).marcarLeido(aviso.id);
  final accion = aviso.accion;
  if (accion != null) {
    container.read(ejecutarAccionAvisoProvider)(context, accion);
  }
}

/// Color del tono (también lo usa la nube).
Color colorDeTono(BuildContext context, TonoAviso tono) => switch (tono) {
  TonoAviso.exito => context.kais.success,
  TonoAviso.atencion => context.kais.warning,
  TonoAviso.informacion => context.colors.primary,
  TonoAviso.problema => context.colors.error,
};

IconData _iconoDeTono(TonoAviso tono) => switch (tono) {
  TonoAviso.exito => Icons.check_circle_rounded,
  TonoAviso.atencion => Icons.error_outline_rounded,
  TonoAviso.informacion => Icons.info_outline_rounded,
  TonoAviso.problema => Icons.cancel_outlined,
};

class BandejaAvisosSheet extends ConsumerWidget {
  const BandejaAvisosSheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final avisos = ref.watch(avisosProvider);
    final estados = ref.watch(estadosAvisosProvider);
    final variant = context.colors.onSurfaceVariant;

    return BottomSheetLayout(
      title: 'Avisos',
      children: [
        if (avisos.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: AppSpacing.xl),
            child: Text(
              'Todo al día. Te aviso cuando haya novedades.',
              textAlign: TextAlign.center,
              style: context.text.bodyMedium?.copyWith(color: variant),
            ),
          )
        else
          GroupedList(
            children: [
              for (final a in avisos)
                GroupedTile(
                  icon: _iconoDeTono(a.tono),
                  iconColor: colorDeTono(context, a.tono),
                  title: a.titulo,
                  subtitle: a.resumen,
                  titleStyle: (estados[a.id]?.leido ?? false)
                      ? null
                      : context.text.bodyLarge?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                  trailing: CircleIconButton(
                    icon: Icons.close_rounded,
                    semanticLabel: 'Descartar aviso',
                    onPressed: () {
                      HapticFeedback.selectionClick();
                      ref.read(estadosAvisosProvider.notifier).descartar(a.id);
                    },
                  ),
                  onTap: () {
                    // El contexto de la hoja se desmonta al cerrarla: la
                    // acción se abre desde el overlay del navegador raíz.
                    final raiz = Navigator.of(context, rootNavigator: true);
                    final destino = raiz.overlay!.context;
                    raiz.pop();
                    abrirAviso(destino, a);
                  },
                ),
            ],
          ),
      ],
    );
  }
}
