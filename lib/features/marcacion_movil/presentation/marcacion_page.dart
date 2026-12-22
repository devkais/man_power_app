import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/presentation/async_value_view.dart';
import '../domain/contexto_marcacion.dart';
import 'marcacion_state.dart';
import 'marcacion_view_model.dart';
import 'widgets/estado_ubicacion.dart';
import 'widgets/horario_marcacion.dart';
import 'widgets/indicador_progreso.dart';
import 'widgets/reloj_servidor.dart';
import 'widgets/resultado_marcacion.dart';
import 'widgets/ultima_marcacion.dart';

/// Marcar asistencia desde el celular. La navegación la decide `app/`.
class MarcacionPage extends ConsumerStatefulWidget {
  const MarcacionPage({
    super.key,
    required this.volver,
    required this.verRegistros,
  });

  final void Function(BuildContext context) volver;
  final void Function(BuildContext context) verRegistros;

  @override
  ConsumerState<MarcacionPage> createState() => _MarcacionPageState();
}

class _MarcacionPageState extends ConsumerState<MarcacionPage>
    with WidgetsBindingObserver {
  MarcacionViewModel get _vm => ref.read(marcacionViewModelProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _vm.alVolver();
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _vm.alOcultar();
      // `inactive` es un diálogo del sistema (permiso, huella): se sigue.
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    // Sin la posición: llega una por segundo y solo la dibujan su sección y el
    // botón.
    final estado = ref.watch(
      marcacionViewModelProvider.select(
        (s) => (
          sinEmpleado: s.sinEmpleado,
          contexto: s.contexto,
          errorContexto: s.errorContexto,
          envio: s.envio,
        ),
      ),
    );
    ref.listen(
      marcacionViewModelProvider.select((s) => s.envio.runtimeType),
      (_, _) => _subir(),
    );
    return PageScaffold(
      header: Row(
        children: [
          CircleIconButton(
            icon: Icons.arrow_back_rounded,
            semanticLabel: 'Volver',
            onPressed: () => widget.volver(context),
          ),
          const SizedBox(width: AppSpacing.md),
          Expanded(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Semantics(
                header: true,
                child: Text(
                  'Marcar asistencia',
                  style: context.text.titleLarge,
                ),
              ),
            ),
          ),
        ],
      ),
      // Con su propio contexto: el margen de la cabecera, que tapa el cuerpo,
      // lo da el `MediaQuery` de dentro de `PageScaffold`.
      body: Builder(builder: (context) => _cuerpo(context, estado)),
    );
  }

  /// El avance y el resultado salen arriba: se vuelve ahí para que se vean.
  void _subir() {
    final lista = PrimaryScrollController.maybeOf(context);
    if (lista == null || !lista.hasClients) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      lista.jumpTo(0);
    } else {
      lista.animateTo(
        0,
        duration: AppMotion.surfaceEnter,
        curve: AppMotion.stateCurve,
      );
    }
  }

  void _verRegistros() {
    _vm.alVerRegistros();
    widget.verRegistros(context);
  }

  Future<void> _descartarIntento() async {
    final confirmado = await showConfirmDialog(
      context,
      title: '¿Tu marca no aparece?',
      message:
          'Continúa solo si revisaste tus registros y no está. Podrás volver a '
          'marcar.',
      confirmLabel: 'No aparece',
    );
    if (confirmado && mounted) await _vm.descartarIntento();
  }

  Widget _cuerpo(
    BuildContext context,
    ({
      bool sinEmpleado,
      ContextoMarcacion? contexto,
      Object? errorContexto,
      EnvioMarcacion envio,
    })
    estado,
  ) {
    if (estado.sinEmpleado) {
      return const PageScrollView(
        children: [
          FeedbackBanner(
            message:
                'Tu usuario no está vinculado a un empleado. Comunícate con '
                'Recursos Humanos.',
            type: FeedbackType.warning,
          ),
        ],
      );
    }
    final resultado = ResultadoEnvio(
      envio: estado.envio,
      onComprobar: _vm.comprobar,
      onVerRegistros: _verRegistros,
      onDescartar: _descartarIntento,
    );
    final contexto = estado.contexto;
    if (contexto == null) {
      return PageScrollView(
        children: [
          const RelojServidor(),
          resultado,
          if (estado.errorContexto case final error?)
            ErrorMessage(error: error, onRetry: _vm.reintentar)
          else
            const IndicadorProgreso('Cargando…'),
        ],
      );
    }
    final disponible = contexto.habilitada && contexto.geocercas.isNotEmpty;
    final enCurso = estado.envio.enCurso;
    return Column(
      children: [
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeBottom: true,
            child: PageScrollView(
              spacing: AppSpacing.lg,
              children: [
                const RelojServidor(),
                if (estado.errorContexto case final error?)
                  ErrorMessage(error: error, onRetry: _vm.reintentar),
                if (estado.envio case SinEnviar(aviso: null))
                  ...const <Widget>[]
                else
                  resultado,
                if (!contexto.habilitada)
                  const FeedbackBanner(
                    message:
                        'La marcación desde el celular no está habilitada.',
                    type: FeedbackType.warning,
                  )
                else if (contexto.geocercas.isEmpty)
                  const FeedbackBanner(
                    message: 'No hay sucursales habilitadas para marcar.',
                    type: FeedbackType.warning,
                  ),
                if (disponible)
                  Consumer(
                    builder: (_, ref, _) => SeccionUbicacion(
                      estado: ref.watch(
                        marcacionViewModelProvider.select((s) => s.ubicacion),
                      ),
                      onPermitir: _vm.permitirUbicacion,
                      onReintentar: _vm.reintentarUbicacion,
                      onAjustes: _vm.abrirAjustes,
                    ),
                  ),
                HorarioMarcacion(tramos: contexto.horarioHoy),
                UltimaMarcacion(marca: contexto.ultimaMarca),
              ],
            ),
          ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(
              AppSpacing.pageMargin,
              AppSpacing.sm,
              AppSpacing.pageMargin,
              AppSpacing.md,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Consumer(
                  builder: (context, ref, _) => PrimaryButton(
                    label: enCurso ? 'Registrando…' : 'Marcar asistencia',
                    icon: Icons.fingerprint_rounded,
                    loading:
                        enCurso && !MediaQuery.disableAnimationsOf(context),
                    onPressed:
                        ref.watch(
                          marcacionViewModelProvider.select(
                            (s) => s.puedeMarcar,
                          ),
                        )
                        ? _vm.marcar
                        : null,
                  ),
                ),
                const SizedBox(height: AppSpacing.sm),
                const CaptionText(
                  'Tu ubicación se utiliza durante el proceso de marcación.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
