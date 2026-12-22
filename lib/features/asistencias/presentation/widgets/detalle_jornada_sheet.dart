import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/business_day.dart';
import '../../../../core/utils/clock_time.dart';
import '../../../../core/utils/dates.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/presentation/tono_estado_style.dart';
import '../../domain/asistencia.dart';
import '../asistencias_providers.dart';
import '../../domain/jornada_en_vivo.dart';
import 'estado_asistencia_label.dart';
import 'marca_fila.dart';
import 'trabajado_en_vivo.dart';
import 'tramos_del_dia.dart';

/// Abre el detalle completo de una jornada.
Future<void> showDetalleJornadaSheet(BuildContext context, DiaAsistencia dia) =>
    showAppBottomSheet<void>(
      context,
      builder: (_) => DetalleJornadaSheet(dia: dia),
    );

/// Detalle de una jornada: tiempo trabajado, datos clave en rejilla, tramos
/// con ícono y observaciones.
class DetalleJornadaSheet extends ConsumerWidget {
  const DetalleJornadaSheet({super.key, required this.dia});

  final DiaAsistencia dia;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    // Hoy la API puede no haber calculado aún la jornada: el tiempo
    // trabajado se calcula en vivo con las marcas, igual que en Inicio.
    final esHoy = Dates.isSameDay(dia.fecha, ref.watch(businessDayProvider));
    final enVivo = esHoy ? ref.watch(jornadaEnVivoProvider) : null;
    final marcadasHoy = enVivo?.marcasRegistradas ?? 0;
    final calculoEnVivo =
        enVivo != null &&
        (marcadasHoy > 0 || enVivo.origen == OrigenJornada.insuficiente);
    final cantidad = (dia.cantidadMarcaciones ?? 0) > 0 || marcadasHoy == 0
        ? dia.cantidadMarcaciones
        : marcadasHoy;

    String min(int? m) => m == null ? '—' : Fmt.minutes(m);
    String hora(ClockTime? t) => t == null ? '—' : Fmt.time(t);
    String instante(DateTime? d) => d == null ? '--:--' : Fmt.clock(d);
    final atraso = dia.minutosAtraso ?? 0;
    final anticipada = dia.minutosSalidaAnticipada ?? 0;
    final horario = dia.horarioNombre == null
        ? 'Sin horario asignado'
        : dia.horarioNombre![0].toUpperCase() + dia.horarioNombre!.substring(1);

    final datos = [
      InfoChip(
        icon: Icons.login_rounded,
        label: 'Entrada · Esp. ${hora(dia.entradaEsperada)}',
        value: instante(dia.entradaRegistrada),
        mono: true,
        valueColor: atraso > 0 ? colors.error : null,
      ),
      InfoChip(
        icon: Icons.logout_rounded,
        label: 'Salida · Esp. ${hora(dia.salidaEsperada)}',
        value: instante(dia.salidaRegistrada),
        mono: true,
        valueColor: anticipada > 0 ? colors.error : null,
      ),
      InfoChip(
        icon: Icons.schedule_rounded,
        label: 'Atraso',
        value: min(dia.minutosAtraso),
        mono: true,
        valueColor: atraso > 0 ? colors.error : null,
      ),
      InfoChip(
        icon: Icons.hourglass_top_rounded,
        label: 'Exigibles',
        value: min(dia.minutosExigibles),
        mono: true,
      ),
      InfoChip(
        icon: Icons.touch_app_outlined,
        label: 'Marcaciones',
        value: cantidad == null ? '—' : '$cantidad · BO',
        mono: true,
      ),
      InfoChip(
        icon: Icons.verified_user_outlined,
        label: 'Anticip. / Just.',
        value:
            '${min(dia.minutosSalidaAnticipada)} · '
            '${min(dia.minutosJustificados)}',
        mono: true,
        valueColor: anticipada > 0 ? colors.error : null,
      ),
    ];

    return BottomSheetLayout(
      title: Fmt.longDay(dia.fecha),
      subtitle: Text(
        '$horario · ${Fmt.date(dia.fecha)}',
        style: context.text.labelMedium?.copyWith(color: variant),
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: calculoEnVivo
                  ? TrabajadoEnVivo(
                      jornada: enVivo,
                      color: colors.primary,
                      sufijo: null,
                    )
                  : Text(
                      min(dia.minutosTrabajados),
                      style: context.text.displayMedium?.copyWith(
                        color: colors.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
            ),
            EstadoAsistenciaLabel(dia: dia),
          ],
        ),
        Text(
          'Tiempo trabajado',
          style: context.text.bodyMedium?.copyWith(color: variant),
        ),
        if (enVivo != null) NotaOrigenJornada(jornada: enVivo),
        const SizedBox(height: AppSpacing.lg),
        InfoChipGrid(chips: datos),
        if (dia.tramos.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          GroupedList(
            header: 'Tramos (${dia.tramos.length})',
            children: [
              for (final (i, t) in dia.tramos.indexed) _TramoFila(i, t),
            ],
          ),
        ],
        for (final o in dia.observaciones)
          Padding(
            padding: const EdgeInsets.only(top: AppSpacing.md),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 18,
                  color: variant,
                ),
                const SizedBox(width: AppSpacing.sm),
                Expanded(child: Text(o, style: context.text.bodyMedium)),
              ],
            ),
          ),
        if (dia.estado == EstadoAsistencia.sinCalcular) ...[
          const SizedBox(height: AppSpacing.lg),
          const CaptionText(
            'Esta jornada aún no tiene cálculo diario; no se considera ausencia.',
          ),
        ],
      ],
    );
  }
}

/// Tramo: ícono, nombre corto, marcas, esperado · trabajado y estado.
class _TramoFila extends StatelessWidget {
  const _TramoFila(this.indice, this.tramo);

  final int indice;
  final TramoJornada tramo;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final t = tramo;
    final nombre = etiquetaTramo(t);

    final Widget estado;
    if (t.minutosAtraso > 0 || t.minutosSalidaAnticipada > 0) {
      estado = Text(
        t.minutosAtraso > 0
            ? '${t.minutosAtraso}m atraso'
            : '${t.minutosSalidaAnticipada}m antes',
        style: context.text.labelMedium?.copyWith(color: colors.error),
      );
    } else {
      estado = StatusLabel(
        label: t.estado == EstadoTramo.desconocido ? '—' : t.estado.etiqueta,
        icon: t.estado.tono.icon,
        color: t.estado.tono.color(context),
        iconSize: 16,
      );
    }

    return Padding(
      padding: AppSpacing.groupedRow,
      child: Row(
        children: [
          Icon(iconoTramo(indice), size: 20, color: colors.primary),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Las horas van siempre debajo: con el ícono de la fuente, unos
                // nombres dejaban sitio al lado y otros no.
                Text(
                  nombre[0].toUpperCase() + nombre.substring(1),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.titleMedium,
                ),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MarcaDeTramo(t.entradaFuente, t.entradaRegistrada),
                      Text(' → ', style: context.mono(colors.onSurface)),
                      _MarcaDeTramo(t.salidaFuente, t.salidaRegistrada),
                    ],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'Esp. ${Fmt.timeRange(t.inicioEsperado, t.finEsperado, sep: '–')}'
                  ' · ${Fmt.minutes(t.minutosTrabajados)}',
                  style: context.text.labelSmall?.copyWith(color: variant),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.sm),
          estado,
        ],
      ),
    );
  }
}

/// Hora de una marca del tramo precedida del ícono de su fuente (reloj,
/// celular o RRHH); sin marca, solo `--:--`.
class _MarcaDeTramo extends StatelessWidget {
  const _MarcaDeTramo(this.fuente, this.hora);

  final FuenteMarca? fuente;
  final ClockTime? hora;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      if (fuente != null && hora != null) ...[
        FuenteMarcaIcon(fuente: fuente!, size: 14),
        const SizedBox(width: 2),
      ],
      Text(Fmt.time(hora), style: context.mono(context.colors.onSurface)),
    ],
  );
}
