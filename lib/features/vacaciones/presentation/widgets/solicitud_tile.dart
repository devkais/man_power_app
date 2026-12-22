import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../domain/vacaciones.dart';

/// Ícono y color de cada estado de solicitud.
(IconData, Color) estiloEstadoSolicitud(
  BuildContext context,
  EstadoSolicitud estado,
) => switch (estado) {
  EstadoSolicitud.aprobada => (
    Icons.check_circle_outline_rounded,
    context.kais.onTime,
  ),
  EstadoSolicitud.pendiente => (Icons.schedule_rounded, context.kais.warning),
  EstadoSolicitud.rechazada => (Icons.block_rounded, context.kais.late),
  EstadoSolicitud.anulada => (Icons.cancel_outlined, context.kais.late),
  EstadoSolicitud.reprogramada => (
    Icons.event_repeat_rounded,
    context.colors.onSurfaceVariant,
  ),
  EstadoSolicitud.desconocido => (
    Icons.help_outline_rounded,
    context.colors.onSurfaceVariant,
  ),
};

/// Etiqueta de estado de una solicitud.
class EstadoSolicitudLabel extends StatelessWidget {
  const EstadoSolicitudLabel({
    super.key,
    required this.estado,
    this.iconSize = 18,
    this.mayusculas = false,
  });

  final EstadoSolicitud estado;
  final double iconSize;

  /// `PENDIENTE` en vez de `Pendiente` (detalle).
  final bool mayusculas;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = estiloEstadoSolicitud(context, estado);
    return StatusLabel(
      label: mayusculas ? estado.codigo : estado.etiqueta,
      icon: icon,
      color: color,
      iconSize: iconSize,
    );
  }
}

/// Días en formato corto: `1d`, `0.5d`.
String diasCortos(num n) => '${Fmt.number(n)}d';

/// Etiqueta corta del tipo: `VA`, o `MIGRADA` si viene del sistema anterior.
String tipoCortoSolicitud(SolicitudVacaciones s) =>
    s.origen == OrigenSolicitud.migrada
    ? s.origen.codigo
    : s.tipoVacacionCodigo;

/// Fila compacta de solicitud: ícono de estado, fechas, `#486 · VA`, `1d` y
/// chevron. Con [mostrarEstado] el subtítulo dice el estado (`#486 · Aprobada`).
class SolicitudResumen extends StatelessWidget {
  const SolicitudResumen({
    super.key,
    required this.solicitud,
    this.mostrarEstado = false,
    this.chevron = true,
  });

  final SolicitudVacaciones solicitud;
  final bool mostrarEstado;
  final bool chevron;

  @override
  Widget build(BuildContext context) {
    final variant = context.colors.onSurfaceVariant;
    final (icon, color) = estiloEstadoSolicitud(context, solicitud.estado);
    final subtitulo = mostrarEstado
        ? solicitud.estado.etiqueta
        : tipoCortoSolicitud(solicitud);
    return Row(
      children: [
        Icon(icon, size: 22, color: color),
        const SizedBox(width: AppSpacing.md),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Fmt.dateRange(solicitud.fechaDesde, solicitud.fechaHasta),
                style: context.text.titleMedium,
              ),
              const SizedBox(height: 2),
              Text(
                '${solicitud.folioVisible} · $subtitulo',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelMedium?.copyWith(color: variant),
              ),
            ],
          ),
        ),
        const SizedBox(width: AppSpacing.md),
        Text(diasCortos(solicitud.cantidadDias), style: context.mono(variant)),
        if (chevron) ...[
          const SizedBox(width: AppSpacing.xs),
          Icon(Icons.chevron_right_rounded, size: 20, color: variant),
        ],
      ],
    );
  }
}
