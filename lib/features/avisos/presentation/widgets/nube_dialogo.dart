import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../shared/domain/avisos/aviso.dart';
import '../../../../shared/presentation/mascota/globo_mascota.dart';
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
  static const double relleno = AppSpacing.lg;
  static const double _punto = 8;

  /// Lo que ocupa a lo ancho todo lo que no es la frase.
  static const double anchoFijo = relleno * 2 + _punto + AppSpacing.sm;

  /// La mascota está debajo, a la derecha.
  static const double punta = 1;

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
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: ancho),
      child: Semantics(
        liveRegion: true,
        button: true,
        label: 'Asistente de KAIS: ${aviso.frase}',
        excludeSemantics: !conCerrar,
        onTap: onTap,
        child: GloboMascota(
          punta: punta,
          elevacion: 3,
          onTap: onTap,
          relleno: const EdgeInsets.symmetric(
            horizontal: relleno,
            vertical: AppSpacing.md,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 5, right: AppSpacing.sm),
                child: Container(
                  width: _punto,
                  height: _punto,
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
    );
  }
}
