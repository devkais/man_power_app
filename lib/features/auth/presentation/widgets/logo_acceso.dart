import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/transition/liquid_blob.dart';
import '../../../../core/widgets/widgets.dart';

/// Logo del acceso: grande sobre el formulario o, con un aviso sobre el
/// celular, en el encabezado, donde también está en Inicio.
///
/// Es un solo logo con una [GlobalKey]: al ponerlo en su otro lugar se derrite
/// donde se veía, viaja como una gota y se vuelve a formar. Con movimiento
/// reducido cambia de lugar sin viajar.
class LogoAcceso extends StatefulWidget {
  const LogoAcceso({required GlobalKey super.key, required this.enEncabezado});

  final bool enEncabezado;

  /// La misma que la transición líquida de tema.
  static const viaje = Duration(milliseconds: 1150);

  /// Lo que tarda en dejar libre su lugar: lo que aparezca ahí espera esto.
  static const despeje = Duration(milliseconds: 480);

  @override
  State<LogoAcceso> createState() => _LogoAccesoState();
}

class _LogoAccesoState extends State<LogoAcceso>
    with SingleTickerProviderStateMixin {
  late final _viaje = AnimationController(
    vsync: this,
    duration: LogoAcceso.viaje,
    value: 1,
  );

  @override
  void didUpdateWidget(LogoAcceso anterior) {
    super.didUpdateWidget(anterior);
    if (anterior.enEncabezado == widget.enEncabezado) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _viaje.value = 1;
    } else {
      // Si cambia de rumbo a mitad de camino, ya es líquido.
      _viaje.forward(from: _viaje.isAnimating ? _Fases.derretido : 0);
    }
  }

  @override
  void dispose() {
    _viaje.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _LogoLiquido(
    viaje: _viaje,
    enEncabezado: widget.enEncabezado,
    // La gota tiene el color de cada imagen del logo.
    color: context.isDark ? Colors.white : context.kais.brand,
    child: widget.enEncabezado
        ? const AppLogo.header()
        : const AppLogo(width: 240),
  );
}

/// Qué ocurre en cada tramo del viaje (0 → 1). Los tramos se solapan para que
/// el logo, la gota y el logo nuevo sean el mismo líquido.
abstract final class _Fases {
  /// Desde aquí ya no queda logo en el origen: solo la gota.
  static const derretido = 0.30;

  static const licua = Interval(0, 0.16, curve: Curves.easeOut);
  static const seRecoge = Interval(0.04, 0.28, curve: Curves.easeInOut);
  static const seDeshace = Interval(0.22, derretido);
  static const gotaNace = Interval(0.02, 0.26, curve: Curves.easeInOut);
  static const avanza = Interval(0.22, 0.74, curve: Curves.easeInOutCubic);
  static const seForma = Interval(0.66, 0.74);
  static const gotaSeVierte = Interval(0.68, 0.92, curve: Curves.easeInOut);
  static const seAbre = Interval(0.68, 0.98, curve: Cubic(0.3, 1.25, 0.5, 1));
  static const solidifica = Interval(0.76, 1, curve: Curves.easeInOut);

  /// Tamaño del logo recogido: cabe dentro de la gota.
  static const recogido = 0.36;
}

class _LogoLiquido extends SingleChildRenderObjectWidget {
  const _LogoLiquido({
    required this.viaje,
    required this.enEncabezado,
    required this.color,
    required super.child,
  });

  final Animation<double> viaje;
  final bool enEncabezado;
  final Color color;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderLogoLiquido(viaje, enEncabezado, color);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderLogoLiquido renderObject,
  ) => renderObject
    ..enEncabezado = enEncabezado
    ..color = color;
}

/// Pinta el hijo entre donde se vio por última vez y su lugar de ahora. Se
/// resuelve al pintar porque el lugar nuevo solo se conoce tras el layout.
class _RenderLogoLiquido extends RenderProxyBox {
  _RenderLogoLiquido(this._viaje, this._enEncabezado, this._color);

  final Animation<double> _viaje;
  final _gota = LiquidBlob();

  /// Dónde se vio por última vez y de dónde sale el viaje, en la pantalla.
  Rect? _visto;
  Rect? _origen;

  /// Del lugar de ahora a donde se ve; `null` si ya llegó.
  Matrix4? _movimiento;

  bool _enEncabezado;
  set enEncabezado(bool valor) {
    if (valor == _enEncabezado) return;
    _enEncabezado = valor;
    _origen = _visto;
    markNeedsPaint();
  }

  Color _color;
  set color(Color valor) {
    if (valor == _color) return;
    _color = valor;
    markNeedsPaint();
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _viaje.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _viaje.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void applyPaintTransform(RenderBox child, Matrix4 transform) {
    if (_movimiento case final m?) transform.multiply(m);
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final global = localToGlobal(Offset.zero);
    final lugar = global & size;
    final origen = _origen;
    if (origen == null || _viaje.isCompleted || lugar.isEmpty) {
      _visto = lugar;
      _movimiento = null;
      super.paint(context, offset);
      return;
    }
    final t = _viaje.value;
    final visto = Rect.lerp(origen, lugar, _Fases.avanza.transform(t))!;
    _visto = visto;
    _movimiento = Matrix4.diagonal3Values(
      visto.width / lugar.width,
      visto.height / lugar.height,
      1,
    )..setTranslationRaw(visto.left - lugar.left, visto.top - lugar.top, 0);

    // De la pantalla al lienzo.
    final aLienzo = offset - global;
    _pintarViaje(
      context,
      offset,
      t,
      desde: origen.shift(aLienzo),
      hasta: lugar.shift(aLienzo),
      ancho: visto.width,
    );
  }

  void _pintarViaje(
    PaintingContext context,
    Offset offset,
    double t, {
    required Rect desde,
    required Rect hasta,
    required double ancho,
  }) {
    final canvas = context.canvas;
    final zona = desde.expandToInclude(hasta).inflate(80);
    final fluidez =
        _Fases.licua.transform(t) * (1 - _Fases.solidifica.transform(t));
    // Lo que está cerca se une con cuellos curvos, como un líquido: se
    // desenfoca y se recorta por opacidad. En dos capas porque el desenfoque
    // trabaja a menor resolución y, recortado ahí, el borde sale dentado.
    final radio = 0.04 * ancho * fluidez;
    canvas
      ..saveLayer(zona, Paint()..colorFilter = _recorte(fluidez))
      ..saveLayer(
        zona,
        Paint()
          ..imageFilter = ui.ImageFilter.blur(
            sigmaX: radio,
            sigmaY: radio,
            tileMode: TileMode.decal,
          ),
      );

    final queda = 1 - _Fases.seDeshace.transform(t);
    if (queda > 0) {
      final escala = ui.lerpDouble(
        1,
        _Fases.recogido,
        _Fases.seRecoge.transform(t),
      )!;
      _pintarLogo(context, offset, zona, desde, queda, escala);
    }
    final formado = _Fases.seForma.transform(t);
    if (formado > 0) {
      final escala = ui.lerpDouble(
        _Fases.recogido,
        1,
        _Fases.seAbre.transform(t),
      )!;
      _pintarLogo(context, offset, zona, hasta, formado, escala);
    }
    final gota =
        _Fases.gotaNace.transform(t) * (1 - _Fases.gotaSeVierte.transform(t));
    if (gota > 0) _pintarGotas(canvas, t, desde, hasta, gota);

    canvas
      ..restore()
      ..restore();
  }

  /// Vuelve nítido el borde desenfocado. Con [fluidez] 0 no cambia nada.
  static ColorFilter _recorte(double fluidez) {
    final contraste = 1 + 17 * fluidez;
    final corte = -0.3 * 255 * (contraste - 1);
    return ColorFilter.matrix([
      ...[1, 0, 0, 0, 0],
      ...[0, 1, 0, 0, 0],
      ...[0, 0, 1, 0, 0],
      ...[0, 0, 0, contraste, corte],
    ]);
  }

  void _pintarLogo(
    PaintingContext context,
    Offset offset,
    Rect zona,
    Rect donde,
    double opacidad,
    double escala,
  ) {
    final canvas = context.canvas
      ..saveLayer(zona, Paint()..color = Color.fromRGBO(0, 0, 0, opacidad))
      ..translate(donde.center.dx, donde.center.dy)
      ..scale(
        escala * donde.width / size.width,
        escala * donde.height / size.height,
      )
      ..translate(-offset.dx - size.width / 2, -offset.dy - size.height / 2);
    super.paint(context, offset);
    canvas.restore();
  }

  /// La gota que guía y las que la siguen con retraso; el filtro las une.
  void _pintarGotas(
    Canvas canvas,
    double t,
    Rect desde,
    Rect hasta,
    double tamano,
  ) {
    const estela = [1.0, 0.72, 0.52, 0.36, 0.22];
    final a = desde.center;
    final b = hasta.center;
    // Sube antes de ir hacia el lado (y al volver, baja al final).
    final giro = a.dy > b.dy
        ? Offset(ui.lerpDouble(a.dx, b.dx, 0.3)!, b.dy)
        : Offset(ui.lerpDouble(b.dx, a.dx, 0.3)!, a.dy);
    Offset punto(double s) {
      final u = 1 - s;
      return a * (u * u) + giro * (2 * u * s) + b * (s * s);
    }

    final pintura = Paint()..color = _color;
    for (final (i, proporcion) in estela.indexed) {
      final s = _Fases.avanza.transform((t - i * 0.035).clamp(0.0, 1.0));
      final radio =
          0.2 *
          ui.lerpDouble(desde.width, hasta.width, s)! *
          tamano *
          proporcion;
      if (radio < 0.5) continue;
      // Se estira a media carrera, en la dirección en que avanza.
      final rumbo = punto(math.min(1, s + 0.01)) - punto(math.max(0, s - 0.01));
      final estiro = 1 + 0.45 * math.sin(math.pi * s);
      final centro = punto(s);
      canvas
        ..save()
        ..translate(centro.dx, centro.dy)
        ..rotate(rumbo.direction)
        ..scale(estiro, 1 / estiro)
        ..drawPath(_gota.dropAt(t + i * 0.2, radio), pintura)
        ..restore();
    }
  }
}
