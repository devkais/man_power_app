import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/utils/business_day.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../shared/presentation/async_value_view.dart';
import '../../../shared/presentation/empleado_header.dart';
import '../../../shared/presentation/pagina_sin_empleado.dart';
import '../../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../../auth/public/providers.dart';
import '../domain/asistencia.dart';
import 'asistencias_providers.dart';
import 'asistencias_sync.dart';
import 'marcaciones_mes_view_model.dart';
import 'widgets/detalle_jornada_sheet.dart';
import 'widgets/estado_asistencia_label.dart';
import 'widgets/marca_fila.dart';
import 'widgets/tramos_del_dia.dart';

enum _Vista { jornadas, marcaciones }

enum _FiltroJornada { todas, completas, conAtraso }

/// Asistencias del mes: resumen, jornadas por tramos y marcaciones crudas.
class AsistenciasPage extends ConsumerStatefulWidget {
  const AsistenciasPage({super.key, this.marcarAsistencia});

  /// Abre «Marcar asistencia»; la navegación la decide `app/`.
  final void Function(BuildContext context)? marcarAsistencia;

  @override
  ConsumerState<AsistenciasPage> createState() => _AsistenciasPageState();
}

class _AsistenciasPageState extends ConsumerState<AsistenciasPage> {
  _Vista _vista = _Vista.jornadas;
  _FiltroJornada _filtro = _FiltroJornada.todas;

  bool? _visible;

  /// Las pestañas siguen montadas al cambiar de una a otra: la que no se ve
  /// (o queda tapada por otra página) tiene los tickers apagados.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.valuesOf(context).enabled;
    final volvio = visible && _visible == false;
    _visible = visible;
    if (!volvio) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) ref.read(actualizarAlMostrarProvider)();
    });
  }

  bool _coincide(DiaAsistencia d) => switch (_filtro) {
    _FiltroJornada.todas => true,
    _FiltroJornada.completas => d.estado == EstadoAsistencia.completa,
    _FiltroJornada.conAtraso => d.estado == EstadoAsistencia.conAtraso,
  };

  @override
  Widget build(BuildContext context) {
    // Sin empleado vinculado no hay nada que consultar ni que marcar: el motivo
    // lo dice la franja del shell.
    final tieneEmpleado = ref.watch(
      usuarioActualProvider.select((u) => u.tieneEmpleado),
    );
    if (!tieneEmpleado) return const PaginaSinEmpleado(titulo: 'Asistencias');
    final periodo = ref.watch(periodoMesActualProvider);
    final reporte = ref.watch(reporteAsistenciasProvider(periodo));
    // Las marcaciones solo se piden al abrir esa vista.
    final marcaciones = _vista == _Vista.marcaciones
        ? ref.watch(marcacionesMesViewModelProvider)
        : null;
    final totalMarcaciones = marcaciones?.total;

    Future<void> refrescar() async {
      if (_vista == _Vista.marcaciones) {
        ref.read(marcacionesMesViewModelProvider.notifier).reiniciar();
      }
      ref.read(refrescarAsistenciasProvider)();
      try {
        // El periodo se lee ahora: al refrescar pudo cambiar el día.
        await ref.read(
          reporteAsistenciasProvider(ref.read(periodoMesActualProvider)).future,
        );
      } on Object {
        // La pantalla ya muestra el error.
      }
    }

    return PageScaffold(
      header: const EmpleadoHeader(),
      body: RefreshIndicator.adaptive(
        onRefresh: refrescar,
        child: PageScrollView(
          children: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Con texto ampliado no caben juntos: el mes baja.
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: AppSpacing.sm,
                  runSpacing: AppSpacing.xs,
                  children: [
                    Text('Asistencias', style: context.text.headlineLarge),
                    _SelectorMes(mes: periodo.inicio),
                  ],
                ),
                const SizedBox(height: AppSpacing.lg),
                AsyncValueView(
                  value: _conservar(reporte),
                  onRetry: refrescar,
                  data: (r) => _Resumen(reporte: r),
                ),
                if (_sinActualizar(reporte)) ...[
                  const SizedBox(height: AppSpacing.sm),
                  AvisoReintentar(
                    texto: 'No pudimos actualizar',
                    onRetry: refrescar,
                  ),
                ],
                // Fuera del resumen: se puede marcar aunque este falle.
                if (widget.marcarAsistencia case final marcar?) ...[
                  const SizedBox(height: AppSpacing.lg),
                  PrimaryButton(
                    label: 'Marcar asistencia',
                    icon: Icons.smartphone_rounded,
                    size: ButtonSize.compact,
                    onPressed: () => marcar(context),
                  ),
                ],
              ],
            ),
            AnclaTutorial(
              objetivo: ObjetivoTutorial.selectorAsistencias,
              radio: AppRadius.base,
              child: SegmentedControl<_Vista>(
                selected: _vista,
                onChanged: (v) => setState(() => _vista = v),
                segments: [
                  const Segment(value: _Vista.jornadas, label: 'Jornadas'),
                  Segment(
                    value: _Vista.marcaciones,
                    label: totalMarcaciones == null
                        ? 'Marcaciones'
                        : 'Marcaciones ($totalMarcaciones)',
                  ),
                ],
              ),
            ),
            // La carga y el error del reporte ya se ven arriba.
            if (_vista == _Vista.jornadas)
              if (reporte.value case final r?)
                _Jornadas(
                  // Fines de semana solo si tienen jornada, marcas u horario.
                  dias: [
                    for (final d in r.diasRecientes)
                      if (d.visibleEnListas) d,
                  ],
                  filtro: _filtro,
                  coincide: _coincide,
                  onFiltro: (f) => setState(() => _filtro = f),
                )
              else
                const SizedBox.shrink()
            else
              _Marcaciones(
                value: marcaciones!.valor,
                hoy: ref.watch(businessDayProvider),
                motivoYaVisible: reporte.hasError && !reporte.hasValue,
                onPagina: ref
                    .read(marcacionesMesViewModelProvider.notifier)
                    .irA,
                onRetry: ref
                    .read(marcacionesMesViewModelProvider.notifier)
                    .reintentar,
              ),
          ],
        ),
      ),
    );
  }
}

/// Una recarga fallida no borra lo ya leído de este mismo periodo.
AsyncValue<T> _conservar<T>(AsyncValue<T> v) =>
    v.hasError && v.hasValue ? AsyncData(v.requireValue) : v;

bool _sinActualizar(AsyncValue<Object?> v) => v.hasError && v.hasValue;

// ── Resumen ────────────────────────────────────────────────────────────────

class _Resumen extends StatelessWidget {
  const _Resumen({required this.reporte});

  final ReporteAsistencias reporte;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final big = context.text.displayMedium!;
    final r = reporte.resumen;
    final promedio = r.promedioMinutosDiarios;

    Widget columna(
      String valor,
      String etiqueta,
      Color color, {
      bool divisor = true,
    }) => Expanded(
      child: Container(
        padding: EdgeInsets.only(left: divisor ? AppSpacing.md : 0),
        decoration: divisor
            ? BoxDecoration(
                border: Border(left: BorderSide(color: colors.outlineVariant)),
              )
            : null,
        child: StatValue(
          value: valor,
          label: etiqueta,
          valueStyle: big,
          valueColor: color,
          fit: true,
        ),
      ),
    );

    final indicadores = <(IconData, String, String)>[
      (Icons.schedule_rounded, Fmt.minutes(r.minutosTrabajados), 'Trabajado'),
      if (r.diasSinMarcacion > 0)
        (Icons.event_busy_rounded, '${r.diasSinMarcacion}', 'Sin marcación'),
      if (r.diasMarcacionIncompleta > 0)
        (
          Icons.warning_amber_rounded,
          '${r.diasMarcacionIncompleta}',
          'Incompletas',
        ),
      if (r.diasEnCurso > 0)
        (Icons.pending_outlined, '${r.diasEnCurso}', 'En curso'),
      if (r.diasSinCalcular > 0)
        (Icons.hourglass_empty_rounded, '${r.diasSinCalcular}', 'Sin calcular'),
      if (r.diasSinHorario > 0)
        (Icons.event_note_outlined, '${r.diasSinHorario}', 'Sin horario'),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            columna(
              '${r.diasExigibles}',
              'Exigibles',
              colors.primary,
              divisor: false,
            ),
            const SizedBox(width: AppSpacing.md),
            columna(
              Fmt.minutes(r.minutosAtraso),
              r.cantidadAtrasos == 1
                  ? '1 atraso'
                  : '${r.cantidadAtrasos} atrasos',
              r.minutosAtraso > 0 ? colors.error : colors.onSurface,
            ),
            const SizedBox(width: AppSpacing.md),
            columna(
              promedio == null ? '—' : Fmt.minutes(promedio.round()),
              'Hr/día',
              colors.onSurface,
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.md),
        Wrap(
          spacing: AppSpacing.lg,
          runSpacing: AppSpacing.sm,
          children: [
            for (final (icono, valor, nombre) in indicadores)
              Tooltip(
                message: nombre,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icono, size: 16, color: colors.onSurfaceVariant),
                    const SizedBox(width: AppSpacing.xs),
                    Text(valor, style: context.mono(colors.onSurfaceVariant)),
                  ],
                ),
              ),
          ],
        ),
        if ((reporte.marcasPendientes ?? 0) > 0) ...[
          const SizedBox(height: AppSpacing.md),
          EnRevisionLabel(cantidad: reporte.marcasPendientes!),
        ],
        if (!reporte.controlAsistencia) ...[
          const SizedBox(height: AppSpacing.md),
          const FeedbackBanner(
            type: FeedbackType.error,
            textAlign: TextAlign.start,
            message: 'Control de asistencia deshabilitado',
          ),
        ],
      ],
    );
  }
}

// ── Jornadas ───────────────────────────────────────────────────────────────

class _Jornadas extends StatelessWidget {
  const _Jornadas({
    required this.dias,
    required this.filtro,
    required this.coincide,
    required this.onFiltro,
  });

  final List<DiaAsistencia> dias;
  final _FiltroJornada filtro;
  final bool Function(DiaAsistencia) coincide;
  final ValueChanged<_FiltroJornada> onFiltro;

  @override
  Widget build(BuildContext context) {
    final completas = dias
        .where((d) => d.estado == EstadoAsistencia.completa)
        .length;
    final conAtraso = dias
        .where((d) => d.estado == EstadoAsistencia.conAtraso)
        .length;
    final visibles = dias.where(coincide).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedControl<_FiltroJornada>(
          selected: filtro,
          onChanged: onFiltro,
          segments: [
            Segment(
              value: _FiltroJornada.todas,
              label: 'Todas (${dias.length})',
            ),
            Segment(
              value: _FiltroJornada.completas,
              label: 'Completas ($completas)',
            ),
            Segment(
              value: _FiltroJornada.conAtraso,
              label: 'Atraso ($conAtraso)',
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.section),
        const SectionHeader(title: 'Registros'),
        const SizedBox(height: AppSpacing.md),
        if (visibles.isEmpty)
          const CaptionText('Sin registros')
        else
          GroupedList(
            children: [for (final d in visibles) _JornadaTile(dia: d)],
          ),
      ],
    );
  }
}

class _JornadaTile extends StatefulWidget {
  const _JornadaTile({required this.dia});

  final DiaAsistencia dia;

  @override
  State<_JornadaTile> createState() => _JornadaTileState();
}

class _JornadaTileState extends State<_JornadaTile> {
  bool _abierto = false;

  /// Resumen corto de la incidencia: `2 sin marcar · 220m`,
  /// `+19m atraso · 476m` o `null` si no hay nada que destacar.
  (IconData, String, bool)? _incidencia(DiaAsistencia d) {
    final trabajados = d.minutosTrabajados == null
        ? null
        : '${d.minutosTrabajados}m';
    String con(String texto) =>
        trabajados == null ? texto : '$texto · $trabajados';
    final faltan = marcasFaltantes(d.tramos);
    if (faltan > 0 && d.estado != EstadoAsistencia.enCurso) {
      return (Icons.info_outline_rounded, con('$faltan sin marcar'), false);
    }
    final atraso = d.minutosAtraso ?? 0;
    if (atraso > 0) {
      return (Icons.timer_outlined, con('+${atraso}m atraso'), true);
    }
    final anticipada = d.minutosSalidaAnticipada ?? 0;
    if (anticipada > 0) {
      return (Icons.timer_outlined, con('−${anticipada}m salida'), true);
    }
    if (d.observaciones.isNotEmpty) {
      return (Icons.info_outline_rounded, con('Observación'), false);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final dia = widget.dia;
    final colors = context.colors;
    final incidencia = _incidencia(dia);
    final expandible = dia.observaciones.isNotEmpty;

    return TapScale(
      onTap: () => showDetalleJornadaSheet(context, dia),
      child: Padding(
        padding: AppSpacing.groupedRow,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    Fmt.longDay(dia.fecha),
                    style: context.text.titleMedium,
                  ),
                ),
                EstadoAsistenciaLabel(dia: dia),
              ],
            ),
            if (dia.tramos.isNotEmpty) ...[
              const SizedBox(height: AppSpacing.sm),
              TramosCompactos(tramos: dia.tramos),
            ],
            if (incidencia != null) ...[
              const SizedBox(height: AppSpacing.sm),
              _LineaIncidencia(
                icono: incidencia.$1,
                texto: incidencia.$2,
                color: incidencia.$3 ? colors.error : colors.onSurfaceVariant,
                abierto: _abierto,
                onTap: expandible
                    ? () => setState(() => _abierto = !_abierto)
                    : null,
              ),
              AnimatedSize(
                duration: AppMotion.stateChange,
                alignment: Alignment.topCenter,
                child: _abierto && expandible
                    ? Padding(
                        padding: const EdgeInsets.only(top: AppSpacing.xs),
                        child: Text(
                          dia.observaciones.join('\n'),
                          style: context.text.labelMedium?.copyWith(
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                      )
                    : const SizedBox(width: double.infinity),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _LineaIncidencia extends StatelessWidget {
  const _LineaIncidencia({
    required this.icono,
    required this.texto,
    required this.color,
    required this.abierto,
    this.onTap,
  });

  final IconData icono;
  final String texto;
  final Color color;
  final bool abierto;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final fila = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icono, size: 16, color: color),
        const SizedBox(width: AppSpacing.xs),
        Flexible(
          child: Text(
            texto,
            style: context.text.labelMedium?.copyWith(color: color),
          ),
        ),
        if (onTap != null)
          AnimatedRotation(
            turns: abierto ? 0.5 : 0,
            duration: AppMotion.stateChange,
            child: Icon(Icons.expand_more_rounded, size: 18, color: color),
          ),
      ],
    );
    if (onTap == null) {
      return Align(alignment: Alignment.centerLeft, child: fila);
    }
    return Align(
      alignment: Alignment.centerLeft,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: fila,
        ),
      ),
    );
  }
}

// ── Marcaciones ────────────────────────────────────────────────────────────

/// Marcas agrupadas por día, en el orden en que llegan.
List<(DateTime, List<Marcacion>)> _porDia(List<Marcacion> marcas) {
  final grupos = <(DateTime, List<Marcacion>)>[];
  for (final m in marcas) {
    final dia = Dates.dateOnly(m.fecha);
    if (grupos.isEmpty || grupos.last.$1 != dia) grupos.add((dia, []));
    grupos.last.$2.add(m);
  }
  return grupos;
}

/// Al recargar, lo desplegado sigue en su marca. ManPower puede repetir un
/// registro: el número de repetición evita dos claves iguales.
Key _claveFila(List<Marcacion> marcas, int i) {
  (DateTime, String) id(Marcacion m) => (m.instante, m.fuenteCodigo);
  final m = marcas[i];
  final repeticion = marcas.take(i).where((o) => id(o) == id(m)).length;
  return ValueKey((id(m), repeticion));
}

String _nombreDia(DateTime dia, DateTime hoy) =>
    Dates.isSameDay(dia, hoy) ? 'Hoy' : Fmt.longDay(dia);

class _Marcaciones extends StatelessWidget {
  const _Marcaciones({
    required this.value,
    required this.hoy,
    required this.motivoYaVisible,
    required this.onPagina,
    required this.onRetry,
  });

  final AsyncValue<PaginaMarcaciones> value;
  final DateTime hoy;

  /// El reporte también falló: el porqué ya se lee arriba y no se repite.
  final bool motivoYaVisible;
  final ValueChanged<int> onPagina;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Marcaciones',
          trailing: value.hasValue
              ? CaptionText('Total: ${value.value!.total}')
              : null,
        ),
        const SizedBox(height: AppSpacing.md),
        if (_sinActualizar(value)) ...[
          AvisoReintentar(texto: 'No pudimos actualizar', onRetry: onRetry),
          const SizedBox(height: AppSpacing.sm),
        ],
        if (motivoYaVisible && value.hasError && !value.hasValue)
          AvisoReintentar(
            texto: 'No pudimos cargar tus marcas',
            onRetry: onRetry,
          )
        else
          AsyncValueView(
            value: _conservar(value),
            onRetry: onRetry,
            data: (p) {
              if (p.totalPages == 0) {
                return const CaptionText('Sin marcaciones');
              }
              // La página quedó fuera del total: el ViewModel ya pasa a la
              // última válida; mientras tanto no se dibuja nada.
              if (p.page > p.totalPages) return const SizedBox(height: 48);
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (final (dia, marcas) in _porDia(p.data)) ...[
                    GroupedList(
                      header: _nombreDia(dia, hoy),
                      children: [
                        for (final (i, m) in marcas.indexed)
                          MarcaFila(key: _claveFila(marcas, i), marca: m),
                      ],
                    ),
                    const SizedBox(height: AppSpacing.lg),
                  ],
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.xs,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: _PaginaBoton(
                              label: 'Anterior',
                              onTap: p.tieneAnterior
                                  ? () => onPagina(p.page - 1)
                                  : null,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            'Página ${p.page} de ${p.totalPages}',
                            textAlign: TextAlign.center,
                            style: context.text.labelMedium?.copyWith(
                              color: variant,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerRight,
                            child: _PaginaBoton(
                              label: 'Siguiente',
                              onTap: p.tieneSiguiente
                                  ? () => onPagina(p.page + 1)
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }
}

class _PaginaBoton extends StatelessWidget {
  const _PaginaBoton({required this.label, required this.onTap});

  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    return Opacity(
      opacity: enabled ? 1 : 0.5,
      child: TapScale(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
          child: Text(
            label,
            style: context.text.labelMedium?.copyWith(
              color: enabled
                  ? context.colors.primary
                  : context.colors.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}

/// "Diciembre 2026 ⌄" en la cabecera: al tocarlo se elige otro mes.
class _SelectorMes extends ConsumerWidget {
  const _SelectorMes({required this.mes});

  final DateTime mes;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final colors = context.colors;
    final elegido = ref.watch(mesAsistenciasProvider) != null;
    final color = elegido ? colors.primary : colors.onSurfaceVariant;
    return TapScale(
      semanticLabel: 'Mes ${Fmt.monthYear(mes)}. Cambiar mes',
      onTap: () => _elegirMes(context, ref, mes),
      child: Container(
        padding: const EdgeInsets.fromLTRB(
          AppSpacing.md,
          AppSpacing.xs,
          AppSpacing.sm,
          AppSpacing.xs,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerHighest.withValues(alpha: 0.6),
          borderRadius: AppRadius.fullAll,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                Fmt.monthYear(mes),
                style: context.text.labelLarge?.copyWith(color: color),
              ),
            ),
            const SizedBox(width: 2),
            Icon(Icons.expand_more_rounded, size: 18, color: color),
          ],
        ),
      ),
    );
  }
}

Future<void> _elegirMes(
  BuildContext context,
  WidgetRef ref,
  DateTime actual,
) async {
  final hoy = ref.read(businessDayProvider);
  final elegido = await showAppBottomSheet<DateTime>(
    context,
    builder: (sheet) {
      final colors = sheet.colors;
      final meses = mesesDisponibles(hoy);
      return BottomSheetLayout(
        title: 'Elegir mes',
        subtitle: const CaptionText('Últimos 12 meses'),
        children: [
          GroupedList(
            children: [
              for (final (i, m) in meses.indexed)
                TapScale(
                  semanticLabel: Fmt.monthYear(m),
                  onTap: () => Navigator.of(sheet).pop(m),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: AppSpacing.lg,
                      vertical: AppSpacing.md,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            Fmt.monthYear(m),
                            style: sheet.text.bodyLarge,
                          ),
                        ),
                        if (i == 0)
                          const Padding(
                            padding: EdgeInsets.only(right: AppSpacing.sm),
                            child: CaptionText('Mes actual'),
                          ),
                        SizedBox(
                          width: 24,
                          child:
                              m.year == actual.year && m.month == actual.month
                              ? Icon(
                                  Icons.check_rounded,
                                  size: 20,
                                  color: colors.primary,
                                )
                              : null,
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ],
      );
    },
  );
  if (elegido == null) return;
  HapticFeedback.selectionClick();
  ref.read(mesAsistenciasProvider.notifier).elegir(elegido);
}
