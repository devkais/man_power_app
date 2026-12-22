import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/utils/business_clock.dart';
import '../../domain/jornada_en_vivo.dart';

/// Tiempo trabajado hoy ("4h 35m trabajadas") según la [JornadaEnVivo]:
/// los tramos de ManPower o, sin ellos, la estimación con las marcas. El
/// tramo abierto se cuenta con la hora de negocio y se actualiza al cambiar
/// cada minuto. Sin información suficiente muestra "—" en lugar de una cifra.
class TrabajadoEnVivo extends StatefulWidget {
  const TrabajadoEnVivo({
    super.key,
    required this.jornada,
    this.color,
    this.sufijo = 'trabajadas',
  });

  final JornadaEnVivo jornada;
  final Color? color;

  /// Texto pequeño junto a la cifra; `null` para omitirlo.
  final String? sufijo;

  @override
  State<TrabajadoEnVivo> createState() => _TrabajadoEnVivoState();
}

class _TrabajadoEnVivoState extends State<TrabajadoEnVivo> {
  Timer? _timer;

  bool get _enCurso => widget.jornada.tieneTramoAbierto;

  @override
  void initState() {
    super.initState();
    _programar();
  }

  @override
  void didUpdateWidget(TrabajadoEnVivo old) {
    super.didUpdateWidget(old);
    _programar();
  }

  void _programar() {
    _timer?.cancel();
    _timer = null;
    if (!_enCurso) return;
    final ahora = BusinessClock.now();
    final espera = Duration(
      seconds: 60 - ahora.second,
      milliseconds: -ahora.millisecond,
    );
    _timer = Timer(espera, () {
      if (!mounted) return;
      setState(() {});
      _programar();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final minutos = widget.jornada.minutosEn(minutoDelDia(BusinessClock.now()));
    final texto = minutos == null ? '—' : horasMinutos(minutos);
    final sufijo = widget.sufijo;
    return Semantics(
      label: minutos == null
          ? 'Tiempo trabajado hoy sin información suficiente'
          : '$texto ${widget.jornada.esEstimada ? 'estimadas' : 'trabajadas'} '
                'hoy',
      excludeSemantics: true,
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: texto,
              style: context.text.displayMedium?.copyWith(
                color: widget.color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (sufijo != null)
              TextSpan(
                text: '  $sufijo',
                style: context.text.bodyMedium?.copyWith(
                  color: context.colors.onSurfaceVariant,
                ),
              ),
          ],
        ),
        maxLines: 1,
        overflow: TextOverflow.fade,
        softWrap: false,
      ),
    );
  }
}
