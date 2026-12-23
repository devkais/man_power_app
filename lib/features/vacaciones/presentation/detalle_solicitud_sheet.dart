import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/utils/business_day.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../../auth/public/domain.dart';
import '../../auth/public/providers.dart';
import '../domain/vacaciones.dart';
import 'anulacion_solicitud_view_model.dart';
import 'cambios_sin_guardar_providers.dart';
import 'solicitar_vacaciones_sheet.dart';
import 'solicitud_vacaciones_view_model.dart';
import 'vacaciones_view_model.dart';
import 'widgets/motivo_field.dart';
import 'widgets/solicitud_tile.dart';

/// Abre el detalle de una solicitud.
Future<void> showDetalleSolicitudSheet(BuildContext context, int solicitudId) =>
    showAppBottomSheet<void>(
      context,
      builder: (_) => DetalleSolicitudSheet(solicitudId: solicitudId),
    );

/// Acciones disponibles para una solicitud según estado, fecha y permisos.
/// El servidor tiene la última palabra; esto solo decide qué botones mostrar.
@immutable
class AccionesSolicitud {
  AccionesSolicitud(SolicitudVacaciones s, Usuario u, DateTime hoy)
    : editar = u.puede(PermisoVacaciones.editar) && s.puedeEditarse(hoy),
      reprogramar =
          u.puede(PermisoVacaciones.programar) && s.puedeReprogramarse(hoy),
      anular = u.puede(PermisoVacaciones.anular) && s.puedeAnularse(hoy);

  final bool editar;
  final bool reprogramar;
  final bool anular;

  bool get alguna => editar || reprogramar || anular;
}

/// Edita, reprograma o anula reutilizando los sheets correspondientes.
abstract final class AccionSolicitud {
  static Future<void> editar(BuildContext context, SolicitudVacaciones s) =>
      showSolicitarVacacionesSheet(
        context,
        modo: ModoSolicitud.editar,
        solicitud: s,
      );

  static Future<void> reprogramar(
    BuildContext context,
    SolicitudVacaciones s,
  ) => showSolicitarVacacionesSheet(
    context,
    modo: ModoSolicitud.reprogramar,
    solicitud: s,
  );

  static Future<void> anular(BuildContext context, SolicitudVacaciones s) =>
      showAppBottomSheet<void>(
        context,
        builder: (_) => AnularSolicitudSheet(solicitud: s),
      );
}

class DetalleSolicitudSheet extends ConsumerWidget {
  const DetalleSolicitudSheet({super.key, required this.solicitudId});

  final int solicitudId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Se lee del estado para reflejar cambios (p. ej. tras anular).
    final s = ref.watch(vacacionesViewModelProvider).value?.porId(solicitudId);
    if (s == null) {
      return const BottomSheetLayout(
        title: 'Detalle de solicitud',
        children: [CaptionText('La solicitud ya no está disponible.')],
      );
    }

    final colors = context.colors;
    final variant = colors.onSurfaceVariant;
    final usuario = ref.watch(usuarioActualProvider);
    // Observa el día de negocio: a medianoche los botones se actualizan.
    final hoy = ref.watch(businessDayProvider);
    final acciones = AccionesSolicitud(s, usuario, hoy);
    final (icono, color) = estiloEstadoSolicitud(context, s.estado);

    final resolvio = switch (s.estado) {
      EstadoSolicitud.aprobada => 'Aprobó',
      EstadoSolicitud.rechazada => 'Rechazó',
      EstadoSolicitud.anulada => 'Anuló',
      _ => 'Resuelto',
    };
    final datos = [
      InfoChip(
        icon: Icons.account_tree_outlined,
        label: 'Origen',
        value: s.origen.codigo,
      ),
      if (s.departamento != null)
        InfoChip(
          icon: Icons.domain_rounded,
          label: 'Depto.',
          value: s.departamento!,
        ),
      InfoChip(
        icon: Icons.verified_user_outlined,
        label: resolvio,
        value:
            s.resueltoPor ??
            (s.estado == EstadoSolicitud.pendiente ? 'En revisión' : '—'),
      ),
      if (s.movimientoId != null)
        InfoChip(
          icon: Icons.receipt_long_outlined,
          label: 'Saldo',
          value: '#${s.movimientoId}',
          mono: true,
        ),
      InfoChip(
        icon: Icons.event_outlined,
        label: 'Creada',
        value: Fmt.date(s.fechaCreacion),
        mono: true,
      ),
      if (s.fechaResolucion != null)
        InfoChip(
          icon: Icons.task_alt_rounded,
          label: 'Resuelta',
          value: Fmt.date(s.fechaResolucion!),
          mono: true,
        ),
      if (s.reprogramadaDesdeId != null)
        InfoChip(
          icon: Icons.history_rounded,
          label: 'Viene de',
          value: '#${s.reprogramadaDesdeId}',
          mono: true,
        ),
      if (s.reprogramadaAId != null)
        InfoChip(
          icon: Icons.event_repeat_rounded,
          label: 'Pasó a',
          value: '#${s.reprogramadaAId}',
          mono: true,
        ),
    ];
    // Se muestran todos los días registrados, tal como los guarda la API.
    final diasRegistrados = s.dias;

    Widget nota(IconData icono, String texto) => Padding(
      padding: const EdgeInsets.only(top: AppSpacing.sm),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icono, size: 18, color: variant),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              texto,
              style: context.text.bodyMedium?.copyWith(color: colors.onSurface),
            ),
          ),
        ],
      ),
    );

    return BottomSheetLayout(
      title: 'Detalle de solicitud',
      subtitle: Text(
        '${s.folioVisible} · ${tipoCortoSolicitud(s)}',
        style: context.mono(variant),
      ),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                Fmt.dias(s.cantidadDias),
                style: context.text.displayMedium?.copyWith(
                  color: colors.primary,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: AppSpacing.md,
                vertical: AppSpacing.xs,
              ),
              decoration: BoxDecoration(
                color: colors.surfaceContainerLow,
                borderRadius: AppRadius.fullAll,
              ),
              child: StatusLabel(
                label: s.estado.codigo,
                icon: icono,
                color: color,
                iconSize: 16,
              ),
            ),
          ],
        ),
        const SizedBox(height: AppSpacing.xs),
        Text(
          '${Fmt.dateRange(s.fechaDesde, s.fechaHasta)} · ${s.tipoVacacionNombre}',
          style: context.text.bodyMedium?.copyWith(color: variant),
        ),
        if (diasRegistrados.isNotEmpty) ...[
          const SizedBox(height: AppSpacing.lg),
          GroupedList(
            header: 'Días solicitados',
            children: [
              for (final d in diasRegistrados)
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: AppSpacing.lg,
                    vertical: AppSpacing.md,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        d.jornada.esMedia
                            ? Icons.contrast_rounded
                            : Icons.circle_outlined,
                        size: 18,
                        color: colors.primary,
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Expanded(
                        child: Text(
                          Fmt.date(d.fecha),
                          style: context.text.titleSmall,
                        ),
                      ),
                      Text(
                        d.jornada.etiqueta,
                        style: context.text.labelMedium?.copyWith(
                          color: variant,
                        ),
                      ),
                      const SizedBox(width: AppSpacing.md),
                      Text(
                        diasCortos(d.cantidad),
                        style: context.mono(colors.primary),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        InfoChipGrid(chips: datos),
        if (s.motivoSolicitud != null || s.motivoResolucion != null) ...[
          const SizedBox(height: AppSpacing.sm),
          if (s.motivoSolicitud != null)
            nota(Icons.chat_bubble_outline_rounded, s.motivoSolicitud!),
          if (s.motivoResolucion != null)
            nota(Icons.info_outline_rounded, s.motivoResolucion!),
        ],
        // Pendiente o aprobada pero ya iniciada: la API no permite editarla
        // ni anularla (debe ser antes de fechaDesde).
        if (!acciones.alguna && s.estado.activa && !s.noIniciada(hoy))
          nota(
            Icons.lock_clock_outlined,
            'Ya empezaron: no se pueden editar ni anular.',
          ),
        if (acciones.alguna) ...[
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              if (acciones.editar)
                Expanded(
                  child: PrimaryButton(
                    label: 'Editar',
                    icon: Icons.edit_outlined,
                    size: ButtonSize.compact,
                    onPressed: () => AccionSolicitud.editar(context, s),
                  ),
                ),
              if (acciones.editar && acciones.reprogramar)
                const SizedBox(width: AppSpacing.md),
              if (acciones.reprogramar)
                Expanded(
                  child: _BotonTonal(
                    label: 'Reprogramar',
                    icon: Icons.event_repeat_rounded,
                    onPressed: () => AccionSolicitud.reprogramar(context, s),
                  ),
                ),
            ],
          ),
          if (acciones.anular) ...[
            const SizedBox(height: AppSpacing.sm),
            TapScale(
              onTap: () => AccionSolicitud.anular(context, s),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: AppSpacing.sm),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.cancel_outlined, size: 20, color: colors.error),
                    const SizedBox(width: AppSpacing.sm),
                    Text(
                      'Anular solicitud',
                      style: context.text.labelLarge?.copyWith(
                        color: colors.error,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ],
    );
  }
}

class _BotonTonal extends StatelessWidget {
  const _BotonTonal({
    required this.label,
    required this.icon,
    required this.onPressed,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return TapScale(
      onTap: onPressed,
      child: Container(
        padding: const EdgeInsets.symmetric(
          vertical: AppSpacing.md,
          horizontal: AppSpacing.sm,
        ),
        decoration: BoxDecoration(
          color: colors.surfaceContainerLow,
          borderRadius: AppRadius.fullAll,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 18, color: colors.onSurface),
            const SizedBox(width: AppSpacing.xs),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelLarge?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pide el motivo (obligatorio) y anula la solicitud. El envío y su
/// comprobación están en [AnulacionSolicitudViewModel].
class AnularSolicitudSheet extends ConsumerStatefulWidget {
  const AnularSolicitudSheet({super.key, required this.solicitud});

  final SolicitudVacaciones solicitud;

  @override
  ConsumerState<AnularSolicitudSheet> createState() =>
      _AnularSolicitudSheetState();
}

class _AnularSolicitudSheetState extends ConsumerState<AnularSolicitudSheet> {
  final _motivo = TextEditingController();
  late final CambiosSinGuardar _cambios = ref.read(cambiosSinGuardarProvider);

  /// Error de la validación visual del motivo.
  String? _errorMotivo;

  AnulacionSolicitudViewModel get _vm =>
      ref.read(anulacionSolicitudViewModelProvider(widget.solicitud).notifier);

  @override
  void initState() {
    super.initState();
    _cambios.registrar(
      this,
      () =>
          _motivo.text.trim().isNotEmpty &&
          ref.read(anulacionSolicitudViewModelProvider(widget.solicitud))
              is! Confirmada,
    );
  }

  @override
  void dispose() {
    _cambios.retirar(this);
    _motivo.dispose();
    super.dispose();
  }

  void _anular() {
    final error = MotivoField.validar(_motivo.text, obligatorio: true);
    setState(() => _errorMotivo = error);
    if (error == null) _vm.anular(_motivo.text);
  }

  /// Muestra el resultado un momento y cierra la hoja.
  Future<void> _cerrarTrasConfirmar() async {
    await Future<void>.delayed(const Duration(milliseconds: 900));
    // Si ya se está cerrando, no se cierra el detalle que hay debajo.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  static String _mensajePorConfirmar(SinConfirmar? motivo) => switch (motivo) {
    null => 'Comprobando…',
    SinConfirmar.sinHistorial =>
      'No sabemos si se anuló. Consulta con Recursos Humanos.',
    SinConfirmar.noAparece ||
    SinConfirmar.sinConexion => 'No sabemos si se anuló.',
    SinConfirmar.sinCambios => 'Todavía no figura como anulada.',
  };

  @override
  Widget build(BuildContext context) {
    final s = widget.solicitud;
    final provider = anulacionSolicitudViewModelProvider(s);
    ref.listen(provider, (_, envio) {
      if (envio is Confirmada) _cerrarTrasConfirmar();
    });
    final envio = ref.watch(provider);
    final error =
        _errorMotivo ?? (envio is EnvioRechazado ? envio.mensaje : null);
    final exito = envio is Confirmada
        ? 'Solicitud ${envio.solicitud.folioVisible} anulada'
        : null;
    final porConfirmar = envio is PorConfirmar ? envio : null;

    return BottomSheetLayout(
      title: 'Anular solicitud ${s.folioVisible}',
      subtitle: CaptionText(
        '${Fmt.dateRange(s.fechaDesde, s.fechaHasta)} · '
        '${Fmt.dias(s.cantidadDias)}'
        '${s.estado == EstadoSolicitud.aprobada ? ' · se revertirá el consumo' : ''}',
      ),
      children: [
        MotivoField(
          controller: _motivo,
          label: 'Motivo de anulación (obligatorio · 3 a 500 caracteres)',
          hint: 'Ej. Cambio de fechas',
          onChanged: (_) {
            if (_errorMotivo != null) setState(() => _errorMotivo = null);
            _vm.descartarRechazo();
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        FeedbackBanner(
          message: error,
          type: FeedbackType.error,
          textAlign: TextAlign.start,
        ),
        FeedbackBanner(message: exito, type: FeedbackType.success),
        FeedbackBanner(
          message: porConfirmar == null
              ? null
              : _mensajePorConfirmar(porConfirmar.motivo),
          type: FeedbackType.warning,
          textAlign: TextAlign.start,
        ),
        if (error != null || exito != null || porConfirmar != null)
          const SizedBox(height: AppSpacing.lg),
        if (porConfirmar != null) ...[
          PrimaryButton(
            label: 'Comprobar de nuevo',
            icon: Icons.refresh_rounded,
            loading: porConfirmar.comprobando,
            onPressed: _vm.comprobar,
          ),
          // Solo se repite sabiendo que no se anuló.
          if (porConfirmar.motivo == SinConfirmar.sinCambios) ...[
            const SizedBox(height: AppSpacing.md),
            Center(
              child: LinkButton(
                label: 'Anular de nuevo',
                trailingIcon: null,
                onPressed: () {
                  if (!envio.ocupado) _anular();
                },
              ),
            ),
          ],
        ] else
          PrimaryButton(
            label: 'Anular solicitud',
            icon: Icons.cancel_outlined,
            loading: envio is Enviando,
            onPressed: exito != null ? null : _anular,
          ),
      ],
    );
  }
}
