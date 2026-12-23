import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../shared/presentation/async_value_view.dart';
import '../../../shared/presentation/empleado_header.dart';
import '../../../shared/presentation/pagina_sin_empleado.dart';
import '../../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../domain/vacaciones.dart';
import 'detalle_solicitud_sheet.dart';
import 'solicitar_vacaciones_sheet.dart';
import 'vacaciones_view_model.dart';
import 'widgets/solicitud_tile.dart';

enum _FiltroSolicitud { todas, aprobadas, canceladas }

/// Mis vacaciones: saldo, solicitudes con acciones y movimientos de la cuenta.
class VacacionesPage extends ConsumerStatefulWidget {
  const VacacionesPage({super.key});

  @override
  ConsumerState<VacacionesPage> createState() => _VacacionesPageState();
}

class _VacacionesPageState extends ConsumerState<VacacionesPage> {
  _FiltroSolicitud _filtro = _FiltroSolicitud.todas;

  static bool _cancelada(SolicitudVacaciones s) =>
      s.estado == EstadoSolicitud.anulada ||
      s.estado == EstadoSolicitud.rechazada;

  bool _coincide(SolicitudVacaciones s) => switch (_filtro) {
    _FiltroSolicitud.todas => true,
    _FiltroSolicitud.aprobadas => s.estado == EstadoSolicitud.aprobada,
    _FiltroSolicitud.canceladas => _cancelada(s),
  };

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(vacacionesViewModelProvider);
    final usuario = ref.watch(usuarioActualProvider);
    if (!usuario.tieneEmpleado) {
      return const PaginaSinEmpleado(titulo: 'Vacaciones');
    }

    Future<void> refrescar() async {
      ref.invalidate(vacacionesViewModelProvider);
      await ref.read(vacacionesViewModelProvider.future);
    }

    return PageScaffold(
      header: const EmpleadoHeader(),
      body: RefreshIndicator.adaptive(
        onRefresh: refrescar,
        child: estado.when(
          skipLoadingOnReload: true,
          loading: () => _SinDatos(estado),
          error: (_, _) => _SinDatos(estado, onRetry: refrescar),
          data: (data) {
            final solicitudes = data.solicitudes;
            final aprobadas = solicitudes
                .where((s) => s.estado == EstadoSolicitud.aprobada)
                .length;
            final canceladas = solicitudes.where(_cancelada).length;
            final visibles = solicitudes.where(_coincide).toList();
            final saldo = data.saldo;

            return PageScrollView(
              children: [
                if (saldo == null)
                  _SinCuenta(visible: data.visible)
                else
                  _Saldo(
                    saldo: saldo,
                    puedeSolicitar: usuario.puede(PermisoVacaciones.crear),
                  ),
                SegmentedControl<_FiltroSolicitud>(
                  selected: _filtro,
                  onChanged: (f) => setState(() => _filtro = f),
                  segments: [
                    Segment(
                      value: _FiltroSolicitud.todas,
                      label: 'Todas (${solicitudes.length})',
                    ),
                    Segment(
                      value: _FiltroSolicitud.aprobadas,
                      label: 'Aprobadas ($aprobadas)',
                    ),
                    Segment(
                      value: _FiltroSolicitud.canceladas,
                      label: 'Canceladas ($canceladas)',
                    ),
                  ],
                ),
                // Filas sueltas: el ListView solo construye las visibles.
                const SectionHeader(title: 'Mis solicitudes'),
                if (visibles.isEmpty)
                  CaptionText(
                    solicitudes.isEmpty
                        ? 'Aún no tienes solicitudes de vacaciones.'
                        : 'No hay solicitudes con este filtro.',
                  )
                else
                  ...GroupedRow.rows([
                    for (final s in visibles) _SolicitudFila(solicitud: s),
                  ]),
                if (data.cuenta != null)
                  ..._movimientos(data.cuenta!, data.solicitudes),
              ],
            );
          },
        ),
      ),
    );
  }
}

/// La página mientras carga o si la carga falla: con su título y desplazable,
/// para que el mensaje no quede bajo el encabezado y se pueda deslizar para
/// actualizar.
class _SinDatos extends StatelessWidget {
  const _SinDatos(this.estado, {this.onRetry});

  final AsyncValue<VacacionesState> estado;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) => PageScrollView(
    children: [
      const SectionHeader(title: 'Vacaciones', large: true),
      AsyncValueView(
        value: estado,
        onRetry: onRetry,
        data: (_) => const SizedBox.shrink(),
      ),
    ],
  );
}

class _SinCuenta extends StatelessWidget {
  const _SinCuenta({required this.visible});

  /// `false`: sin permiso para ver saldo e historial.
  final bool visible;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SectionHeader(title: 'Vacaciones', large: true),
        const SizedBox(height: AppSpacing.lg),
        FeedbackBanner(
          type: visible ? FeedbackType.error : FeedbackType.warning,
          textAlign: TextAlign.start,
          message: visible
              ? 'No tienes una cuenta activa de vacaciones. '
                    'Comunícate con Recursos Humanos.'
              : 'No tienes permiso para ver tu saldo ni tu historial.',
        ),
      ],
    );
  }
}

class _Saldo extends StatelessWidget {
  const _Saldo({required this.saldo, required this.puedeSolicitar});

  final SaldoVacaciones saldo;
  final bool puedeSolicitar;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final cuenta = saldo.cuenta;
    final porcentaje = (saldo.porcentajeSaldo * 100).round();
    final periodo = cuenta.periodoActual;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Vacaciones',
          large: true,
          trailing: CaptionText(
            'Periodo ${periodo?.fechaAdquisicion.year ?? BusinessClock.today().year}',
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        AnclaTutorial(
          objetivo: ObjetivoTutorial.saldoVacaciones,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      Fmt.dias(saldo.saldo),
                      style: context.text.displayMedium?.copyWith(
                        color: saldo.saldo < 0 ? colors.error : colors.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(height: AppSpacing.xs),
                    Text(
                      'Saldo de ${Fmt.number(saldo.anual)} asignados',
                      style: context.text.bodyMedium?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: AppSpacing.md),
              StatValue(
                value: Fmt.number(saldo.pendientes),
                label: 'Pedido',
                crossAxisAlignment: CrossAxisAlignment.end,
              ),
              const SizedBox(width: AppSpacing.xl),
              StatValue(
                value: Fmt.number(saldo.anual),
                label: 'Anual',
                crossAxisAlignment: CrossAxisAlignment.end,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.md),
        ClipRRect(
          borderRadius: AppRadius.fullAll,
          child: SizedBox(
            height: 8,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: saldo.porcentajeSaldo),
              duration: AppMotion.surfaceEnter * 2,
              curve: AppMotion.enterCurve,
              builder: (_, v, _) => LinearProgressIndicator(
                value: v,
                backgroundColor: colors.surfaceContainerHighest,
                valueColor: AlwaysStoppedAnimation(colors.primary),
              ),
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.xs),
        Row(
          children: [
            Expanded(
              child: CaptionText(
                '${Fmt.number(saldo.saldo)} de ${Fmt.dias(saldo.anual)}'
                '${saldo.pendientes > 0 ? ' · ${Fmt.number(saldo.pendientes)} por aprobar' : ''}',
              ),
            ),
            CaptionText('$porcentaje%'),
          ],
        ),
        if (cuenta.saldoNegativo) ...[
          const SizedBox(height: AppSpacing.md),
          FeedbackBanner(
            type: FeedbackType.error,
            textAlign: TextAlign.start,
            message:
                'Tienes un anticipo de ${Fmt.dias(cuenta.deudaAnticipada)} '
                '(saldo ${Fmt.number(cuenta.saldo)}).',
          ),
        ],
        if (puedeSolicitar) ...[
          const SizedBox(height: AppSpacing.lg),
          PrimaryButton(
            label: 'Solicitar vacaciones',
            icon: Icons.event_available_outlined,
            size: ButtonSize.compact,
            onPressed: () => showSolicitarVacacionesSheet(context),
          ),
        ],
      ],
    );
  }
}

/// Fila de solicitud: ícono de estado, fechas, folio y días. Las acciones
/// (editar, reprogramar, anular) viven en el detalle.
class _SolicitudFila extends StatelessWidget {
  const _SolicitudFila({required this.solicitud});

  final SolicitudVacaciones solicitud;

  @override
  Widget build(BuildContext context) {
    return TapScale(
      onTap: () => showDetalleSolicitudSheet(context, solicitud.id),
      child: Padding(
        padding: AppSpacing.groupedRow,
        child: SolicitudResumen(solicitud: solicitud),
      ),
    );
  }
}

/// Movimientos del saldo del periodo (`/vacaciones/mi-cuenta`).
/// Encabezado y filas de movimientos de la cuenta, como elementos sueltos
/// del [PageScrollView] (crecen con los años).
List<Widget> _movimientos(
  CuentaVacaciones cuenta,
  List<SolicitudVacaciones> solicitudes,
) {
  final periodo = cuenta.periodoActual;
  final folioPorMovimiento = {
    for (final s in solicitudes)
      if (s.movimientoId != null) s.movimientoId!: s.folioVisible,
  };
  return [
    SectionHeader(
      title: 'Periodos y movimientos',
      trailing: periodo == null
          ? null
          : CaptionText('Aniversario ${periodo.aniversario}'),
    ),
    if (cuenta.movimientos.isEmpty)
      const CaptionText('Tu cuenta aún no tiene movimientos.')
    else
      ...GroupedRow.rows([
        for (final m in cuenta.movimientos)
          _MovimientoFila(movimiento: m, folio: folioPorMovimiento[m.id]),
      ]),
  ];
}

class _MovimientoFila extends StatelessWidget {
  const _MovimientoFila({required this.movimiento, this.folio});

  final MovimientoVacaciones movimiento;
  final String? folio;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final m = movimiento;
    return Padding(
      padding: AppSpacing.groupedRow,
      child: Row(
        children: [
          Icon(
            m.dias < 0
                ? Icons.do_not_disturb_on_outlined
                : Icons.add_circle_outline_rounded,
            size: 22,
            color: m.revertido
                ? variant
                : m.dias < 0
                ? colors.error
                : colors.primary,
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  m.tipo.etiqueta,
                  style: context.text.titleMedium?.copyWith(
                    decoration: m.revertido ? TextDecoration.lineThrough : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  [
                    Fmt.date(m.fechaEfectiva),
                    ?(folio ?? m.registradoPor),
                    if (m.revertido) 'Revertido',
                  ].join(' · '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.text.labelMedium?.copyWith(color: variant),
                ),
              ],
            ),
          ),
          const SizedBox(width: AppSpacing.md),
          Text(
            Fmt.signed(m.dias),
            style: context.mono(m.dias < 0 ? colors.error : colors.primary),
          ),
        ],
      ),
    );
  }
}
