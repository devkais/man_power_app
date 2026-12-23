import 'package:flutter/material.dart';
import 'package:showcaseview/showcaseview.dart';

import '../../../../core/theme/tokens/app_spacing.dart';

/// Oscurece la app menos [rect] y pone [nube] a su lado. Es el ÚNICO archivo
/// que usa `showcaseview`: cambiar de librería es cambiar este archivo.
///
/// Un solo `Showcase` transparente viaja de un objetivo al siguiente, en vez de
/// uno por elemento: así el foco y la mascota se mueven sin desaparecer, y el
/// orden, las pestañas y el desplazamiento los decide la app.
class FocoTutorial extends StatefulWidget {
  const FocoTutorial({
    super.key,
    required this.rect,
    required this.radio,
    required this.nube,
    this.alTocarObjetivo,
  });

  /// Lo iluminado, en coordenadas de quien lo contiene. Vacío: todo oscuro y
  /// la nube junto a ese punto.
  final Rect rect;
  final double radio;
  final Widget nube;

  /// Sin él, tocar lo iluminado no hace nada.
  final VoidCallback? alTocarObjetivo;

  @override
  State<FocoTutorial> createState() => _FocoTutorialState();
}

class _FocoTutorialState extends State<FocoTutorial>
    with SingleTickerProviderStateMixin {
  static const _ambito = 'kais-tutorial';

  final _focoKey = GlobalKey();

  /// La librería vuelve a crear su contenido en cada cuadro: con clave propia
  /// la mascota conserva su animación.
  final _nubeKey = GlobalKey();

  late final ShowcaseView _vista;
  late final _viaje = AnimationController(
    vsync: this,
    duration: AppMotion.stageEnter,
    value: 1,
  );
  late Rect _desde = widget.rect;
  late double _radioDesde = widget.radio;

  double get _avance => Curves.easeInOutCubic.transform(_viaje.value);
  Rect get _rect => Rect.lerp(_desde, widget.rect, _avance)!;
  double get _radio => _radioDesde + (widget.radio - _radioDesde) * _avance;

  @override
  void initState() {
    super.initState();
    _vista = ShowcaseView.register(
      scope: _ambito,
      disableBarrierInteraction: true,
      disableMovingAnimation: true,
      disableScaleAnimation: true,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _vista.startShowCase([_focoKey]);
    });
  }

  @override
  void didUpdateWidget(FocoTutorial old) {
    super.didUpdateWidget(old);
    if (old.rect == widget.rect && old.radio == widget.radio) return;
    final (desde, radio) = (
      Rect.lerp(_desde, old.rect, _avance)!,
      _radioDesde + (old.radio - _radioDesde) * _avance,
    );
    _desde = desde;
    _radioDesde = radio;
    if (MediaQuery.disableAnimationsOf(context)) {
      _viaje.value = 1;
    } else {
      _viaje.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _viaje.dispose();
    _vista.unregister();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _viaje,
    builder: (context, _) => Stack(
      children: [
        Positioned.fromRect(
          rect: _rect,
          child: Showcase.withWidget(
            key: _focoKey,
            scope: _ambito,
            targetBorderRadius: BorderRadius.circular(_radio),
            overlayColor: Colors.black,
            overlayOpacity: 0.7,
            disableBarrierInteraction: true,
            onTargetClick: widget.alTocarObjetivo ?? () {},
            disposeOnTap: false,
            enableAutoScroll: false,
            // La librería deja el fondo y lo iluminado como botones sin nombre:
            // el lector de pantalla solo debe encontrar la nube.
            container: BlockSemantics(
              child: KeyedSubtree(key: _nubeKey, child: widget.nube),
            ),
            child: const SizedBox.expand(),
          ),
        ),
      ],
    ),
  );
}
