import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/utils/business_clock.dart';
import '../../../../core/utils/formatters.dart';
import '../../../../core/widgets/widgets.dart';

/// Hora de Bolivia que avanza cada segundo. El temporizador es solo suyo (nada
/// más se reconstruye) y se detiene si no se ve: otra ruta encima o la app en
/// segundo plano.
class RelojServidor extends StatefulWidget {
  const RelojServidor({super.key});

  @override
  State<RelojServidor> createState() => _RelojServidorState();
}

class _RelojServidorState extends State<RelojServidor>
    with WidgetsBindingObserver {
  Timer? _timer;
  bool _primerPlano = true;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
    _programar();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        _primerPlano = true;
        setState(() {});
      case AppLifecycleState.hidden || AppLifecycleState.paused:
        _primerPlano = false;
      case AppLifecycleState.inactive || AppLifecycleState.detached:
        return;
    }
    _programar();
  }

  /// Un disparo al empezar cada segundo, mientras se vea.
  void _programar() {
    _timer?.cancel();
    _timer = null;
    if (!_primerPlano || !_visible) return;
    final milis = BusinessClock.nowUtc().millisecond;
    _timer = Timer(Duration(milliseconds: 1000 - milis), () {
      if (!mounted) return;
      setState(() {});
      _programar();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ahora = BusinessClock.now();
    final oficial = BusinessClock.synchronized;
    String dos(int n) => n.toString().padLeft(2, '0');
    final hora = '${Fmt.clock(ahora)}:${dos(ahora.second)}';
    final fecha = Fmt.fullDay(ahora);
    final origen = oficial
        ? 'Hora oficial de Bolivia'
        : 'Hora del teléfono, sin confirmar';
    return Semantics(
      label: 'Son las ${Fmt.clock(ahora)}. $fecha. $origen.',
      excludeSemantics: true,
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              hora,
              style: context.text.displayMedium?.copyWith(
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            fecha,
            textAlign: TextAlign.center,
            style: context.text.bodyLarge,
          ),
          CaptionText(origen, textAlign: TextAlign.center),
        ],
      ),
    );
  }
}
