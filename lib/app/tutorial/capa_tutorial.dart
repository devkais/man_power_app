import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/tokens/app_spacing.dart';
import '../../core/theme/transition/theme_transition.dart';
import '../../features/auth/public/providers.dart';
import '../../features/avisos/presentation/bandeja_sheet.dart';
import '../../features/tutorial/public/providers.dart';
import '../../features/tutorial/public/ui.dart';
import '../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../router/app_destinations.dart';
import '../router/app_routes.dart';

/// Si la app ofrece el tutorial por su cuenta a quien no lo ha visto. Lo
/// enciende `main.dart`; en las pruebas, solo las que lo piden.
final tutorialAutomaticoProvider = Provider<bool>((ref) => false);

/// Pestaña donde está cada cosa que señala el tutorial.
String rutaDeObjetivo(ObjetivoTutorial objetivo) => switch (objetivo) {
  ObjetivoTutorial.tarjetaHoy ||
  ObjetivoTutorial.marcarAsistencia ||
  ObjetivoTutorial.mascotaFlotante ||
  ObjetivoTutorial.campanaAvisos => AppRoutes.inicio,
  ObjetivoTutorial.saldoVacaciones ||
  ObjetivoTutorial.solicitarVacaciones => AppRoutes.vacaciones,
  ObjetivoTutorial.selectorAsistencias => AppRoutes.asistencias,
  ObjetivoTutorial.preferencias => AppRoutes.perfil,
};

/// Lleva a la persona a lo que señala cada paso: abre su pestaña, desplaza la
/// página, mide dónde quedó y ahí pone a la mascota. Va sobre el shell.
///
/// También decide **cuándo** ofrecerlo: en Inicio, con la app a la vista y sin
/// nada encima. Si le toca o no a esta cuenta lo sabe `TutorialViewModel`.
class CapaTutorial extends ConsumerStatefulWidget {
  const CapaTutorial({
    super.key,
    required this.semilla,
    required this.pestana,
    required this.irA,
    required this.ranuraDe,
    required this.altoBarra,
    required this.ofertasResueltas,
  });

  final String semilla;

  /// Pestaña abierta.
  final int pestana;
  final void Function(int pestana) irA;

  /// Lugar de una pestaña en la barra, en coordenadas de la pantalla: se
  /// señala si lo que se busca no está (sin conexión, sin cuenta).
  final Rect? Function(int pestana) ranuraDe;
  final double altoBarra;

  /// Ya se ofreció lo que va antes: entrar con huella o rostro.
  final bool ofertasResueltas;

  /// Lo que se espera a que aparezca lo señalado antes de señalar su pestaña.
  /// Si aparece después, el foco va hacia él.
  static const espera = Duration(milliseconds: 400);

  /// Lo que debe estar todo en calma antes de la bienvenida: da tiempo a ver
  /// Inicio y a que un recordatorio pulsado abra Marcar.
  static const calma = Duration(milliseconds: 800);

  @override
  ConsumerState<CapaTutorial> createState() => _CapaTutorialState();
}

class _CapaTutorialState extends ConsumerState<CapaTutorial> {
  static const _margen = 6.0;

  /// Lo que se ve: cambia cuando ya se sabe dónde está lo del paso nuevo.
  TutorialState _mostrado = const TutorialInactivo();
  Rect _foco = Rect.zero;
  double _radio = 0;

  late final AppLifecycleListener _ciclo;
  Timer? _oferta;

  Timer? _limite;
  bool _vencido = false;
  bool _arriba = false;
  bool _desplazando = false;
  bool _midiendo = false;

  @override
  void initState() {
    super.initState();
    ref.listenManual(tutorialViewModelProvider, (_, s) => _alCambiar(s));
    _ciclo = AppLifecycleListener(onStateChange: (_) => setState(() {}));
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _oferta?.cancel();
    _limite?.cancel();
    super.dispose();
  }

  /// `false` con otra pestaña, una hoja o un diálogo encima, la app bloqueada o
  /// fuera de primer plano (también tras un permiso del sistema) o el tema
  /// cambiando.
  bool _buenMomento(BuildContext context) {
    final ciclo = WidgetsBinding.instance.lifecycleState;
    return widget.ofertasResueltas &&
        appDestinations[widget.pestana].path == AppRoutes.inicio &&
        ref.watch(coberturaAccesoProvider) == CoberturaAcceso.ninguna &&
        (ciclo == null || ciclo == AppLifecycleState.resumed) &&
        (ModalRoute.isCurrentOf(context) ?? true) &&
        !ThemeTransition.isRunning(context);
  }

  void _programarOferta({required bool ofrecer}) {
    if (!ofrecer) {
      _oferta?.cancel();
      _oferta = null;
      return;
    }
    _oferta ??= Timer(CapaTutorial.calma, () {
      _oferta = null;
      if (mounted) ref.read(tutorialViewModelProvider.notifier).ofrecer();
    });
  }

  void _alCambiar(TutorialState s) {
    _limite?.cancel();
    _vencido = _arriba = _desplazando = false;
    if (s is TutorialInactivo) {
      setState(() => _mostrado = s);
      return;
    }
    if (s is TutorialEnPaso) {
      final destino = appDestinations.indexWhere(
        (d) => d.path == rutaDeObjetivo(s.paso.objetivo),
      );
      if (destino != widget.pestana) widget.irA(destino);
      _limite = Timer(CapaTutorial.espera, () {
        if (mounted) setState(() => _vencido = true);
      });
    }
    setState(() {});
  }

  /// Mide en cada cuadro que se dibuja, sin pedir ninguno: así sigue a lo
  /// señalado si la página carga, cambia de tamaño o gira.
  void _seguir() {
    if (_midiendo) return;
    _midiendo = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _midiendo = false;
      if (!mounted) return;
      if (ref.read(tutorialViewModelProvider) is TutorialInactivo) return;
      _medir();
      _seguir();
    });
  }

  void _medir() {
    final caja = context.findRenderObject();
    if (caja is! RenderBox || !caja.hasSize) return;
    final pantalla = Offset.zero & caja.size;
    switch (ref.read(tutorialViewModelProvider)) {
      case TutorialInactivo():
        return;
      case final TutorialBienvenida s:
        _mostrar(
          s,
          Rect.fromCenter(
            center: pantalla.center.translate(0, -pantalla.height / 12),
            width: 0,
            height: 0,
          ),
          0,
        );
      case final TutorialEnPaso s:
        if (_desplazando) return;
        final ancla = ref.read(anclasTutorialProvider).buscar(s.paso.objetivo);
        if (ancla != null) {
          final rect = caja.globalToLocal(ancla.rect.topLeft) & ancla.rect.size;
          if (_desplazar(ancla.context, rect, pantalla)) return;
          return _mostrar(
            s,
            _recortar(rect.inflate(_margen), pantalla),
            ancla.radio + _margen,
          );
        }
        // Puede estar más arriba, sin construir: la página se quedó donde la
        // persona la dejó.
        if (!_arriba) {
          _arriba = true;
          if (_subir()) return;
        }
        if (!_vencido) return;
        final ranura = widget.ranuraDe(widget.pestana);
        if (ranura == null) return;
        _mostrar(
          s,
          caja.globalToLocal(ranura.topLeft) & ranura.size,
          AppRadius.lg,
        );
    }
  }

  void _mostrar(TutorialState s, Rect foco, double radio) {
    if (identical(s, _mostrado) && foco == _foco && radio == _radio) return;
    setState(() {
      _mostrado = s;
      _foco = foco;
      _radio = radio;
    });
  }

  /// Lo que no deja lugar a la mascota ni arriba ni abajo (texto ampliado,
  /// celular pequeño o echado) se ilumina solo en parte.
  Rect _recortar(Rect r, Rect pantalla) {
    final dentro = r.intersect(pantalla.deflate(AppSpacing.xs));
    var maximo = pantalla.height * 0.45;
    final nube = GuiaTutorial.altoNube(context);
    if (dentro.top < nube) {
      final libre = pantalla.height - dentro.top - nube;
      maximo = libre.clamp(pantalla.height * 0.15, maximo);
    }
    return dentro.height <= maximo
        ? dentro
        : Rect.fromLTWH(dentro.left, dentro.top, dentro.width, maximo);
  }

  /// Vuelve al inicio la página de la pestaña abierta; `false` si ya estaba.
  bool _subir() {
    final raiz = appDestinations[widget.pestana].raiz.currentContext;
    if (raiz == null) return false;
    final pagina = PrimaryScrollController.maybeOf(raiz);
    if (pagina == null || !pagina.hasClients || pagina.offset <= 0) {
      return false;
    }
    pagina.jumpTo(0);
    return true;
  }

  /// Sube lo que quedó bajo el encabezado o la barra, o donde la mascota no
  /// cabe a su lado; `false` si no hace falta o no está en una página
  /// desplazable.
  bool _desplazar(BuildContext objetivo, Rect rect, Rect pantalla) {
    final pagina = Scrollable.maybeOf(objetivo)?.position;
    if (pagina == null) return false;
    final arriba = MediaQuery.paddingOf(context).top + kToolbarHeight;
    final abajo = pantalla.height - widget.altoBarra;
    final cabe =
        math.max(rect.top - arriba, abajo - rect.bottom) >=
        GuiaTutorial.altoNube(context);
    if (rect.top >= arriba && rect.bottom <= abajo && cabe) return false;
    // Justo bajo el encabezado: deja todo el espacio para la mascota.
    final destino = (pagina.pixels + rect.top - arriba - AppSpacing.lg).clamp(
      pagina.minScrollExtent,
      pagina.maxScrollExtent,
    );
    // Nada que hacer hasta que la página cargue más, si carga.
    if ((destino - pagina.pixels).abs() < 1) return false;
    if (MediaQuery.disableAnimationsOf(context)) {
      pagina.jumpTo(destino);
      return true;
    }
    _desplazando = true;
    final paso = ref.read(tutorialViewModelProvider);
    unawaited(
      pagina
          .animateTo(
            destino,
            duration: AppMotion.surfaceEnter,
            curve: AppMotion.enterCurve,
          )
          .whenComplete(() {
            if (!mounted) return;
            if (!identical(paso, ref.read(tutorialViewModelProvider))) return;
            setState(() => _desplazando = false);
          }),
    );
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(tutorialViewModelProvider);
    if (estado.activo) _seguir();
    final porOfrecer =
        ref.watch(tutorialAutomaticoProvider) &&
        estado is TutorialInactivo &&
        estado.porOfrecer;
    _programarOferta(ofrecer: porOfrecer && _buenMomento(context));
    if (_mostrado is TutorialInactivo) return const SizedBox.expand();
    return GuiaTutorial(
      estado: _mostrado,
      foco: _foco,
      radio: _radio,
      semilla: widget.semilla,
      abrirAvisos: () {
        if (mounted) showBandejaAvisos(context);
      },
    );
  }
}
