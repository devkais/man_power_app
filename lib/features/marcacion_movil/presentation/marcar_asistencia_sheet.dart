import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../asistencias/public/domain.dart' show RegistrosPeriodo;
import '../../auth/public/providers.dart';
import '../domain/contexto_marcacion.dart';
import 'envio_marcacion_view_model.dart';
import 'marcacion_state.dart';
import 'marcacion_view_model.dart';
import 'widgets/aviso_central.dart';
import 'widgets/estado_ubicacion.dart';
import 'widgets/horario_marcacion.dart';
import 'widgets/indicador_progreso.dart';
import 'widgets/registros_intento.dart';
import 'widgets/reloj_servidor.dart';
import 'widgets/resultado_marcacion.dart';
import 'widgets/ultima_marcacion.dart';

/// Hoja para marcar asistencia desde el celular. La abre la ruta `/marcar`
/// (`app/`); abrirla nunca registra una marca.
class MarcarAsistenciaSheet extends ConsumerStatefulWidget {
  const MarcarAsistenciaSheet({super.key});

  @override
  ConsumerState<MarcarAsistenciaSheet> createState() =>
      _MarcarAsistenciaSheetState();
}

class _MarcarAsistenciaSheetState extends ConsumerState<MarcarAsistenciaSheet>
    with WidgetsBindingObserver {
  MarcacionViewModel get _vm => ref.read(marcacionViewModelProvider.notifier);

  bool _conRegistros = false;

  /// Lo que dibujó el último `build`.
  EnvioMarcacion? _envio;
  AsyncValue<RegistrosPeriodo>? _registros;

  ModalRoute<Object?>? _ruta;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final ruta = ModalRoute.of(context);
    if (ruta == _ruta) return;
    _ruta?.animation?.removeStatusListener(_alMoverse);
    _ruta = ruta;
    ruta?.animation?.addStatusListener(_alMoverse);
  }

  @override
  void dispose() {
    _ruta?.animation?.removeStatusListener(_alMoverse);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      // Con la app bloqueada se espera al desbloqueo (ver `build`).
      case AppLifecycleState.resumed:
        if (!ref.read(appBloqueadaProvider)) _reanudar();
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _vm.alOcultar();
      // `inactive` es un diálogo del sistema (permiso, huella): se sigue.
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        break;
    }
  }

  void _reanudar() {
    _vm.alVolver();
    _acusarTrasPintar();
  }

  // ── Qué se vio de verdad ────────────────────────────────────────────────

  void _alMoverse(AnimationStatus estado) {
    if (estado.isCompleted) _acusarTrasPintar();
  }

  /// Lo pintado cuenta como visto solo con la hoja abierta del todo: ni
  /// entrando, ni arrastrándola, ni cerrándose. Así un resultado que llega
  /// mientras se cierra vuelve a salir al abrirla. Tapada por el bloqueo de la
  /// app tampoco se ve.
  void _acusarTrasPintar() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    if (ref.read(coberturaAccesoProvider) != CoberturaAcceso.ninguna) return;
    final ruta = _ruta;
    if (ruta != null && !(ruta.isCurrent && ruta.animation!.isCompleted)) {
      return;
    }
    if (_envio case final envio?) _vm.alMostrarEnvio(envio);
    final registros = _registros;
    if (registros != null && !registros.isLoading) {
      _vm.alMostrarRegistros(registrosMostrados(registros));
    }
  });

  // ── Acciones ────────────────────────────────────────────────────────────

  void _cerrar() => Navigator.of(context).maybePop();

  void _alternarRegistros() {
    if (!_conRegistros) _vm.recargarRegistros();
    setState(() => _conRegistros = !_conRegistros);
  }

  Future<void> _descartarIntento() async {
    final confirmado = await showConfirmDialog(
      context,
      title: '¿Tu marca no aparece?',
      message: 'Si no está en tus registros, podrás volver a marcar.',
      confirmLabel: 'No aparece',
    );
    if (confirmado && mounted) await _vm.descartarIntento();
  }

  @override
  Widget build(BuildContext context) {
    // Bloqueada es como en segundo plano: ni ubicación ni resultados vistos.
    ref.listen(
      appBloqueadaProvider,
      (_, bloqueada) => bloqueada ? _vm.alOcultar() : _reanudar(),
    );
    // Sin la ubicación: llega una por segundo y solo la dibujan su fila y el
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
    final envio = estado.envio;
    final porConfirmar = envio is PorConfirmar || envio is Comprobando;
    // Otro intento empieza con los registros plegados.
    if (!porConfirmar) _conRegistros = false;
    _envio = envio;
    _registros = _conRegistros ? ref.watch(registrosIntentoProvider) : null;
    _acusarTrasPintar();

    final contexto = estado.contexto;
    return BottomSheetLayout(
      title: 'Marcar asistencia',
      children: [
        // El botón se queda en su sitio y la hoja crece o encoge por arriba.
        AnimatedSize(
          duration: AppMotion.surfaceEnter,
          curve: AppMotion.enterCurve,
          alignment: Alignment.bottomCenter,
          child: estado.sinEmpleado
              ? const AvisoCentral(
                  icono: Icons.person_off_outlined,
                  texto:
                      'Tu usuario no está vinculado a un empleado. Comunícate '
                      'con Recursos Humanos.',
                )
              : porConfirmar
              ? IntentoPorConfirmar(
                  envio: envio,
                  vm: _vm,
                  registros: _registros,
                  onAlternarRegistros: _alternarRegistros,
                  onDescartar: _descartarIntento,
                )
              : envio.esDesenlace
              ? ResultadoEnvio(envio: envio, vm: _vm, onListo: _cerrar)
              : contexto == null && estado.errorContexto != null
              ? _SinContexto(
                  error: estado.errorContexto!,
                  onReintentar: _vm.reintentar,
                )
              : _Preparacion(
                  contexto: contexto,
                  enCurso: envio.enCurso,
                  vm: _vm,
                ),
        ),
      ],
    );
  }
}

/// Sin conexión o sin servidor antes de tener nada que mostrar.
class _SinContexto extends StatelessWidget {
  const _SinContexto({required this.error, required this.onReintentar});

  final Object error;
  final VoidCallback onReintentar;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      AvisoCentral(
        icono: Icons.cloud_off_rounded,
        texto: textoSinContexto(error),
      ),
      const SizedBox(height: AppSpacing.lg),
      PrimaryButton(
        label: 'Reintentar',
        icon: Icons.refresh_rounded,
        onPressed: onReintentar,
      ),
    ],
  );
}

/// Hora, sucursal, horario, última marca y el botón. `null` = cargando.
class _Preparacion extends StatelessWidget {
  const _Preparacion({
    required this.contexto,
    required this.enCurso,
    required this.vm,
  });

  final ContextoMarcacion? contexto;
  final bool enCurso;
  final MarcacionViewModel vm;

  @override
  Widget build(BuildContext context) {
    final c = contexto;
    final fijas = [
      if (c != null) ...[
        if (c.horarioHoy.isNotEmpty) HorarioMarcacion(tramos: c.horarioHoy),
        UltimaMarcacion(marca: c.ultimaMarca),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const RelojServidor(),
        const SizedBox(height: AppSpacing.lg),
        if (c == null)
          const GroupedList(children: [FilaProgreso('Cargando…')])
        else if (c.habilitada && c.geocercas.isNotEmpty)
          Consumer(
            builder: (_, ref, _) => GroupedList(
              children: [
                ?filaUbicacion(
                  ref.watch(
                    marcacionViewModelProvider.select((s) => s.ubicacion),
                  ),
                  enCurso: enCurso,
                ),
                ...fijas,
              ],
            ),
          )
        else
          GroupedList(children: fijas),
        const SizedBox(height: AppSpacing.lg),
        Consumer(
          builder: (_, ref, _) => AccionMarcar(
            estado: ref.watch(marcacionViewModelProvider),
            vm: vm,
          ),
        ),
      ],
    );
  }
}
