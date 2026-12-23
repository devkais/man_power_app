import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/utils/business_clock.dart';
import '../../../core/utils/business_day.dart';
import '../../../core/utils/dates.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../shared/presentation/async_value_view.dart';
import '../../../shared/presentation/empleado_header.dart';
import '../../../shared/presentation/refrescar.dart';
import '../../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../../asistencias/public/domain.dart';
import '../../asistencias/public/providers.dart';
import '../../asistencias/public/ui.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../../vacaciones/public/providers.dart';
import '../../vacaciones/public/ui.dart';
import 'jornada_hoy_view_model.dart';

/// Inicio: jornada de hoy, resumen de vacaciones y asistencias recientes. Sin
/// empleado vinculado no hay nada de eso que consultar ni que hacer: el motivo
/// lo dice la franja del shell.
class InicioPage extends ConsumerWidget {
  const InicioPage({
    super.key,
    required this.verAsistencias,
    required this.marcarAsistencia,
  });

  /// Abre «Marcar asistencia» sin que Inicio conozca ese módulo.
  final void Function(BuildContext context) marcarAsistencia;

  /// Abre la pestaña Asistencias. La navegación la decide `app/` (ver
  /// `app_destinations.dart`): Inicio no conoce las rutas.
  final void Function(BuildContext context) verAsistencias;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tieneEmpleado = ref.watch(
      usuarioActualProvider.select((u) => u.tieneEmpleado),
    );
    if (!tieneEmpleado) {
      return const PageScaffold(
        header: EmpleadoHeader(),
        body: PageScrollView(children: [_HoySinEmpleado()]),
      );
    }
    return PageScaffold(
      header: const EmpleadoHeader(),
      body: RefreshIndicator.adaptive(
        onRefresh: () async {
          ref.read(refrescarDatosProvider)();
          try {
            await ref.read(
              reporteAsistenciasProvider(ref.read(periodoRecienteProvider))
                  .future,
            );
          } on Object {
            // La pantalla ya muestra el error.
          }
        },
        child: PageScrollView(
          children: [
            _JornadaHoySection(marcarAsistencia: marcarAsistencia),
            const _VacacionesSection(),
            _AsistenciasRecientesSection(verAsistencias: verAsistencias),
          ],
        ),
      ),
    );
  }
}

// ── Jornada de hoy ─────────────────────────────────────────────────────────

class _TarjetaHoy extends StatelessWidget {
  const _TarjetaHoy({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        color: colors.surfaceContainerLow,
        borderRadius: BorderRadius.circular(AppRadius.xl),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    );
  }
}

class _TituloHoy extends ConsumerWidget {
  const _TituloHoy({this.estado});

  final EstadoJornadaHoy? estado;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Wrap(
    // Con texto ampliado no caben juntos: el chip baja.
    alignment: WrapAlignment.spaceBetween,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: AppSpacing.sm,
    runSpacing: AppSpacing.xs,
    children: [
      Text('Hoy', style: context.text.headlineLarge),
      _ChipEstado(
        estado: estado,
        fecha: Fmt.shortDay(ref.watch(businessDayProvider)),
      ),
    ],
  );
}

class _HoySinEmpleado extends StatelessWidget {
  const _HoySinEmpleado();

  @override
  Widget build(BuildContext context) => const _TarjetaHoy(
    children: [
      _TituloHoy(),
      SizedBox(height: AppSpacing.md),
      CaptionText('Sin registros'),
    ],
  );
}

class _JornadaHoySection extends ConsumerWidget {
  const _JornadaHoySection({required this.marcarAsistencia});

  final void Function(BuildContext context) marcarAsistencia;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final jornada = ref.watch(jornadaHoyViewModelProvider);
    final j = jornada.value;
    final dia = j?.dia;
    final aviso = _aviso(jornada);

    return AnclaTutorial(
      objetivo: ObjetivoTutorial.tarjetaHoy,
      radio: AppRadius.xl,
      child: _TarjetaHoy(
        children: [
          TapScale(
            onTap: dia == null
                ? null
                : () => showDetalleJornadaSheet(context, dia),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _TituloHoy(estado: j?.estado),
                const SizedBox(height: AppSpacing.lg),
                if (j != null)
                  // Contador, porcentaje, línea de tiempo y colores dependen
                  // de la hora: se recalculan al cambiar cada minuto.
                  _CadaMinuto(
                    builder: (ahora) => _Jornada(j: j, ahora: ahora),
                  )
                else if (jornada.hasError)
                  Text(
                    '—',
                    semanticsLabel: 'Tiempo trabajado hoy sin información',
                    style: context.text.displayMedium,
                  )
                else
                  const Center(child: CircularProgressIndicator.adaptive()),
              ],
            ),
          ),
          if (aviso != null) ...[
            const SizedBox(height: AppSpacing.sm),
            AvisoReintentar(
              texto: aviso,
              onRetry: ref.read(refrescarAsistenciasProvider),
            ),
          ],
          const SizedBox(height: AppSpacing.lg),
          AnclaTutorial(
            objetivo: ObjetivoTutorial.marcarAsistencia,
            radio: AppRadius.xl,
            child: PrimaryButton(
              label: 'Marcar asistencia',
              icon: Icons.smartphone_rounded,
              size: ButtonSize.compact,
              onPressed: () => marcarAsistencia(context),
            ),
          ),
        ],
      ),
    );
  }

  /// Qué no se pudo leer de hoy; `null` si no falta nada.
  static String? _aviso(AsyncValue<JornadaHoyState> jornada) {
    final j = jornada.value;
    if (j == null) {
      return jornada.hasError ? 'No pudimos actualizar tu jornada' : null;
    }
    if (j.errorMarcaciones) return 'No pudimos cargar tus marcas';
    if (j.vivo?.origen == OrigenJornada.insuficiente) {
      return 'Información incompleta';
    }
    return j.sinActualizar ? 'No pudimos actualizar' : null;
  }
}

/// Cifra, línea de tiempo y marcas de hoy al minuto [ahora].
class _Jornada extends StatelessWidget {
  const _Jornada({required this.j, required this.ahora});

  final JornadaHoyState j;
  final int ahora;

  @override
  Widget build(BuildContext context) {
    final vivo = j.vivo;
    final huecos = j.huecos;
    final tonos = tonosDeMarcas(
      huecos,
      esperadas: j.esperadas,
      ahora: ahora,
      minutosRequeridos: j.requeridos,
    );
    final aclarar =
        vivo != null &&
        (vivo.marcasEnRevision > 0 ||
            (vivo.origen == OrigenJornada.oficial && vivo.tieneTramoAbierto));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Progreso(jornada: vivo, ahora: ahora, requeridos: j.requeridos),
        if (j.referencia.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          _LineaJornada(
            tramos: j.referencia,
            ahora: j.hayMarcas ? ahora : null,
          ),
        ],
        if (huecos.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.md),
          if (vivo?.origen == OrigenJornada.oficial)
            MarcasEnPildoras.deTramos(j.tramos, tonos: tonos)
          else
            MarcasEnPildoras.deMarcas(
              [for (final m in j.marcas) m.fecha],
              huecos.length,
              tonos: tonos,
              fuentes: [for (final m in j.marcas) m.fuente],
            ),
        ] else if (vivo == null) ...[
          const SizedBox(height: AppSpacing.md),
          const CaptionText('Cargando…'),
        ] else if (vivo.origen != OrigenJornada.insuficiente) ...[
          const SizedBox(height: AppSpacing.md),
          const CaptionText('Sin marcas hoy'),
        ],
        if (aclarar) ...[
          const SizedBox(height: AppSpacing.sm),
          NotaOrigenJornada(jornada: vivo, compacta: true),
        ],
      ],
    );
  }
}

/// "● En jornada · Mié 9 dic": el punto late mientras se está trabajando.
class _ChipEstado extends StatelessWidget {
  const _ChipEstado({required this.estado, required this.fecha});

  /// `null` si aún no se sabe: solo se muestra la fecha.
  final EstadoJornadaHoy? estado;
  final String fecha;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final oscuro = Theme.of(context).brightness == Brightness.dark;
    final punto = switch (estado) {
      EstadoJornadaHoy.sinMarcas || null => colors.outline,
      EstadoJornadaHoy.enJornada => context.kais.success,
      EstadoJornadaHoy.enPausa => context.kais.pending,
      EstadoJornadaHoy.completa => colors.primary,
    };
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: oscuro
            ? colors.surfaceContainerHigh
            : colors.surfaceContainerLowest,
        borderRadius: AppRadius.fullAll,
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Punto(color: punto, late: estado == EstadoJornadaHoy.enJornada),
          const SizedBox(width: AppSpacing.xs),
          Flexible(
            child: Text(
              estado == null ? fecha : '${estado!.etiqueta} · $fecha',
              style: context.text.labelSmall?.copyWith(color: colors.onSurface),
            ),
          ),
        ],
      ),
    );
  }
}

class _Punto extends StatefulWidget {
  const _Punto({required this.color, required this.late});

  final Color color;
  final bool late;

  @override
  State<_Punto> createState() => _PuntoState();
}

class _PuntoState extends State<_Punto> with SingleTickerProviderStateMixin {
  late final _latido = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1000),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _actualizar();
  }

  @override
  void didUpdateWidget(_Punto old) {
    super.didUpdateWidget(old);
    _actualizar();
  }

  /// Late solo en jornada y si el sistema no pide reducir el movimiento.
  void _actualizar() {
    final animar = widget.late && !MediaQuery.disableAnimationsOf(context);
    if (animar && !_latido.isAnimating) {
      _latido.repeat(reverse: true);
    } else if (!animar) {
      _latido
        ..stop()
        ..value = 1;
    }
  }

  @override
  void dispose() {
    _latido.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween<double>(begin: 0.35, end: 1).animate(_latido),
    child: Container(
      width: 8,
      height: 8,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    ),
  );
}

/// "7h 32m trabajadas" con "94% de 8h" y "3/4 marcas" a la derecha. Si el
/// cálculo es una estimación dice "estimadas"; sin información suficiente
/// no muestra cifra.
class _Progreso extends StatelessWidget {
  const _Progreso({
    required this.jornada,
    required this.ahora,
    required this.requeridos,
  });

  final JornadaEnVivo? jornada;
  final int ahora;
  final int requeridos;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final minutos = jornada?.minutosEn(ahora);
    final texto = minutos == null ? '—' : horasMinutos(minutos);
    final porcentaje = minutos == null || requeridos <= 0
        ? null
        : (minutos * 100 / requeridos).floor();
    final marcadas = jornada?.marcasRegistradas ?? 0;
    final posiciones = jornada?.marcas.length ?? 0;
    final estimada = jornada?.esEstimada ?? false;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Semantics(
            label: minutos == null
                ? 'Tiempo trabajado hoy sin información suficiente'
                : estimada
                ? '$texto estimadas hoy con tus marcas: ManPower aún no '
                      'calcula la jornada'
                : '$texto trabajadas hoy',
            excludeSemantics: true,
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: texto,
                    style: context.text.displayMedium?.copyWith(
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (minutos != null)
                    TextSpan(
                      text: estimada ? '  estimadas' : '  trabajadas',
                      style: context.text.bodyMedium?.copyWith(color: variant),
                    ),
                ],
              ),
              // Con texto ampliado, «trabajadas» baja en lugar de cortarse.
              maxLines: 2,
            ),
          ),
        ),
        const SizedBox(width: AppSpacing.sm),
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              '${porcentaje == null ? '—' : '$porcentaje%'} de '
              '${Fmt.minutes(requeridos)}',
              style: context.text.labelMedium?.copyWith(
                color: colors.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 2),
            if (posiciones > 0)
              Text(
                '$marcadas/$posiciones marcas',
                style: context.text.labelSmall?.copyWith(color: variant),
              ),
          ],
        ),
      ],
    );
  }
}

/// Barra de la jornada: un bloque por tramo (proporcional a su duración)
/// separado por las pausas, que se llena con el avance de la hora.
/// Debajo: inicio, almuerzo y fin.
class _LineaJornada extends StatelessWidget {
  const _LineaJornada({required this.tramos, this.ahora});

  final List<TramoJornada> tramos;

  /// Minuto actual del día; `null` deja la barra vacía (sin marcas hoy).
  final int? ahora;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final pista = colors.surfaceContainerHighest;
    final pausa = pausaEntreTramos(tramos);
    const r = Radius.circular(AppRadius.full);
    final ultimo = tramos.length - 1;

    final bloques = <Widget>[];
    for (final (i, t) in tramos.indexed) {
      final inicio = minutoDeHora(t.inicioEsperado)!;
      final fin = minutoDeHora(t.finEsperado)!;
      if (i > 0) {
        final finAnterior = minutoDeHora(tramos[i - 1].finEsperado)!;
        final hueco = inicio - finAnterior;
        if (hueco > 0) {
          bloques.add(
            Expanded(
              flex: hueco,
              child: Container(
                decoration: BoxDecoration(
                  color: pista,
                  borderRadius: BorderRadius.circular(AppRadius.sm / 2),
                ),
              ),
            ),
          );
        }
      }
      final avance = ahora == null || fin <= inicio
          ? 0.0
          : ((ahora! - inicio) / (fin - inicio)).clamp(0.0, 1.0);
      final forma = BorderRadius.horizontal(
        left: i == 0 ? r : Radius.zero,
        right: i == ultimo ? r : Radius.zero,
      );
      bloques.add(
        Expanded(
          flex: math.max(1, fin - inicio),
          child: ClipRRect(
            borderRadius: forma,
            child: ColoredBox(
              color: pista,
              child: FractionallySizedBox(
                alignment: Alignment.centerLeft,
                widthFactor: avance,
                heightFactor: 1,
                child: ColoredBox(color: colors.primary),
              ),
            ),
          ),
        ),
      );
    }

    final estilo = context.mono(colors.onSurfaceVariant).copyWith(fontSize: 11);
    return Semantics(
      label: 'Progreso de la jornada',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 8,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, b) in bloques.indexed) ...[
                  if (i > 0) const SizedBox(width: 4),
                  b,
                ],
              ],
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Row(
            children: [
              Text(Fmt.time(tramos.first.inicioEsperado), style: estilo),
              Expanded(
                child: Text(
                  pausa == null
                      ? ''
                      : 'Almuerzo ${Fmt.timeRange(pausa.$1, pausa.$2, sep: '–')}',
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: estilo,
                ),
              ),
              Text(Fmt.time(tramos.last.finEsperado), style: estilo),
            ],
          ),
        ],
      ),
    );
  }
}

/// Reconstruye [builder] con el minuto actual del día, al cambiar cada minuto.
class _CadaMinuto extends StatefulWidget {
  const _CadaMinuto({required this.builder});

  final Widget Function(int ahora) builder;

  @override
  State<_CadaMinuto> createState() => _CadaMinutoState();
}

class _CadaMinutoState extends State<_CadaMinuto> {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _programar();
  }

  void _programar() {
    final ahora = BusinessClock.now();
    _timer = Timer(
      Duration(seconds: 60 - ahora.second, milliseconds: -ahora.millisecond),
      () {
        if (!mounted) return;
        setState(() {});
        _programar();
      },
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      widget.builder(minutoDelDia(BusinessClock.now()));
}

// ── Vacaciones ─────────────────────────────────────────────────────────────

class _VacacionesSection extends ConsumerWidget {
  const _VacacionesSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final estado = ref.watch(vacacionesViewModelProvider);
    final usuario = ref.watch(usuarioActualProvider);
    final colors = context.colors;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Vacaciones',
          trailing: usuario.puede(PermisoVacaciones.crear)
              ? LinkButton(
                  label: 'Solicitar',
                  onPressed: () => showSolicitarVacacionesSheet(context),
                )
              : null,
        ),
        const SizedBox(height: AppSpacing.md),
        AsyncValueView(
          value: estado,
          onRetry: () => ref.invalidate(vacacionesViewModelProvider),
          data: (data) {
            final saldo = data.saldo;
            final ultima = data.ultimaSolicitud;
            if (saldo == null) {
              return CaptionText(
                data.visible
                    ? 'No tienes una cuenta activa de vacaciones.'
                    : 'No tienes permiso para ver tu saldo de vacaciones.',
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: StatValue(
                          value: Fmt.dias(saldo.saldo),
                          label:
                              'Saldo de ${Fmt.number(saldo.anual)} asignados',
                          valueStyle: context.text.displayMedium,
                          valueColor: saldo.saldo < 0
                              ? colors.error
                              : colors.primary,
                        ),
                      ),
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
                if (ultima != null) ...[
                  const SizedBox(height: AppSpacing.md),
                  const Divider(),
                  TapScale(
                    onTap: () => showDetalleSolicitudSheet(context, ultima.id),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                      child: SolicitudResumen(
                        solicitud: ultima,
                        mostrarEstado: true,
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}

// ── Asistencias recientes ──────────────────────────────────────────────────

class _AsistenciasRecientesSection extends ConsumerWidget {
  const _AsistenciasRecientesSection({required this.verAsistencias});

  final void Function(BuildContext context) verAsistencias;

  static const _maximo = 3;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reporte = ref.watch(
      reporteAsistenciasProvider(ref.watch(periodoRecienteProvider)),
    );
    final hoy = ref.watch(businessDayProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(
          title: 'Asistencias recientes',
          trailing: LinkButton(
            label: 'Ver todas',
            onPressed: () => verAsistencias(context),
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        AsyncValueView(
          // Una recarga fallida no borra lo ya leído (lo avisa la tarjeta Hoy).
          value: reporte.hasError && reporte.hasValue
              ? AsyncData(reporte.requireValue)
              : reporte,
          onRetry: ref.read(refrescarAsistenciasProvider),
          data: (r) {
            // Días anteriores a hoy que tengan jornada (no libres).
            final recientes = r.diasRecientes
                .where(
                  (d) =>
                      d.visibleEnListas &&
                      d.tramos.isNotEmpty &&
                      !Dates.isSameDay(d.fecha, hoy),
                )
                .take(_maximo)
                .toList();
            if (recientes.isEmpty) {
              return const CaptionText('Sin jornadas recientes');
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (i, d) in recientes.indexed) ...[
                  if (i > 0) const Divider(),
                  TapScale(
                    onTap: () => showDetalleJornadaSheet(context, d),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: AppSpacing.md,
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  Fmt.longDay(d.fecha),
                                  style: context.text.titleMedium,
                                ),
                              ),
                              EstadoAsistenciaLabel(dia: d),
                            ],
                          ),
                          const SizedBox(height: AppSpacing.xs),
                          TramosCompactos(tramos: d.tramos),
                        ],
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ],
    );
  }
}
