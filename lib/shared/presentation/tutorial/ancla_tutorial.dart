import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tokens/app_spacing.dart';
import '../../domain/tutorial/objetivo_tutorial.dart';

/// Dónde está en pantalla cada [ObjetivoTutorial]. Lo llenan las pantallas con
/// [AnclaTutorial] y lo lee `app/tutorial/`.
class AnclasTutorial {
  final _montadas = <_AnclaTutorialState>{};

  /// El que se ve ahora: las pestañas siguen montadas al cambiar de una a otra
  /// y un mismo objetivo puede estar en varias. `null` si no hay ninguno.
  AnclaVisible? buscar(ObjetivoTutorial objetivo) {
    for (final a in _montadas) {
      if (a.widget.objetivo != objetivo || !a._visible) continue;
      final caja = a.context.findRenderObject();
      if (caja is! RenderBox || !caja.attached || !caja.hasSize) continue;
      if (caja.size.isEmpty) continue;
      return AnclaVisible._(a.context, caja, a.widget.radio);
    }
    return null;
  }
}

class AnclaVisible {
  const AnclaVisible._(this.context, this._caja, this.radio);

  /// Para desplazar la página hasta él.
  final BuildContext context;
  final RenderBox _caja;
  final double radio;

  /// En coordenadas de la pantalla.
  Rect get rect => _caja.localToGlobal(Offset.zero) & _caja.size;
}

final anclasTutorialProvider = Provider<AnclasTutorial>(
  (ref) => AnclasTutorial(),
);

/// Marca [child] como lo que señala el tutorial en [objetivo]. No cambia cómo
/// se ve ni cómo se usa.
class AnclaTutorial extends ConsumerStatefulWidget {
  const AnclaTutorial({
    super.key,
    required this.objetivo,
    this.radio = AppRadius.lg,
    required this.child,
  });

  final ObjetivoTutorial objetivo;

  /// Radio de las esquinas de [child], para que el foco siga su forma.
  final double radio;
  final Widget child;

  @override
  ConsumerState<AnclaTutorial> createState() => _AnclaTutorialState();
}

class _AnclaTutorialState extends ConsumerState<AnclaTutorial> {
  late final AnclasTutorial _anclas = ref.read(anclasTutorialProvider);
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _anclas._montadas.add(this);
  }

  /// La pestaña que no se ve tiene los tickers apagados.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _visible = TickerMode.valuesOf(context).enabled;
  }

  @override
  void dispose() {
    _anclas._montadas.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
