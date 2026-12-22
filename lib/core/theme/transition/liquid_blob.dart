import 'dart:math' as math;
import 'dart:ui';

/// Genera la silueta de una "mancha líquida" que crece desde un punto,
/// ondulando de forma orgánica hasta cubrir todo el área.
///
/// Es independiente de widgets: recibe progreso, centro y tamaño y devuelve
/// un [Path]. Así se puede reutilizar en cualquier transición (tema,
/// revelar pantallas, etc.).
class LiquidBlob {
  LiquidBlob({this.points = 10, this.wobble = 0.24, math.Random? random})
    : assert(points >= 3),
      assert(wobble >= 0 && wobble < 1) {
    final rnd = random ?? math.Random();
    _phases = List.generate(points, (_) => rnd.nextDouble() * math.pi * 2);
    _spin = rnd.nextDouble() * math.pi * 2;
  }

  /// Cantidad de puntos de control del contorno.
  final int points;

  /// Intensidad de la ondulación (0 = círculo perfecto).
  final double wobble;

  late final List<double> _phases;
  late final double _spin;

  /// Margen extra para que el lóbulo más pequeño supere la esquina más lejana.
  static const double _overshoot = 60;

  /// Radio final necesario para cubrir [size] desde [center], incluso en el
  /// lóbulo más pequeño de la mancha. Funciona en cualquier tamaño u
  /// orientación de pantalla.
  double maxRadius(Offset center, Size size) {
    final far = [
      center.distance,
      (Offset(size.width, 0) - center).distance,
      (Offset(0, size.height) - center).distance,
      (Offset(size.width, size.height) - center).distance,
    ].reduce(math.max);
    return far / (1 - wobble) + _overshoot;
  }

  /// Contorno de la mancha para un [progress] lineal entre 0 y 1.
  Path pathAt(double progress, Offset center, Size size) {
    final p = progress.clamp(0.0, 1.0);
    final r = math.max(2.0, maxRadius(center, size) * _easeInOutCubic(p));
    return _contour(p, center, r);
  }

  /// Contorno de una gota de radio [radius] centrada en el origen, ondulando
  /// según [progress]: para mover un líquido en vez de cubrir un área.
  Path dropAt(double progress, double radius) =>
      _contour(progress, Offset.zero, radius);

  Path _contour(double p, Offset center, double r) {
    final t = p * math.pi * 2.2;

    final pts = List<Offset>.generate(points, (i) {
      final a = (i / points) * math.pi * 2 + _spin + p * 0.9;
      final k =
          1 +
          wobble *
              (0.55 * math.sin(2 * a + _phases[i] + t) +
                  0.3 * math.sin(3 * a - t * 1.4 + _phases[(i + 3) % points]) +
                  0.15 * math.sin(5 * a + t * 0.7));
      return center + Offset(math.cos(a), math.sin(a)) * (r * k);
    });

    return _smoothClosedPath(pts);
  }

  static double _easeInOutCubic(double t) =>
      t < 0.5 ? 4 * t * t * t : 1 - math.pow(-2 * t + 2, 3) / 2;

  /// Spline Catmull-Rom cerrada a través de los puntos, como curvas Bézier.
  static Path _smoothClosedPath(List<Offset> pts) {
    final n = pts.length;
    final path = Path()..moveTo(pts[0].dx, pts[0].dy);
    for (var i = 0; i < n; i++) {
      final p0 = pts[(i - 1 + n) % n];
      final p1 = pts[i];
      final p2 = pts[(i + 1) % n];
      final p3 = pts[(i + 2) % n];
      final c1 = p1 + (p2 - p0) / 6;
      final c2 = p2 - (p3 - p1) / 6;
      path.cubicTo(c1.dx, c1.dy, c2.dx, c2.dy, p2.dx, p2.dy);
    }
    return path..close();
  }
}
