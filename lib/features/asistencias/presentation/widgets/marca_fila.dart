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

/// Dónde se marcó: la sucursal o, si no llega, la fuente.
String lugarDeMarca(Marcacion m) => switch (m.fuente) {
  FuenteMarca.desconocida => m.fuenteCodigo,
  FuenteMarca.manual => m.fuente.etiqueta,
  _ => m.sucursal ?? m.fuente.etiqueta,
};

/// Una fila del historial: fuente, hora, lugar y estado. Los motivos y lo que
/// implica una revisión se despliegan al tocarla. Las rechazadas y en revisión
/// se muestran igual que las demás, pero no suman.
class MarcaFila extends StatefulWidget {
  const MarcaFila({super.key, required this.marca, this.conFecha = false});

  final Marcacion marca;

  /// Añade la fecha, si la lista no está ya agrupada por día.
  final bool conFecha;

  @override
  State<MarcaFila> createState() => _MarcaFilaState();
}

class _MarcaFilaState extends State<MarcaFila> {
  bool _abierta = false;

  @override
  Widget build(BuildContext context) {
    final m = widget.marca;
    final variant = context.colors.onSurfaceVariant;
    final detalle = [
      for (final motivo in m.motivos) textoMotivoMarca(motivo),
      if (m.enRevision) 'No suma tiempo hasta que RRHH la apruebe',
    ];
    final lugar = widget.conFecha
        ? '${lugarDeMarca(m)} · ${Fmt.date(m.fecha)}'
        : lugarDeMarca(m);

    final fila = Padding(
      padding: AppSpacing.groupedRow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              FuenteMarcaIcon(fuente: m.fuente, size: 18),
              const SizedBox(width: AppSpacing.sm),
              Text(Fmt.clock(m.fecha), style: context.mono()),
              const SizedBox(width: AppSpacing.md),
              // Si no caben juntos (texto ampliado), el estado baja.
              Expanded(
                child: Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  children: [
                    CaptionText(lugar),
                    EstadoMarcaLabel(marca: m),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.xs),
              // El hueco se reserva siempre: los estados quedan alineados.
              SizedBox(
                width: 18,
                child: detalle.isEmpty
                    ? null
                    : AnimatedRotation(
                        turns: _abierta ? 0.5 : 0,
                        duration: AppMotion.stateChange,
                        child: Icon(
                          Icons.expand_more_rounded,
                          size: 18,
                          color: variant,
                        ),
                      ),
              ),
            ],
          ),
          AnimatedSize(
            duration: AppMotion.stateChange,
            alignment: Alignment.topCenter,
            child: _abierta && detalle.isNotEmpty
                ? Padding(
                    padding: const EdgeInsets.only(
                      top: AppSpacing.xs,
                      left: 18 + AppSpacing.sm,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [for (final d in detalle) CaptionText(d)],
                    ),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
    if (detalle.isEmpty) return fila;
    return Semantics(
      expanded: _abierta,
      child: TapScale(
        onTap: () => setState(() => _abierta = !_abierta),
        child: fila,
      ),
    );
  }
}

/// "1 en revisión": marcas del celular que esperan a RRHH.
class EnRevisionLabel extends StatelessWidget {
  const EnRevisionLabel({super.key, required this.cantidad});

  final int cantidad;

  @override
  Widget build(BuildContext context) => Semantics(
    label: cantidad == 1
        ? '1 marca en revisión: no suma tiempo'
        : '$cantidad marcas en revisión: no suman tiempo',
    excludeSemantics: true,
    child: StatusLabel(
      label: '$cantidad en revisión',
      icon: iconoEstadoMarca(EstadoMarca.pendiente),
      color: EstadoMarca.pendiente.tono.color(context),
      iconSize: 16,
    ),
  );
}

/// Aviso corto de que algo no se pudo leer, con su «Reintentar».
class AvisoReintentar extends StatelessWidget {
  const AvisoReintentar({
    super.key,
    required this.texto,
    required this.onRetry,
  });

  final String texto;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: AppSpacing.md,
    children: [
      CaptionText(texto),
      LinkButton(label: 'Reintentar', trailingIcon: null, onPressed: onRetry),
    ],
  );
}

/// De dónde sale el tiempo trabajado de hoy cuando no es el definitivo de
/// ManPower, y cuántas marcas están en revisión. Los lectores de pantalla
/// reciben la explicación completa. No muestra nada si no hay que aclarar.
class NotaOrigenJornada extends StatelessWidget {
  const NotaOrigenJornada({
    super.key,
    required this.jornada,
    this.compacta = false,
  });

  final JornadaEnVivo jornada;

  /// La pantalla ya dice junto a la cifra si es estimada o si falta
  /// información: aquí no se repite.
  final bool compacta;

  @override
  Widget build(BuildContext context) {
    final (String, String)? origen = switch (jornada.origen) {
      OrigenJornada.oficial when jornada.tieneTramoAbierto => (
        'Provisional',
        'Provisional: incluye el tramo en curso',
      ),
      OrigenJornada.estimacion when jornada.hayMarcas && !compacta => (
        'Estimadas',
        'Horas estimadas con tus marcas: ManPower aún no calcula la jornada',
      ),
      OrigenJornada.insuficiente when !compacta => (
        'Información incompleta',
        'Información incompleta: no se puede calcular el tiempo trabajado',
      ),
      _ => null,
    };
    final revision = jornada.marcasEnRevision;
    if (origen == null && revision == 0) return const SizedBox.shrink();
    return Wrap(
      spacing: AppSpacing.md,
      runSpacing: AppSpacing.xs,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (origen != null)
          Semantics(
            label: origen.$2,
            excludeSemantics: true,
            child: CaptionText(origen.$1),
          ),
        if (revision > 0) EnRevisionLabel(cantidad: revision),
      ],
    );
  }
}
