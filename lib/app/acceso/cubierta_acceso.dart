import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens/app_spacing.dart';
import '../../core/widgets/app_logo.dart';
import '../../features/auth/public/providers.dart';
import '../../features/auth/public/ui.dart';
import '../../features/marcacion_movil/presentation/envio_marcacion_view_model.dart';
import '../../features/marcacion_movil/presentation/marcacion_state.dart';

/// Una marca se envió y no se sabe si llegó: vive solo en esta sesión.
final marcaPorConfirmarProvider = Provider<bool>(
  (ref) => ref.watch(
    envioMarcacionViewModelProvider.select(
      (e) => e is Enviando || e is PorConfirmar || e is Comprobando,
    ),
  ),
);

/// Tapa la app entera mientras está bloqueada o fuera de primer plano. Va por
/// encima del navegador: cubre pestañas, hojas, formularios y diálogos, y lo
/// de abajo **no se desmonta**, así que los borradores siguen ahí.
///
/// Es quien entrega el ciclo de vida al acceso biométrico. Se registra antes
/// que el router y las pantallas: cuando ellas reciben el regreso, el bloqueo
/// ya está decidido.
class CubiertaAcceso extends ConsumerStatefulWidget {
  const CubiertaAcceso({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<CubiertaAcceso> createState() => _CubiertaAccesoState();
}

class _CubiertaAccesoState extends ConsumerState<CubiertaAcceso>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  late CoberturaAcceso _cobertura = ref.read(coberturaAccesoProvider);

  /// Lo que se dibuja mientras se retira.
  late CoberturaAcceso _ultima = _cobertura;

  late final _velo = AnimationController(
    vsync: this,
    value: _cobertura == CoberturaAcceso.ninguna ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    ref.listenManual(
      coberturaAccesoProvider,
      (_, actual) => _alCambiar(actual),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _velo.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      ref.read(accesoBiometricoProvider.notifier).alCambiarCiclo(state);

  /// «Atrás» en Android no cierra lo que hay debajo.
  @override
  Future<bool> didPopRoute() async => _cobertura != CoberturaAcceso.ninguna;

  void _alCambiar(CoberturaAcceso actual) {
    final anterior = _cobertura;
    setState(() {
      _cobertura = actual;
      if (actual != CoberturaAcceso.ninguna) _ultima = actual;
    });
    if (actual != CoberturaAcceso.ninguna) {
      // Aparece sin animación: nada privado se ve ni un instante.
      _velo.value = 1;
      return;
    }
    if (anterior == CoberturaAcceso.ninguna) return;
    _velo.animateBack(
      0,
      duration: AppMotion.surfaceExit,
      curve: AppMotion.stateCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cubierta = _cobertura != CoberturaAcceso.ninguna;
    final bloqueada = _cobertura == CoberturaAcceso.bloqueo;
    // Siempre la misma estructura: tapar no recrea la app.
    return Stack(
      fit: StackFit.expand,
      children: [
        ExcludeSemantics(
          excluding: cubierta,
          child: IgnorePointer(
            ignoring: cubierta,
            // Sin foco se cierra el teclado. Al perder el primer plano un
            // momento, no: se seguiría escribiendo.
            child: ExcludeFocus(excluding: bloqueada, child: widget.child),
          ),
        ),
        AnimatedBuilder(
          animation: _velo,
          builder: (context, child) => _velo.value == 0
              ? const SizedBox.shrink()
              : IgnorePointer(
                  ignoring: !cubierta,
                  child: Opacity(opacity: _velo.value, child: child),
                ),
          child: Material(
            color: Theme.of(context).scaffoldBackgroundColor,
            child: switch (_ultima) {
              CoberturaAcceso.bloqueo => Consumer(
                builder: (_, ref, _) => DesbloqueoPage(
                  marcaPorConfirmar: ref.watch(marcaPorConfirmarProvider),
                ),
              ),
              _ => const Center(child: AppLogo(width: 120, height: 64)),
            },
          ),
        ),
      ],
    );
  }
}
