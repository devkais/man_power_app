import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';

/// Reloj de arena en bucle: la arena cae, llena la parte de abajo y el reloj
/// se da la vuelta. Es decorativo (sin semántica) y con movimiento reducido se
/// queda quieto a media caída.
class RelojArena extends StatefulWidget {
  const RelojArena({super.key, this.lado = 96});

  final double lado;

  @override
  State<RelojArena> createState() => _RelojArenaState();
}

class _RelojArenaState extends State<RelojArena>
    with SingleTickerProviderStateMixin {
  static const _vuelta = Duration(milliseconds: 4200);
  static const _enReposo = 0.35;

  late final _ciclo = AnimationController(vsync: this, duration: _vuelta);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _ciclo.value = _enReposo;
    } else if (!_ciclo.isAnimating) {
      _ciclo.repeat();
    }
  }

  @override
  void dispose() {
    _ciclo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return RepaintBoundary(
      child: CustomPaint(
        size: Size.square(widget.lado),
        painter: _RelojPainter(
          ciclo: _ciclo,
          trazo: colors.primary,
          vidrio: context.isDark
              ? colors.primaryContainer.withValues(alpha: 0.25)
              : colors.secondaryContainer.withValues(alpha: 0.35),
        ),
      ),
    );
  }
}

/// Dibujado en una cuadrícula de 96 × 96.
class _RelojPainter extends CustomPainter {
  _RelojPainter({
    required this.ciclo,
    required this.trazo,
    required this.vidrio,
  }) : super(repaint: ciclo);

  final Animation<double> ciclo;
  final Color trazo;
  final Color vidrio;

  static final _contorno = Path()
    ..moveTo(28, 17)
    ..lineTo(68, 17)
    ..lineTo(68, 24)
    ..cubicTo(68, 34, 55, 43, 49.5, 46.5)
    ..lineTo(49.5, 49.5)
    ..cubicTo(55, 53, 68, 62, 68, 72)
    ..lineTo(68, 79)
    ..lineTo(28, 79)
    ..lineTo(28, 72)
    ..cubicTo(28, 62, 41, 53, 46.5, 49.5)
    ..lineTo(46.5, 46.5)
    ..cubicTo(41, 43, 28, 34, 28, 24)
    ..close();

  // Fracciones del ciclo en que ocurre cada cosa.
  static const _vaciado = Interval(0.04, 0.70);
  static const _llenado = Interval(0.06, 0.70);
  static const _chorroSale = Interval(0.03, 0.08, curve: Curves.easeInOut);
  static const _chorroCesa = Interval(0.66, 0.70, curve: Curves.easeInOut);
  // Se pasa un poco de la media vuelta y se asienta.
  static const _giro = Interval(0.74, 0.94, curve: Cubic(0.28, 1.12, 0.42, 1));

  @override
  void paint(Canvas canvas, Size size) {
    final t = ciclo.value;
    final linea = Paint()
      ..color = trazo
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;

    canvas
      ..scale(size.width / 96, size.height / 96)
      ..translate(48, 48)
      ..rotate(_giro.transform(t) * math.pi)
      ..translate(-48, -48)
      ..drawPath(_contorno, Paint()..color = vidrio)
      ..save()
      ..clipPath(_contorno)
      // Arriba baja hacia el cuello; abajo sube desde la base.
      ..drawRect(
        Rect.fromLTRB(24, 45 - 26 * (1 - _vaciado.transform(t)), 72, 45),
        Paint()..color = trazo.withValues(alpha: 0.85),
      )
      ..drawRect(
        Rect.fromLTRB(24, 81 - 26 * _llenado.transform(t), 72, 81),
        Paint()..color = trazo,
      )
      ..restore();

    final chorro = _chorroSale.transform(t) - _chorroCesa.transform(t);
    if (chorro > 0) {
      canvas.drawLine(
        const Offset(48, 47),
        Offset(48, 47 + 32 * (0.2 + 0.8 * chorro)),
        linea
          ..color = trazo.withValues(alpha: 0.8 * chorro)
          ..strokeWidth = 2,
      );
    }
    canvas.drawPath(
      _contorno,
      linea
        ..color = trazo
        ..strokeWidth = 2.6,
    );
    linea.strokeWidth = 3.2;
    canvas
      ..drawLine(const Offset(23, 15), const Offset(73, 15), linea)
      ..drawLine(const Offset(23, 81), const Offset(73, 81), linea);
  }

  @override
  bool shouldRepaint(_RelojPainter anterior) =>
      anterior.trazo != trazo || anterior.vidrio != vidrio;
}
