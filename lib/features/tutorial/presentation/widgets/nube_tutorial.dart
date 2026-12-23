import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../shared/presentation/mascota/globo_mascota.dart';
import '../../../../shared/presentation/mascota/mascota_avatar.dart';

/// La mascota hablando en el tutorial. En el globo va solo lo que dice, con
/// los puntos de avance; los botones quedan fuera, junto a ella.
class NubeTutorial extends StatelessWidget {
  const NubeTutorial({
    super.key,
    required this.frase,
    required this.principal,
    required this.alPrincipal,
    this.secundario,
    this.alSecundario,
    this.avance,
    this.paso,
    this.pasos = 0,
    this.semilla,
    this.gesto,
    this.hablaDesde,
  });

  final String frase;
  final String principal;
  final VoidCallback alPrincipal;
  final String? secundario;
  final VoidCallback? alSecundario;

  /// «2 de 7», para el lector de pantalla.
  final String? avance;

  /// Paso actual, desde 0, de [pasos]; `null` en la bienvenida.
  final int? paso;
  final int pasos;

  /// Cara de la mascota; `null` si ya se ve en su lugar.
  final String? semilla;
  final GestoMascota? gesto;

  /// Sin [semilla]: dónde está quien habla, a lo ancho de la pantalla.
  final double? hablaDesde;

  static const double _ancho = 340;

  /// Con el celular echado sobra ancho y falta alto.
  static const double _anchoEchado = 440;
  static const double _mascota = 64;

  /// Margen que deja `FocoTutorial` a los lados.
  static const double _margen = 14;

  /// Alto holgado, para saber si cabe junto a lo señalado.
  static double alto(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(120) + _mascota;

  @override
  Widget build(BuildContext context) {
    final Size(width: pantalla, height: alto) = MediaQuery.sizeOf(context);
    final ancho = math.min(
      pantalla - AppSpacing.pageMargin * 2,
      alto < 480 ? _anchoEchado : _ancho,
    );
    final semilla = this.semilla;
    if (semilla == null) {
      // Ella está abajo, pegada a la derecha: el globo se arrima a ese lado.
      final margenPunta = pantalla - _margen - (hablaDesde ?? pantalla / 2);
      return SizedBox(
        width: pantalla - _margen * 2,
        child: Wrap(
          alignment: WrapAlignment.end,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: AppSpacing.sm,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: FormaGlobo.altoPunta),
              child: _Botones(nube: this),
            ),
            _globo(context, punta: 1, margenPunta: margenPunta),
          ],
        ),
      );
    }

    return SizedBox(
      width: ancho,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            // La punta queda sobre la cara.
            padding: const EdgeInsets.only(left: _mascota / 2 - AppSpacing.xs),
            child: _globo(context, punta: -1),
          ),
          Row(
            children: [
              ExcludeSemantics(
                child: MascotaAvatar(
                  semilla: semilla,
                  size: _mascota,
                  gesto: gesto,
                  animada: true,
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(child: _Botones(nube: this)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _globo(
    BuildContext context, {
    required double punta,
    double margenPunta = FormaGlobo.margen,
  }) {
    final paso = this.paso;
    return GloboQueHabla(
      frase: frase,
      punta: punta,
      child: GloboMascota(
        punta: punta,
        margenPunta: margenPunta,
        relleno: const EdgeInsets.symmetric(
          horizontal: AppSpacing.xl,
          vertical: AppSpacing.lg,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              container: true,
              liveRegion: true,
              label: avance == null ? frase : '$frase $avance',
              excludeSemantics: true,
              child: Text(
                frase,
                textAlign: TextAlign.center,
                style: context.text.bodyLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: context.colors.onSurface,
                ),
              ),
            ),
            if (paso != null) ...[
              const SizedBox(height: AppSpacing.md),
              _Avance(paso: paso, pasos: pasos),
            ],
          ],
        ),
      ),
    );
  }
}

/// Un punto por paso; el actual es más largo.
class _Avance extends StatelessWidget {
  const _Avance({required this.paso, required this.pasos});

  final int paso;
  final int pasos;

  static const double _punto = 6;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < pasos; i++)
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : AppMotion.stageEnter,
            curve: AppMotion.enterCurve,
            margin: const EdgeInsets.symmetric(horizontal: _punto / 2),
            width: i == paso ? _punto * 3 : _punto,
            height: _punto,
            decoration: BoxDecoration(
              color: i <= paso ? colors.primary : colors.outlineVariant,
              borderRadius: AppRadius.fullAll,
            ),
          ),
      ],
    );
  }
}

/// Sobre la app oscurecida: llevan fondo propio para leerse siempre.
class _Botones extends StatelessWidget {
  const _Botones({required this.nube});

  final NubeTutorial nube;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final secundario = nube.secundario;
    ButtonStyle estilo(Color fondo, Color texto) => TextButton.styleFrom(
      backgroundColor: fondo,
      foregroundColor: texto,
      shape: const StadiumBorder(),
      minimumSize: const Size(0, 40),
      padding: const EdgeInsets.symmetric(horizontal: AppSpacing.lg + 2),
    );
    return Wrap(
      spacing: AppSpacing.sm,
      children: [
        if (secundario != null)
          TextButton(
            onPressed: nube.alSecundario,
            style: estilo(
              colors.surfaceContainerHighest,
              colors.onSurfaceVariant,
            ),
            child: Text(secundario),
          ),
        TextButton(
          onPressed: nube.alPrincipal,
          style: estilo(colors.primary, colors.onPrimary),
          child: Text(nube.principal),
        ),
      ],
    );
  }
}
