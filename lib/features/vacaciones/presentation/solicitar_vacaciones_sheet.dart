import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/utils/dias_habiles.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/widgets.dart';
import '../domain/borrador_solicitud.dart';
import '../domain/vacaciones.dart';
import 'cambios_sin_guardar_providers.dart';
import 'solicitud_vacaciones_view_model.dart';
import 'widgets/motivo_field.dart';

export '../domain/borrador_solicitud.dart' show ModoSolicitud;

/// Abre el bottom sheet de solicitud desde cualquier pantalla. Para editar o
/// reprogramar se pasa la [solicitud] original.
Future<void> showSolicitarVacacionesSheet(
  BuildContext context, {
  ModoSolicitud modo = ModoSolicitud.nueva,
  SolicitudVacaciones? solicitud,
}) => showAppBottomSheet<void>(
  context,
  builder: (_) => SolicitarVacacionesSheet(modo: modo, solicitud: solicitud),
);

/// Formulario de solicitud. La lógica (borrador, envío, confirmación de
/// escrituras inciertas y saldo) está en [SolicitudVacacionesViewModel]; aquí
/// quedan el texto del motivo, los selectores de fecha y la navegación.
class SolicitarVacacionesSheet extends ConsumerStatefulWidget {
  const SolicitarVacacionesSheet({
    super.key,
    this.modo = ModoSolicitud.nueva,
    this.solicitud,
  }) : assert(modo == ModoSolicitud.nueva || solicitud != null);

  final ModoSolicitud modo;
  final SolicitudVacaciones? solicitud;

  @override
  ConsumerState<SolicitarVacacionesSheet> createState() =>
      _SolicitarVacacionesSheetState();
}

class _SolicitarVacacionesSheetState
    extends ConsumerState<SolicitarVacacionesSheet> {
  late final FormularioSolicitud _formulario = (
    modo: widget.modo,
    original: widget.solicitud,
  );
  late final String _motivoInicial = widget.modo == ModoSolicitud.editar
      ? widget.solicitud?.motivoSolicitud ?? ''
      : '';
  late final _motivo = TextEditingController(text: _motivoInicial);
  late final CambiosSinGuardar _cambios = ref.read(cambiosSinGuardarProvider);

  /// Error de la validación visual del motivo.
  String? _errorMotivo;

  SolicitudVacacionesViewModel get _vm =>
      ref.read(solicitudVacacionesViewModelProvider(_formulario).notifier);

  BorradorSolicitud get _borrador =>
      ref.read(solicitudVacacionesViewModelProvider(_formulario)).borrador;

  @override
  void initState() {
    super.initState();
    _cambios.registrar(this, _cambiado);
  }

  bool _cambiado() {
    final estado = ref.read(solicitudVacacionesViewModelProvider(_formulario));
    return estado.envio is! Confirmada &&
        (estado.borrador.fechasCambiadas ||
            _motivo.text.trim() != _motivoInicial.trim());
  }

  @override
  void dispose() {
    _cambios.retirar(this);
    _motivo.dispose();
    super.dispose();
  }

  /// Selector nativo de fecha (calendario en Android, rueda en iOS).
  /// Sábados y domingos no se pueden elegir.
  Future<DateTime?> _fecha({
    required String titulo,
    required DateTime inicial,
    required DateTime desde,
  }) => showAdaptiveDatePicker(
    context: context,
    initialDate: inicial.isBefore(desde) ? desde : inicial,
    firstDate: desde,
    lastDate: _borrador.ultimaFecha,
    helpText: titulo,
    selectableDayPredicate: (d) => d.esHabil,
  );

  /// En Android el sistema ofrece un selector de rango (pantalla completa):
  /// las dos fechas se eligen en el mismo calendario. iOS no tiene selector
  /// de rango nativo, así que allí se usan dos ruedas seguidas.
  bool get _conSelectorDeRango {
    final p = Theme.of(context).platform;
    return p != TargetPlatform.iOS && p != TargetPlatform.macOS;
  }

  Future<void> _elegirRango() async {
    final b = _borrador;
    final rango = await showDateRangePicker(
      context: context,
      // Si el día cambió y las fechas elegidas quedaron antes del primer día
      // permitido, el selector se abre en el primero permitido; el borrador
      // no se toca hasta que el usuario elija.
      initialDateRange: DateTimeRange(
        start: b.inicio.isBefore(b.primerDia) ? b.primerDia : b.inicio,
        end: b.fin.isBefore(b.primerDia) ? b.primerDia : b.fin,
      ),
      firstDate: b.primerDia,
      lastDate: b.ultimaFecha,
      helpText: 'Primer y último día',
      saveText: 'Listo',
      cancelText: 'Cancelar',
      // Sábados y domingos no se piden.
      selectableDayPredicate: (d, _, _) => d.esHabil,
    );
    if (rango == null || !mounted) return;
    _vm.elegirRango(rango.start, rango.end);
  }

  /// iOS: "Primer día" pide las dos fechas seguidas: primero el inicio y, al
  /// confirmarlo, el último día. Cancelar el segundo conserva el inicio.
  Future<void> _elegirPrimerDia() async {
    final b = _borrador;
    final inicio = await _fecha(
      titulo: 'Primer día',
      inicial: b.inicio,
      desde: b.primerDia,
    );
    if (inicio == null || !mounted) return;
    _vm.elegirInicio(inicio);
    await _elegirUltimoDia();
    if (mounted) _vm.ajustarJornada();
  }

  Future<void> _elegirUltimoDia() async {
    final b = _borrador;
    final fin = await _fecha(
      titulo: 'Último día',
      inicial: b.fin,
      desde: b.inicio,
    );
    if (fin == null || !mounted) return;
    _vm.elegirFin(fin);
  }

  bool _motivoValido() {
    final error = MotivoField.validar(
      _motivo.text,
      obligatorio: widget.modo.motivoObligatorio,
    );
    setState(() => _errorMotivo = error);
    return error == null;
  }

  void _enviar() {
    if (_motivoValido()) _vm.enviar(_motivo.text);
  }

  Future<void> _reenviar(SolicitudVacacionesState estado) async {
    if (estado.ocupado || !_motivoValido()) return;
    if (estado.reenvioSinComprobar) {
      final aceptado = await showConfirmDialog(
        context,
        title: '¿Enviar de nuevo?',
        message: 'Puede que ya esté registrada y quede repetida.',
        confirmLabel: 'Enviar',
      );
      if (!aceptado || !mounted) return;
    }
    await _vm.enviar(_motivo.text, sinComprobar: estado.reenvioSinComprobar);
  }

  /// Muestra el resultado un momento y cierra la hoja.
  Future<void> _cerrarTrasConfirmar() async {
    await Future<void>.delayed(const Duration(milliseconds: 1100));
    // Si ya se está cerrando, no se cierra lo que hay debajo.
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) {
      Navigator.of(context).pop();
    }
  }

  String _mensajeConfirmada(
    SolicitudVacaciones resultado, {
    required bool pudoExistir,
  }) => switch (widget.modo) {
    _ when pudoExistir =>
      'Solicitud encontrada · Folio ${resultado.folioVisible}',
    ModoSolicitud.nueva =>
      'Solicitud creada en estado ${resultado.estado.codigo} · '
          'Folio ${resultado.folioVisible}',
    ModoSolicitud.editar => 'Solicitud ${resultado.folioVisible} actualizada',
    ModoSolicitud.reprogramar =>
      'Nueva solicitud ${resultado.folioVisible} en '
          '${resultado.estado.codigo} · '
          'la ${widget.solicitud!.folioVisible} quedó REPROGRAMADA',
  };

  static String _mensajePorConfirmar(SinConfirmar? motivo) => switch (motivo) {
    null => 'Comprobando…',
    SinConfirmar.sinHistorial =>
      'No sabemos si se registró. Consulta con Recursos Humanos antes de '
          'reenviarla.',
    // `sinCambios` es solo de la anulación.
    SinConfirmar.noAparece ||
    SinConfirmar.sinCambios => 'Todavía no aparece en tu historial.',
    SinConfirmar.sinConexion => 'No sabemos si se registró.',
  };

  @override
  Widget build(BuildContext context) {
    final provider = solicitudVacacionesViewModelProvider(_formulario);
    ref.listen(provider.select((s) => s.envio), (_, envio) {
      // Con cambios sin enviar, la persona cierra cuando lo haya leído.
      if (envio is Confirmada && !envio.cambiosSinEnviar) {
        _cerrarTrasConfirmar();
      }
    });

    final colors = context.colors;
    final estado = ref.watch(provider);
    final contexto = ref.watch(contextoSolicitudProvider(_formulario));
    final borrador = estado.borrador;
    final envio = estado.envio;
    final original = widget.solicitud;
    final proyeccion = contexto.proyeccion;
    final excede = proyeccion?.excede ?? false;
    final total = borrador.total;
    final variosDias = borrador.variosDias;
    final porConfirmar = envio is PorConfirmar ? envio : null;
    final exito = envio is Confirmada && !envio.cambiosSinEnviar
        ? _mensajeConfirmada(envio.solicitud, pudoExistir: envio.pudoExistir)
        : null;
    final avisoEnvio = switch (envio) {
      PorConfirmar(:final motivo) => _mensajePorConfirmar(motivo),
      Confirmada(cambiosSinEnviar: true, :final solicitud) =>
        'Tu envío anterior sí se registró · Folio ${solicitud.folioVisible}. '
            'Los cambios de ahora no se enviaron.',
      _ => null,
    };

    final errorBloqueo = switch (contexto.bloqueo) {
      // Ya registrada: al recargar, la original puede no admitir más cambios.
      _ when envio is Confirmada => null,
      BloqueoSolicitud.sinPermiso => 'No tienes permiso para esto.',
      BloqueoSolicitud.sinCuenta =>
        'No tienes una cuenta activa de vacaciones.',
      BloqueoSolicitud.sinFechas => 'Elige al menos un día hábil.',
      BloqueoSolicitud.demasiadasFechas =>
        'Máximo $maxFechasSolicitud fechas por solicitud.',
      BloqueoSolicitud.fechasRepetidas => 'Hay fechas repetidas. Elige otras.',
      BloqueoSolicitud.fechaPasada => 'Esas fechas ya pasaron. Elige otras.',
      BloqueoSolicitud.yaIniciada => 'Estas vacaciones ya empezaron.',
      BloqueoSolicitud.noDisponible => 'Esta solicitud ya no admite cambios.',
      null => null,
    };
    final errorEnvio =
        _errorMotivo ?? (envio is EnvioRechazado ? envio.mensaje : null);
    final aviso = excede
        ? 'Supera tu saldo. Si se registra, quedará pendiente.'
        : null;

    final titulo = switch (widget.modo) {
      ModoSolicitud.nueva => 'Solicitar vacaciones',
      ModoSolicitud.editar => 'Editar solicitud ${original!.folioVisible}',
      ModoSolicitud.reprogramar =>
        'Reprogramar solicitud ${original!.folioVisible}',
    };

    return BottomSheetLayout(
      title: titulo,
      subtitle: proyeccion == null
          ? null
          : Text(
              'Saldo ${Fmt.dias(proyeccion.saldoActual)}'
              '${proyeccion.otrosPendientes > 0 ? ' · ${Fmt.number(proyeccion.otrosPendientes)} por aprobar' : ''}',
              style: context.text.labelMedium?.copyWith(
                color: colors.primary,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
      children: [
        GroupedList(
          children: [
            _FilaFecha(
              icono: Icons.flight_takeoff_rounded,
              etiqueta: 'Primer día',
              fecha: borrador.fechaDesde,
              onTap: _conSelectorDeRango ? _elegirRango : _elegirPrimerDia,
            ),
            _FilaFecha(
              icono: Icons.flight_land_rounded,
              etiqueta: 'Último día',
              fecha: borrador.fechaHasta,
              onTap: _conSelectorDeRango ? _elegirRango : _elegirUltimoDia,
            ),
          ],
        ),
        if (borrador.conservaDias) ...[
          const SizedBox(height: AppSpacing.sm),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
            child: CaptionText(
              'Se conservan los ${original!.dias.length} días registrados.',
            ),
          ),
        ],
        const SizedBox(height: AppSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: CaptionText(
            variosDias ? 'Jornada · varios días: completa' : 'Jornada',
          ),
        ),
        const SizedBox(height: AppSpacing.sm),
        IgnorePointer(
          ignoring: variosDias,
          child: AnimatedOpacity(
            duration: AppMotion.stateChange,
            opacity: variosDias ? 0.45 : 1,
            child: SegmentedControl<JornadaVacacion>(
              selected: borrador.jornada,
              onChanged: _vm.elegirJornada,
              segments: [
                for (final j in JornadaVacacion.values)
                  Segment(
                    value: j,
                    label: '${j.etiqueta} (${Fmt.number(j.cantidad)})',
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: AppSpacing.xs),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: StatValue(
                  label: 'Días a descontar',
                  value: Fmt.dias(total),
                  valueStyle: context.text.headlineMedium,
                  valueColor: excede ? colors.tertiary : colors.primary,
                  labelOnTop: true,
                ),
              ),
              StatValue(
                label: 'Saldo si se aprueba',
                value: proyeccion == null
                    ? '—'
                    : Fmt.dias(proyeccion.trasAprobar),
                valueColor: excede ? colors.error : null,
                valueStyle: context.text.titleLarge,
                crossAxisAlignment: CrossAxisAlignment.end,
                labelOnTop: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSpacing.lg),
        FeedbackBanner(
          message: errorBloqueo ?? errorEnvio,
          type: FeedbackType.error,
          textAlign: TextAlign.start,
        ),
        if (errorBloqueo != null || errorEnvio != null)
          const SizedBox(height: AppSpacing.lg),
        FeedbackBanner(
          message: errorBloqueo == null ? aviso : null,
          type: FeedbackType.warning,
          textAlign: TextAlign.start,
        ),
        if (errorBloqueo == null && aviso != null)
          const SizedBox(height: AppSpacing.lg),
        MotivoField(
          controller: _motivo,
          label: widget.modo.motivoObligatorio
              ? 'Motivo (obligatorio · 3 a 500 caracteres)'
              : 'Motivo (opcional · 3 a 500 caracteres)',
          hint: widget.modo.motivoObligatorio
              ? 'Ej. Cambio de fechas'
              : 'Ej. Descanso anual',
          onChanged: (_) {
            if (_errorMotivo != null) setState(() => _errorMotivo = null);
            _vm.descartarRechazo();
          },
        ),
        const SizedBox(height: AppSpacing.lg),
        FeedbackBanner(message: exito, type: FeedbackType.success),
        if (exito != null) const SizedBox(height: AppSpacing.lg),
        FeedbackBanner(
          message: avisoEnvio,
          type: FeedbackType.warning,
          textAlign: TextAlign.start,
        ),
        if (avisoEnvio != null) const SizedBox(height: AppSpacing.lg),
        if (porConfirmar != null) ...[
          PrimaryButton(
            label: 'Comprobar de nuevo',
            icon: Icons.refresh_rounded,
            loading: porConfirmar.comprobando,
            onPressed: () => _vm.comprobar(_motivo.text),
          ),
          if (estado.puedeReenviar) ...[
            const SizedBox(height: AppSpacing.md),
            Center(
              child: LinkButton(
                label: 'Enviar de nuevo',
                trailingIcon: null,
                onPressed: () => _reenviar(estado),
              ),
            ),
          ],
        ] else
          PrimaryButton(
            label: switch (widget.modo) {
              ModoSolicitud.nueva => 'Enviar solicitud de vacaciones',
              ModoSolicitud.editar => 'Guardar cambios',
              ModoSolicitud.reprogramar => 'Reprogramar solicitud',
            },
            loading: envio is Enviando,
            // No depende del saldo: con `crear` y sin `ver` también se envía.
            onPressed: (errorBloqueo != null || envio is Confirmada)
                ? null
                : _enviar,
          ),
      ],
    );
  }
}

class _FilaFecha extends StatelessWidget {
  const _FilaFecha({
    required this.icono,
    required this.etiqueta,
    required this.fecha,
    required this.onTap,
  });

  final IconData icono;
  final String etiqueta;
  final DateTime fecha;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final primary = context.colors.primary;
    return GroupedTile(
      icon: icono,
      title: etiqueta,
      titleStyle: context.text.titleMedium,
      onTap: onTap,
      trailing: Text(Fmt.numericDate(fecha), style: context.mono(primary)),
    );
  }
}
