import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/presentation/tono_estado_style.dart';
import '../../domain/asistencia.dart';
import '../../domain/jornada_en_vivo.dart';

/// Ícono de la fuente de una marca: reloj, celular o corrección de RRHH.
IconData iconoFuenteMarca(FuenteMarca f) => switch (f) {
  FuenteMarca.biometrico => Icons.access_time_rounded,
  FuenteMarca.movil => Icons.smartphone_rounded,
  FuenteMarca.manual => Icons.edit_note_rounded,
  FuenteMarca.desconocida => Icons.help_outline_rounded,
};

/// Ícono propio de cada estado de una marca del celular.
IconData iconoEstadoMarca(EstadoMarca e) => switch (e) {
  EstadoMarca.valida => Icons.check_circle_outline_rounded,
  EstadoMarca.pendiente => Icons.hourglass_top_rounded,
  EstadoMarca.aprobada => Icons.verified_outlined,
  EstadoMarca.rechazada => Icons.cancel_outlined,
  EstadoMarca.desconocido => Icons.help_outline_rounded,
};

/// Ícono de la fuente de una marca, con su nombre para lectores de pantalla.
class FuenteMarcaIcon extends StatelessWidget {
  const FuenteMarcaIcon({super.key, required this.fuente, this.size = 22});

  final FuenteMarca fuente;
  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    label: fuente.etiqueta,
    excludeSemantics: true,
    child: Icon(
      iconoFuenteMarca(fuente),
      size: size,
      color: context.colors.primary,
    ),
  );
}

/// Estado de una marca del celular ("Válida", "En revisión", "Aprobada por
/// RRHH", "Rechazada"). Vacío para las del reloj, que no tienen estado.
class EstadoMarcaLabel extends StatelessWidget {
  const EstadoMarcaLabel({super.key, required this.marca, this.iconSize = 16});

  final Marcacion marca;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final estado = marca.estado;
    final texto = marca.etiquetaEstado;
    if (estado == null || texto == null) return const SizedBox.shrink();
    return StatusLabel(
      label: texto,
      icon: iconoEstadoMarca(estado),
      color: estado.tono.color(context),
      iconSize: iconSize,
    );
  }
}

/// Dónde se marcó: la sucursal (celular), el reloj o la corrección de RRHH.
String lugarDeMarca(Marcacion m) => switch (m.fuente) {
  FuenteMarca.movil => m.sucursal ?? 'Celular',
  FuenteMarca.biometrico => m.dispositivo ?? 'Reloj biométrico',
  FuenteMarca.manual => 'Corrección de RRHH',
  FuenteMarca.desconocida => m.fuenteCodigo,
};

/// Una fila del historial: fuente, hora, lugar, estado y motivos. Las marcas
/// rechazadas y en revisión se muestran igual que las demás, pero no suman.
class MarcaFila extends StatelessWidget {
  const MarcaFila({super.key, required this.marca});

  final Marcacion marca;

  @override
  Widget build(BuildContext context) {
    final m = marca;
    return Padding(
      padding: AppSpacing.groupedRow,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FuenteMarcaIcon(fuente: m.fuente),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(Fmt.clock(m.fecha), style: context.mono()),
                const SizedBox(height: 2),
                CaptionText('${lugarDeMarca(m)} · ${Fmt.date(m.fecha)}'),
                for (final motivo in m.motivos)
                  CaptionText(textoMotivoMarca(motivo)),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          EstadoMarcaLabel(marca: m),
        ],
      ),
    );
  }
}

/// Nota que identifica de dónde sale el tiempo trabajado de hoy cuando no es
/// el cálculo definitivo de ManPower. No muestra nada si lo es.
class NotaOrigenJornada extends StatelessWidget {
  const NotaOrigenJornada({super.key, required this.jornada});

  final JornadaEnVivo jornada;

  @override
  Widget build(BuildContext context) {
    final texto = switch (jornada.origen) {
      OrigenJornada.oficial when jornada.tieneTramoAbierto =>
        'Incluye el tramo en curso (provisional).',
      OrigenJornada.oficial => null,
      OrigenJornada.estimacion when jornada.hayMarcas =>
        'Estimado con tus marcas: ManPower aún no calcula la jornada.',
      OrigenJornada.estimacion => null,
      OrigenJornada.insuficiente =>
        'No hay información suficiente para calcular el tiempo trabajado.',
    };
    final revision = jornada.marcasEnRevision;
    final lineas = [
      ?texto,
      if (revision > 0)
        revision == 1
            ? '1 marca en revisión no suma tiempo.'
            : '$revision marcas en revisión no suman tiempo.',
    ];
    if (lineas.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final l in lineas) CaptionText(l)],
    );
  }
}
