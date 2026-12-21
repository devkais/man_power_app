import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../shared/domain/avisos/aviso.dart';
import '../bandeja_sheet.dart';

/// Nube de diálogo de la mascota: la frase del aviso, completa.
class NubeDialogo extends StatelessWidget {
  const NubeDialogo({
    super.key,
    required this.aviso,
    required this.ancho,
    required this.onTap,
    required this.onCerrar,
    this.conCerrar = false,
  });

  static const int maxLineas = 2;
  static const double relleno = AppSpacing.md;

  static TextStyle? estilo(BuildContext context) => context.text.bodyMedium
      ?.copyWith(fontWeight: FontWeight.w600, color: context.colors.onSurface);

  final Aviso aviso;

  /// Ancho máximo disponible.
  final double ancho;
  final VoidCallback onTap;
  final VoidCallback onCerrar;

  /// Botón de cerrar (con navegación accesible la nube no se va sola).
  final bool conCerrar;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    const radio = Radius.circular(AppRadius.lg);
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: ancho),
      child: Semantics(
        liveRegion: true,
        button: true,
        label: 'Asistente de KAIS: ${aviso.frase}',
        excludeSemantics: !conCerrar,
        onTap: onTap,
        child: Material(
          color: colors.surfaceContainerHighest,
          elevation: 3,
          shadowColor: const Color(0x40000000),
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.only(
              topLeft: radio,
              topRight: radio,
              bottomLeft: radio,
              bottomRight: Radius.circular(AppRadius.sm / 2),
            ),
            side: BorderSide(color: colors.outlineVariant, width: 0.5),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(relleno),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(
                      top: 5,
                      right: AppSpacing.sm,
                    ),
                    child: Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: colorDeTono(context, aviso.tono),
                        shape: BoxShape.circle,
                      ),
                    ),
                  ),
                  Flexible(
                    child: Text(
                      aviso.frase,
                      maxLines: maxLineas,
                      overflow: TextOverflow.ellipsis,
                      style: estilo(context),
                    ),
                  ),
                  if (conCerrar)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'Cerrar',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: onCerrar,
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
