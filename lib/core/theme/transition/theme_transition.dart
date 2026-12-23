import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'liquid_blob.dart';

/// Transición "líquida" de cambio de tema: el tema nuevo se derrama desde el
/// punto tocado como una mancha orgánica que crece hasta cubrir la pantalla.
///
/// Uso:
/// 1. Envuelve la app con [ThemeTransitionHost] (por fuera de `MaterialApp`,
///    para que también se capturen bottom sheets y diálogos).
/// 2. Al cambiar de tema llama a:
///    ```dart
///    ThemeTransition.run(
///      context,
///      origin: ThemeTransition.originOf(context),
///      apply: () => /* cambia el ThemeMode */,
///    );
///    ```
///
/// Si la app deja el primer plano se corta: la captura muestra la pantalla
/// anterior por encima de todo, también de lo que oculta datos privados.
///
/// Si el sistema pide reducir el movimiento se hace un fundido suave.
abstract final class ThemeTransition {
  /// Ejecuta [apply] (que debe cambiar el tema) dentro de la transición,
  /// centrada en [origin] (coordenadas globales). Si no hay
  /// [ThemeTransitionHost] arriba en el árbol, solo llama a [apply].
  static Future<void> run(
    BuildContext context, {
    required Offset origin,
    required VoidCallback apply,
  }) {
    final host = context.findAncestorStateOfType<_ThemeTransitionHostState>();
    if (host == null) {
      apply();
      return Future.value();
    }
    return host.run(origin: origin, apply: apply);
  }

  /// Centro global del widget de [context] (p. ej. el interruptor tocado).
  static Offset originOf(BuildContext context) {
    final box = context.findRenderObject();
    if (box is RenderBox && box.hasSize) {
      return box.localToGlobal(box.size.center(Offset.zero));
    }
    return Offset.zero;
  }

  /// `true` mientras la transición está en curso. Úsalo para desactivar
  /// otras animaciones de tema (p. ej. `themeAnimationDuration`).
  static bool isRunning(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<_ThemeTransitionScope>()
          ?.running ??
      false;
}

/// Contenedor que captura la pantalla y pinta la transición encima.
class ThemeTransitionHost extends StatefulWidget {
  const ThemeTransitionHost({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 1150),
    this.fadeDuration = const Duration(milliseconds: 450),
    this.blobBuilder,
  });

  final Widget child;

  /// Duración de la mancha líquida.
  final Duration duration;

  /// Duración del fundido cuando se reduce el movimiento.
  final Duration fadeDuration;

  /// Permite personalizar la mancha (puntos, ondulación).
  final LiquidBlob Function()? blobBuilder;

  @override
  State<ThemeTransitionHost> createState() => _ThemeTransitionHostState();
}

enum _Mode { liquid, fade }

class _ThemeTransitionHostState extends State<ThemeTransitionHost>
    with SingleTickerProviderStateMixin, WidgetsBindingObserver {
  final _boundaryKey = GlobalKey(debugLabel: 'theme-transition-boundary');
  late final AnimationController _controller = AnimationController(vsync: this);

  ui.Image? _snapshot;
  Size? _snapshotSize;

  /// Vistas nativas marcadas con [ThemeTransitionForeground]. La captura no
  /// puede incluirlas, así que la captura deja un hueco donde están: se ven
  /// vivas (ya con el tema nuevo) sin sacarlas de su lugar ni recrearlas.
  final _vistasNativas = <_ThemeTransitionForegroundState>{};

  /// Huecos de la captura durante la transición en curso.
  List<RRect> _huecos = const [];

  List<RRect> _medirHuecos() {
    final hostBox = context.findRenderObject();
    if (hostBox is! RenderBox || !hostBox.attached) return const [];
    return [
      for (final vista in _vistasNativas)
        if (vista.context.findRenderObject() case final RenderBox box
            when box.attached && box.hasSize)
          (vista.widget.forma?.call(box.size) ??
                  RRect.fromRectAndRadius(Offset.zero & box.size, Radius.zero))
              .shift(hostBox.globalToLocal(box.localToGlobal(Offset.zero))),
    ];
  }

  LiquidBlob? _blob;
  Offset _origin = Offset.zero;
  _Mode _mode = _Mode.liquid;

  bool get _running => _snapshot != null;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) _cortar();
  }

  void _cortar() {
    if (!_running) return;
    _controller.stop(canceled: true);
    _finish();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller.dispose();
    _snapshot?.dispose();
    super.dispose();
  }

  Future<void> run({
    required Offset origin,
    required VoidCallback apply,
  }) async {
    final boundary = _boundaryKey.currentContext?.findRenderObject();
    // Una transición a la vez; si no se puede capturar, cambio directo.
    if (_running || boundary is! RenderRepaintBoundary || !boundary.hasSize) {
      apply();
      return;
    }

    final reduceMotion =
        MediaQuery.maybeDisableAnimationsOf(context) ??
        View.of(context)
            .platformDispatcher
            .accessibilityFeatures
            .disableAnimations;
    final ui.Image image;
    try {
      image = boundary.toImageSync(
        pixelRatio: View.of(context).devicePixelRatio,
      );
    } catch (_) {
      apply();
      return;
    }

    setState(() {
      _snapshot = image;
      _snapshotSize = boundary.size;
      _origin = origin;
      _mode = reduceMotion ? _Mode.fade : _Mode.liquid;
      _blob = widget.blobBuilder?.call() ?? LiquidBlob();
      _huecos = _medirHuecos();
    });
    apply();

    _controller.duration = reduceMotion ? widget.fadeDuration : widget.duration;
    try {
      await _controller.forward(from: 0).orCancel;
    } on TickerCanceled {
      // El widget se desmontó o se canceló la transición.
    }
    _finish();
  }

  void _finish() {
    if (!mounted || _snapshot == null) return;
    final old = _snapshot;
    setState(() {
      _snapshot = null;
      _blob = null;
      _huecos = const [];
    });
    // Liberar después del frame que ya no la pinta.
    WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
  }

  @override
  Widget build(BuildContext context) {
    return _ThemeTransitionScope(
      running: _running,
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Si la pantalla rota o cambia de tamaño a mitad de la transición,
          // la captura ya no coincide: se termina de inmediato.
          if (_running && _snapshotSize != constraints.biggest) {
            WidgetsBinding.instance.addPostFrameCallback((_) => _cortar());
          }
          return Stack(
            fit: StackFit.expand,
            textDirection: TextDirection.ltr,
            children: [
              RepaintBoundary(key: _boundaryKey, child: widget.child),
              if (_snapshot != null)
                Positioned.fill(
                  // Bloquea toques durante la animación (≈1 s).
                  child: AbsorbPointer(
                    child: RepaintBoundary(
                      child: CustomPaint(
                        painter: _RevealPainter(
                          image: _snapshot!,
                          blob: _blob!,
                          origin: _origin,
                          mode: _mode,
                          huecos: _huecos,
                          progress: _controller,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _ThemeTransitionScope extends InheritedWidget {
  const _ThemeTransitionScope({required this.running, required super.child});

  final bool running;

  @override
  bool updateShouldNotify(_ThemeTransitionScope old) => old.running != running;
}

/// Pinta la captura del tema anterior con un "hueco" en forma de mancha por
/// donde se ve el tema nuevo (o la desvanece, en modo fundido).
class _RevealPainter extends CustomPainter {
  _RevealPainter({
    required this.image,
    required this.blob,
    required this.origin,
    required this.mode,
    required this.huecos,
    required this.progress,
  }) : super(repaint: progress);

  final ui.Image image;
  final LiquidBlob blob;
  final Offset origin;
  final _Mode mode;
  final List<RRect> huecos;
  final Animation<double> progress;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final src = Rect.fromLTWH(
      0,
      0,
      image.width.toDouble(),
      image.height.toDouble(),
    );
    final paint = Paint()..filterQuality = FilterQuality.medium;

    // Donde hay vistas nativas no se pinta la captura: se ven ellas.
    canvas.save();
    if (huecos.isNotEmpty) {
      final sinHuecos = Path()
        ..fillType = PathFillType.evenOdd
        ..addRect(rect);
      for (final hueco in huecos) {
        sinHuecos.addRRect(hueco);
      }
      canvas.clipPath(sinHuecos);
    }

    if (mode == _Mode.fade) {
      final opacity = Curves.easeOut.transform(1 - progress.value);
      paint.color = Color.fromRGBO(0, 0, 0, opacity);
      canvas
        ..drawImageRect(image, src, rect, paint)
        ..restore();
      return;
    }

    final hole = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(rect)
      ..addPath(blob.pathAt(progress.value, origin, size), Offset.zero);
    canvas
      ..save()
      ..clipPath(hole)
      ..drawImageRect(image, src, rect, paint)
      ..restore()
      ..restore();
  }

  @override
  bool shouldRepaint(_RevealPainter old) =>
      old.image != image ||
      old.blob != blob ||
      old.origin != origin ||
      old.mode != mode ||
      !listEquals(old.huecos, huecos);
}

/// Marca a [child] como vista nativa (p. ej. la barra Liquid Glass de iOS).
/// La captura de la transición no puede incluirla, así que mientras dura la
/// captura deja un hueco en su lugar y se ve la vista real, ya con el tema
/// nuevo. La vista no se mueve ni se recrea (recrear la barra nativa de iOS
/// la hacía saltar a la primera pestaña).
class ThemeTransitionForeground extends StatefulWidget {
  const ThemeTransitionForeground({super.key, required this.child, this.forma});

  final Widget child;

  /// Forma visible de la vista dentro de su caja (p. ej. la píldora flotante
  /// de la barra de iOS 26). Solo ahí se abre el hueco; fuera de ella sigue la
  /// captura y no se nota un corte recto. Por defecto, toda la caja.
  final RRect Function(Size size)? forma;

  @override
  State<ThemeTransitionForeground> createState() =>
      _ThemeTransitionForegroundState();
}

class _ThemeTransitionForegroundState extends State<ThemeTransitionForeground> {
  _ThemeTransitionHostState? _host;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final host = context.findAncestorStateOfType<_ThemeTransitionHostState>();
    if (host != _host) {
      _host?._vistasNativas.remove(this);
      _host = host?.._vistasNativas.add(this);
    }
  }

  @override
  void dispose() {
    _host?._vistasNativas.remove(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
