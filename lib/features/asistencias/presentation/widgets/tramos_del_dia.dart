import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/clock_time.dart';
import '../../../../core/utils/formatters.dart';
import '../../domain/asistencia.dart';
import '../../domain/jornada_en_vivo.dart';
import 'marca_fila.dart';

export '../../domain/jornada_en_vivo.dart' show TonoMarca;

/// Ícono del tramo según su posición: amanecer para el primero, sol para el
/// segundo y luna para los siguientes.
IconData iconoTramo(int indice) => switch (indice) {
  0 => Icons.wb_twilight_rounded,
  1 => Icons.wb_sunny_outlined,
  _ => Icons.nightlight_outlined,
};

/// Nombre del tramo sin el horario entre paréntesis que a veces agrega la
/// API: "turno mañana (07:30 – 12:00)" → "Turno mañana".
String nombreCortoTramo(TramoJornada t) {
  final base = t.nombre.split('(').first.trim();
  if (base.isEmpty) return 'Tramo ${t.numero}';
  return base[0].toUpperCase() + base.substring(1);
}

/// Nombre del tramo para frases, sin "turno" ni horario: "mañana", "tarde".
String etiquetaTramo(TramoJornada t) =>
    nombreCortoTramo(t)
        .replaceFirst(RegExp(r'^turno\s+', caseSensitive: false), '')
        .toLowerCase();

/// Horario completo de un tramo: "Turno mañana (07:30–12:00)".
String descripcionTramo(TramoJornada t) =>
    '${nombreCortoTramo(t).toLowerCase()} '
    '(${Fmt.timeRange(t.inicioEsperado, t.finEsperado, sep: '–')})';

/// Una línea por tramo con ícono: `☀ 07:48 → 12:04`. La entrada con atraso
/// y la salida anticipada se resaltan en color de error.
class TramosCompactos extends StatelessWidget {
  const TramosCompactos({super.key, required this.tramos});

  final List<TramoJornada> tramos;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;

    TextSpan hora(ClockTime? t, bool resaltar) => TextSpan(
      text: Fmt.time(t),
      style: resaltar ? TextStyle(color: colors.error) : null,
    );

    return Wrap(
      spacing: AppSpacing.lg,
      runSpacing: AppSpacing.xs,
      children: [
        for (final (i, t) in tramos.indexed)
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(iconoTramo(i), size: 16, color: variant),
              const SizedBox(width: AppSpacing.xs),
              Flexible(
                child: Text.rich(
                  TextSpan(
                    style: context.mono(variant),
                    children: [
                      hora(t.entradaRegistrada, t.minutosAtraso > 0),
                      const TextSpan(text: ' → '),
                      hora(t.salidaRegistrada, t.minutosSalidaAnticipada > 0),
                    ],
                  ),
                ),
              ),
            ],
          ),
      ],
    );
  }
}

/// Una píldora de marca: ícono, `Ent`/`Sal`, hora y si va resaltada.
/// Ícono, etiqueta, hora (`--:--` sin marcar) y tono de la marca.
typedef PildoraMarca = (IconData, String, String, TonoMarca);

/// Marcas del día como píldoras con ícono: "Ent 07:58", "Sal 12:03"…
class MarcasEnPildoras extends StatelessWidget {
  const MarcasEnPildoras({super.key, required this.pildoras});

  /// Desde los tramos calculados por la API.
  /// [tonos] (uno por marca) reemplaza el resaltado por atraso de la API.
  factory MarcasEnPildoras.deTramos(
    List<TramoJornada> tramos, {
    List<TonoMarca>? tonos,
  }) {
    final ultimo = tramos.length - 1;
    TonoMarca tono(int i, bool resaltar) => tonos != null && i < tonos.length
        ? tonos[i]
        : (resaltar ? TonoMarca.mal : TonoMarca.pendiente);
    return MarcasEnPildoras(
      pildoras: [
        for (final (i, t) in tramos.indexed) ...[
          (
            iconoTramo(i),
            'Ent',
            Fmt.time(t.entradaRegistrada),
            tono(i * 2, t.minutosAtraso > 0),
          ),
          (
            i == ultimo ? Icons.logout_rounded : Icons.restaurant_rounded,
            'Sal',
            Fmt.time(t.salidaRegistrada),
            tono(i * 2 + 1, t.minutosSalidaAnticipada > 0),
          ),
        ],
      ],
    );
  }

  /// Desde las marcas crudas (orden ascendente) cuando la API aún no calculó
  /// los tramos del día. Solo horas: el contrato prohíbe deducir entrada o
  /// salida por el orden. [esperadas] reserva huecos para las que faltan.
  factory MarcasEnPildoras.deMarcas(
    List<DateTime> marcas,
    int esperadas, {
    List<TonoMarca>? tonos,
    List<FuenteMarca>? fuentes,
  }) {
    final total = marcas.length > esperadas ? marcas.length : esperadas;
    return MarcasEnPildoras(
      pildoras: [
        for (var i = 0; i < total; i++)
          (
            fuentes != null && i < fuentes.length
                ? iconoFuenteMarca(fuentes[i])
                : Icons.touch_app_outlined,
            'Marca',
            i < marcas.length ? Fmt.clock(marcas[i]) : '--:--',
            tonos != null && i < tonos.length ? tonos[i] : TonoMarca.pendiente,
          ),
      ],
    );
  }

  final List<PildoraMarca> pildoras;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;

    Widget pildora(PildoraMarca p) {
      final (icono, etiqueta, hora, tono) = p;
      final registrada = !hora.startsWith('-');
      final acento = switch (tono) {
        TonoMarca.pendiente => null,
        TonoMarca.bien => context.kais.success,
        TonoMarca.tolerancia => context.kais.warning,
        TonoMarca.falta => context.kais.pending,
        TonoMarca.mal => colors.error,
      };
      return Container(
        padding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.sm,
          vertical: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: acento != null
              ? Color.alphaBlend(
                  acento.withValues(alpha: 0.14),
                  colors.surfaceContainerLow,
                )
              : registrada
              ? colors.surfaceContainerLow
              : colors.surfaceContainerLow.withValues(alpha: 0.5),
          borderRadius: AppRadius.lgAll,
        ),
        child: Column(
          children: [
            // En pantallas angostas (4 píldoras por fila) la etiqueta y la hora
            // se reducen en lugar de desbordar o partirse.
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icono, size: 14, color: acento ?? colors.primary),
                  const SizedBox(width: 2),
                  Text(
                    etiqueta,
                    style: context.text.labelSmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                hora,
                style: context.mono(
                  acento ??
                      (registrada ? colors.onSurface : colors.onSurfaceVariant),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < pildoras.length; i += 4) ...[
          if (i > 0) const SizedBox(height: AppSpacing.sm),
          Row(
            children: [
              for (var j = i; j < i + 4; j++) ...[
                if (j > i) const SizedBox(width: AppSpacing.sm),
                Expanded(
                  child: j < pildoras.length
                      ? pildora(pildoras[j])
                      : const SizedBox.shrink(),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}
