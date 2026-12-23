import 'dart:ui' show lerpDouble;

import 'package:flutter/material.dart';

import '../../../core/extensions/context_extensions.dart';
import '../../../core/theme/tokens/app_spacing.dart';

/// Globo de diálogo de la mascota: lo que dice en los avisos, en Perfil y en el
/// tutorial. Va siempre encima de ella, con la punta hacia su cara.
class GloboMascota extends StatelessWidget {
  const GloboMascota({
    super.key,
    required this.punta,
    required this.child,
    this.relleno = const EdgeInsets.symmetric(
      horizontal: AppSpacing.lg,
      vertical: AppSpacing.md,
    ),
    this.margenPunta = FormaGlobo.margen,
    this.elevacion = 0,
    this.onTap,
  });

  /// Dónde sale la punta: -1 la esquina izquierda, 1 la derecha.
  final double punta;

  /// Ver [FormaGlobo.margenPunta].
  final double margenPunta;
  final EdgeInsets relleno;
  final double elevacion;
  final VoidCallback? onTap;
  final Widget child;

  /// Hacia la punta: de ahí nace y ahí vuelve el globo.
  static Alignment origen(double punta) => Alignment(punta, 1);

  /// Para un `AnimatedSwitcher`: el globo sale de la boca de la mascota.
  static AnimatedSwitcherTransitionBuilder transicion(double punta) =>
      (child, animacion) =>
          _Brotar(animacion: animacion, punta: punta, child: child);

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final contenido = Padding(
      padding: relleno + const EdgeInsets.only(bottom: FormaGlobo.altoPunta),
      child: child,
    );
    return Material(
      color: colors.surfaceContainerHighest,
      elevation: elevacion,
      shadowColor: const Color(0x40000000),
      shape: FormaGlobo(
        punta: punta,
        margenPunta: margenPunta,
        side: BorderSide(color: colors.primary, width: 1.5),
      ),
      clipBehavior: Clip.antiAlias,
      child: onTap == null
          ? contenido
          : InkWell(onTap: onTap, child: contenido),
    );
  }
}

/// Cuerpo muy redondeado con una punta curva abajo.
class FormaGlobo extends OutlinedBorder {
  const FormaGlobo({
    required this.punta,
    this.margenPunta = margen,
    super.side,
  });

  static const double margen = 4;

  static const double altoPunta = 16;
  static const double _radio = 34;
  static const double _base = 30;

  /// De -1 (esquina izquierda) a 1 (derecha).
  final double punta;

  /// Distancia de la punta a los bordes cuando está en una esquina.
  final double margenPunta;

  Path _trazo(Rect r) {
    final cuerpo = Rect.fromLTRB(r.left, r.top, r.right, r.bottom - altoPunta);
    final redondo = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          cuerpo,
          Radius.circular(
            cuerpo.shortestSide / 2 < _radio ? cuerpo.shortestSide / 2 : _radio,
          ),
        ),
      );
    // La punta se abre hacia el lado contrario: se inclina hacia la mascota.
    final s = punta <= 0 ? 1.0 : -1.0;
    final x =
        r.left + margenPunta + (punta + 1) / 2 * (r.width - margenPunta * 2);
    final dentro = cuerpo.bottom - 14;
    final pico = Path()
      ..moveTo(x, r.bottom)
      ..quadraticBezierTo(x + 6 * s, cuerpo.bottom, x + 7 * s, dentro)
      ..lineTo(x + _base * s, dentro)
      ..lineTo(x + _base * s, cuerpo.bottom)
      ..quadraticBezierTo(x + 13 * s, cuerpo.bottom + 3, x, r.bottom)
      ..close();
    return Path.combine(PathOperation.union, redondo, pico);
  }

  @override
  Path getOuterPath(Rect rect, {TextDirection? textDirection}) => _trazo(rect);

  @override
  Path getInnerPath(Rect rect, {TextDirection? textDirection}) =>
      _trazo(rect.deflate(side.strokeInset));

  @override
  void paint(Canvas canvas, Rect rect, {TextDirection? textDirection}) {
    if (side.style == BorderStyle.none) return;
    // Centrado en el borde: no deja asomar un filo del relleno.
    canvas.drawPath(
      _trazo(rect),
      side.toPaint()..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  FormaGlobo copyWith({BorderSide? side}) => FormaGlobo(
    punta: punta,
    margenPunta: margenPunta,
    side: side ?? this.side,
  );

  @override
  FormaGlobo scale(double t) => FormaGlobo(
    punta: punta,
    margenPunta: margenPunta * t,
    side: side.scale(t),
  );

  @override
  ShapeBorder? lerpFrom(ShapeBorder? a, double t) => a is FormaGlobo
      ? FormaGlobo(
          punta: lerpDouble(a.punta, punta, t)!,
          margenPunta: lerpDouble(a.margenPunta, margenPunta, t)!,
          side: BorderSide.lerp(a.side, side, t),
        )
      : super.lerpFrom(a, t);

  @override
  bool operator ==(Object other) =>
      other is FormaGlobo &&
      other.punta == punta &&
      other.margenPunta == margenPunta &&
      other.side == side;

  @override
  int get hashCode => Object.hash(punta, margenPunta, side);
}

/// Vuelve a sacar el globo de la mascota cada vez que cambia [frase]: se nota
/// que dice algo nuevo aunque el globo sea el mismo.
class GloboQueHabla extends StatefulWidget {
  const GloboQueHabla({
    super.key,
    required this.frase,
    required this.punta,
    required this.child,
  });

  final String frase;
  final double punta;
  final Widget child;

  @override
  State<GloboQueHabla> createState() => _GloboQueHablaState();
}

class _GloboQueHablaState extends State<GloboQueHabla>
    with SingleTickerProviderStateMixin {
  late final _aparece = AnimationController(
    vsync: this,
    duration: AppMotion.stageEnter,
  );
  String? _dicha;

  void _hablar() {
    _dicha = widget.frase;
    if (MediaQuery.disableAnimationsOf(context)) {
      _aparece.value = 1;
    } else {
      _aparece.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_dicha == null) _hablar();
  }

  @override
  void didUpdateWidget(GloboQueHabla old) {
    super.didUpdateWidget(old);
    if (_dicha != widget.frase) _hablar();
  }

  @override
  void dispose() {
    _aparece.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _Brotar(animacion: _aparece, punta: widget.punta, child: widget.child);
}

class _Brotar extends StatelessWidget {
  const _Brotar({
    required this.animacion,
    required this.punta,
    required this.child,
  });

  final Animation<double> animacion;
  final double punta;
  final Widget child;

  static final _tamano = Tween(
    begin: 0.55,
    end: 1.0,
  ).chain(CurveTween(curve: Curves.easeOutBack));
  static final _opacidad = CurveTween(curve: const Interval(0, 0.5));

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: animacion.drive(_opacidad),
    // El lector de pantalla no espera a la animación.
    alwaysIncludeSemantics: true,
    child: ScaleTransition(
      scale: animacion.drive(_tamano),
      alignment: GloboMascota.origen(punta),
      child: child,
    ),
  );
}
