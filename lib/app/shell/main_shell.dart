import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:native_glass_navbar/native_glass_navbar.dart';

import '../../core/extensions/context_extensions.dart';
import '../../core/theme/tokens/app_spacing.dart';
import '../../core/theme/transition/theme_transition.dart';
import '../../core/widgets/widgets.dart';
import '../../features/actualizacion/presentation/actualizacion_view_model.dart';
import '../../features/auth/public/providers.dart';
import '../../features/auth/public/ui.dart';
import '../../features/avisos/presentation/avisos_providers.dart';
import '../../features/avisos/presentation/widgets/mascota_flotante.dart';
import '../../features/perfil/presentation/recordatorios_sync.dart';
import '../../features/tutorial/public/providers.dart';
import '../../features/tutorial/public/ui.dart';
import '../../features/vacaciones/public/ui.dart';
import '../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../shared/presentation/mascota/mascota_avatar.dart';
import '../../shared/presentation/mascota/vuelo_mascota.dart';
import '../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../avisos/anunciar_actualizacion.dart';
import '../avisos/anunciar_vacaciones.dart';
import '../router/app_destinations.dart';
import '../router/app_routes.dart';
import '../tutorial/capa_tutorial.dart';

/// Contenedor de las pestañas principales con la barra inferior translúcida.
/// Barra Liquid Glass disponible (iOS 26 o superior). Se consulta una vez.
final liquidGlassProvider = FutureProvider<bool>(
  (ref) => LiquidGlassHelper.isLiquidGlassSupported(),
);

class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key, required this.navigationShell});

  final StatefulNavigationShell navigationShell;

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell>
    with SingleTickerProviderStateMixin {
  late final AppLifecycleListener _ciclo;

  StatefulNavigationShell get navigationShell => widget.navigationShell;

  @override
  void initState() {
    super.initState();
    // Único oyente del ciclo de vida del shell. La renovación de la sesión y
    // la recarga de datos las decide `renovacionSesionSyncProvider`; al volver
    // se busca además una versión nueva (si pasó más de media hora).
    _ciclo = AppLifecycleListener(
      onStateChange: (estado) => ref
          .read(renovacionSesionSyncProvider.notifier)
          .alCambiarCiclo(estado),
      onResume: () =>
          ref.read(actualizacionViewModelProvider.notifier).revisar(),
    );
    // Al entrar a la app siempre se consulta si hay una versión nueva.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(actualizacionViewModelProvider.notifier).revisar(forzar: true);
        _ofrecerAcceso();
      }
    });
  }

  /// Tras entrar con la contraseña, una vez: entrar con huella o rostro.
  Future<void> _ofrecerAcceso() async {
    final acceso = ref.read(accesoBiometricoProvider.notifier);
    try {
      if (!await acceso.tomarOferta() || !mounted) return;
      if (await showActivarAccesoSheet(context) == false) {
        await acceso.rechazarOferta();
      }
    } finally {
      // Después, y no a la vez, puede ofrecerse el tutorial.
      if (mounted) setState(() => _ofertasResueltas = true);
    }
  }

  bool _ofertasResueltas = false;

  @override
  void dispose() {
    _ciclo.dispose();
    _vuelo.dispose();
    super.dispose();
  }

  void _irA(int index) {
    HapticFeedback.selectionClick();
    final desde = navigationShell.currentIndex;
    if (index != desde) {
      if (appDestinations[index].path == AppRoutes.perfil) {
        _volarHaciaPerfil();
      } else if (appDestinations[desde].path == AppRoutes.perfil) {
        _volarDesdePerfil();
      }
    }
    navigationShell.goBranch(
      index,
      initialLocation: index == navigationShell.currentIndex,
    );
  }

  // ── Vuelo de la mascota entre su lugar flotante y Perfil ────────────────

  late final _vuelo = AnimationController(
    vsync: this,
    duration: duracionVueloMascota,
  );
  final _stackKey = GlobalKey();
  Rect? _vueloDesde;
  Rect? _vueloHasta;

  /// Lugar de la cara flotante (lo fija el último `build`).
  Rect? _caraFlotante;

  bool get _puedeVolar =>
      ref.read(authViewModelProvider).value != null &&
      ref.read(mostrarMascotaProvider) &&
      !MediaQuery.disableAnimationsOf(context) &&
      MediaQuery.viewInsetsOf(context).bottom == 0 &&
      _caraFlotante != null;

  Rect? _rectAncla() {
    final box = anclaMascotaPerfil.currentContext?.findRenderObject();
    final stack = _stackKey.currentContext?.findRenderObject();
    if (box is! RenderBox || stack is! RenderBox) return null;
    if (!box.attached || !box.hasSize) return null;
    return stack.globalToLocal(box.localToGlobal(Offset.zero)) & box.size;
  }

  void _terminarVuelo() {
    _vuelo.stop();
    if (!mounted) return;
    ref.read(vueloMascotaProvider.notifier).poner(VueloMascota.quieta);
    setState(() => _vueloDesde = _vueloHasta = null);
  }

  void _volar(VueloMascota tipo, Rect desde, Rect hasta) {
    setState(() {
      _vueloDesde = desde;
      _vueloHasta = hasta;
    });
    ref.read(vueloMascotaProvider.notifier).poner(tipo);
    _vuelo.forward(from: 0).whenCompleteOrCancel(() {
      if (_vuelo.isCompleted) _terminarVuelo();
    });
  }

  /// De la burbuja flotante a la cara de Perfil. Perfil se dibuja después
  /// del cambio de pestaña: el destino se mide en el siguiente cuadro.
  void _volarHaciaPerfil() {
    if (_vuelo.isAnimating) _terminarVuelo();
    if (!_puedeVolar) return;
    final desde = _caraFlotante!;
    ref.read(vueloMascotaProvider.notifier).poner(VueloMascota.haciaPerfil);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final hasta = _rectAncla();
      if (!mounted || hasta == null) return _terminarVuelo();
      _volar(VueloMascota.haciaPerfil, desde, hasta);
    });
  }

  /// De la cara de Perfil de vuelta a su lugar flotante.
  void _volarDesdePerfil() {
    if (_vuelo.isAnimating) _terminarVuelo();
    final desde = _rectAncla();
    if (!_puedeVolar || desde == null) return;
    _volar(VueloMascota.desdePerfil, desde, _caraFlotante!);
  }

  @override
  Widget build(BuildContext context) {
    // Primero: las consultas que empiecen ahora esperan a la renovación.
    ref.watch(renovacionSesionSyncProvider);
    ref.watch(recordatoriosSyncProvider);
    ref.watch(anunciarVacacionesProvider);
    ref.watch(anunciarActualizacionProvider);
    WidgetsBinding.instance.addPostFrameCallback((_) => _medirBarra());
    final sinEmpleado = ref.watch(
      authViewModelProvider.select((s) => s.value?.tieneEmpleado == false),
    );
    // La acción central (+) se inserta a la mitad de las pestañas. Sin empleado
    // vinculado no hay vacaciones que solicitar.
    final mitad = (appDestinations.length / 2).ceil();
    final items = <Widget>[
      for (final (i, d) in appDestinations.indexed) ...[
        if (i == mitad && !sinEmpleado) const _AccionCentral(),
        Expanded(
          child: _NavItem(
            destination: d,
            selected: i == navigationShell.currentIndex,
            onTap: () => _irA(i),
          ),
        ),
      ],
    ];

    final usuarioId = ref.watch(
      authViewModelProvider.select((s) => s.value?.id),
    );
    final enPerfil =
        appDestinations[navigationShell.currentIndex].path == AppRoutes.perfil;
    final conTeclado = MediaQuery.viewInsetsOf(context).bottom > 0;
    final mostrarMascota = ref.watch(mostrarMascotaProvider);
    final vuelo = ref.watch(vueloMascotaProvider);
    final bloqueada = ref.watch(appBloqueadaProvider);
    // Guiando está con la persona: a su lugar vuelve cuando se señala a sí
    // misma.
    final guiando = ref.watch(
      tutorialViewModelProvider.select((s) => s.activo),
    );
    final senalada = ref.watch(
      tutorialViewModelProvider.select(
        (s) =>
            s is TutorialEnPaso &&
            s.paso.objetivo == ObjetivoTutorial.mascotaFlotante,
      ),
    );
    // Lo que tenga que avisar lo dice después: el tutorial está por empezar.
    final porOfrecer =
        ref.watch(tutorialAutomaticoProvider) &&
        ref.watch(
          tutorialViewModelProvider.select(
            (s) => s is TutorialInactivo && s.porOfrecer,
          ),
        ) &&
        appDestinations[navigationShell.currentIndex].path == AppRoutes.inicio;
    final mascotaVisible =
        usuarioId != null && mostrarMascota && !enPerfil && !conTeclado;

    final scaffold = Scaffold(
      extendBody: true,
      // Con la mascota visible, el contenido reserva su espacio al final.
      body: Builder(
        builder: (context) {
          Widget contenido = navigationShell;
          if (mascotaVisible) {
            final media = MediaQuery.of(context);
            contenido = MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(
                  bottom: media.padding.bottom + _espacioMascota,
                ),
              ),
              child: contenido,
            );
          }
          // Siempre la misma estructura: el aviso no recrea las pestañas.
          return Column(
            children: [
              if (sinEmpleado) const AvisoSinEmpleado(),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: sinEmpleado,
                  child: contenido,
                ),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: KeyedSubtree(
        key: _barraKey,
        child: _barraInferior(context, items, conSolicitar: !sinEmpleado),
      ),
    );

    if (usuarioId == null) return scaffold;
    return PopScope(
      canPop: !guiando,
      onPopInvokedWithResult: (salio, _) {
        if (!salio) ref.read(tutorialViewModelProvider.notifier).anterior();
      },
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Centrada sobre la pestaña Perfil (la última de la barra).
          final ranura =
              (constraints.maxWidth - AppSpacing.xs * 2) /
              (appDestinations.length + (sinEmpleado ? 0 : 1));
          final derecha =
              (AppSpacing.xs + ranura / 2 - (MascotaFlotante.tamano + 6) / 2)
                  .clamp(AppSpacing.sm, double.infinity);
          const lado = MascotaFlotante.tamano + 6;
          _caraFlotante = Rect.fromLTWH(
            constraints.maxWidth - derecha - lado,
            constraints.maxHeight - _altoBarra - AppSpacing.sm - lado,
            lado,
            lado,
          );
          final desde = _vueloDesde;
          final hasta = _vueloHasta;
          return Stack(
            key: _stackKey,
            children: [
              // Durante el tutorial nada de debajo se toca, se lee ni recibe el
              // foco de un teclado.
              AbsorbPointer(
                absorbing: guiando,
                child: ExcludeSemantics(
                  excluding: guiando,
                  child: ExcludeFocus(excluding: guiando, child: scaffold),
                ),
              ),
              Positioned(
                right: 0,
                bottom: _altoBarra + AppSpacing.sm,
                // Mientras viaja, solo se ve la mascota que vuela.
                child: Opacity(
                  opacity: vuelo == VueloMascota.quieta ? 1 : 0,
                  child: AbsorbPointer(
                    absorbing: guiando,
                    child: ExcludeSemantics(
                      excluding: guiando,
                      child: MascotaFlotante(
                        semilla: semillaMascota(usuarioId),
                        // Bloqueada no habla: nadie vería el aviso.
                        visible:
                            mascotaVisible &&
                            !bloqueada &&
                            (!guiando || senalada),
                        derecha: derecha,
                        callada: porOfrecer || senalada,
                        gesto: senalada
                            ? GuiaTutorial.gestoDe(
                                ObjetivoTutorial.mascotaFlotante,
                              )
                            : null,
                      ),
                    ),
                  ),
                ),
              ),
              if (desde != null && hasta != null)
                MascotaEnVuelo(
                  semilla: semillaMascota(usuarioId),
                  desde: desde,
                  hasta: hasta,
                  progreso: _vuelo,
                ),
              Positioned.fill(
                child: CapaTutorial(
                  semilla: semillaMascota(usuarioId),
                  pestana: navigationShell.currentIndex,
                  irA: navigationShell.goBranch,
                  ranuraDe: (i) => _ranuraDe(i, conSolicitar: !sinEmpleado),
                  altoBarra: _altoBarra,
                  ofertasResueltas: _ofertasResueltas,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  /// Barra inferior. En iOS 26+ es la barra nativa de Apple (Liquid Glass,
  /// burbuja flotante como WhatsApp) con el "+" dentro, al medio. En Android
  /// y en iOS anteriores se usa la barra propia translúcida.
  Widget _barraInferior(
    BuildContext context,
    List<Widget> items, {
    required bool conSolicitar,
  }) {
    final propia = GlassSurface(
      border: Border(
        top: BorderSide(color: context.colors.outlineVariant, width: 0.5),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.xs,
            vertical: AppSpacing.sm,
          ),
          child: Row(children: items),
        ),
      ),
    );
    // Solo iOS 26+ tiene Liquid Glass; se consulta una vez por arranque.
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      ref.watch(liquidGlassProvider);
    }
    if (!_barraNativa) return propia;

    // Posición del "+" dentro de la barra nativa (al medio). Sin él, ningún
    // índice llega a esta posición.
    final mitad = conSolicitar
        ? (appDestinations.length / 2).ceil()
        : appDestinations.length;
    final actual = navigationShell.currentIndex;
    // Alto fijo (49 pt de la barra + zona segura): al recrearla no salta.
    return SizedBox(
      height: 49 + MediaQuery.paddingOf(context).bottom,
      child: ThemeTransitionForeground(
        forma: (size) =>
            _pildoraLiquidGlass(size, MediaQuery.paddingOf(context).bottom),
        // Una sola instancia: el plugin (1.x, Material clásico) actualiza
        // claro/oscuro en vivo. Recrearla la devolvía a la primera pestaña.
        child: Stack(
          fit: StackFit.expand,
          children: [
            NativeGlassNavBar(
              tabs: [
                for (final (i, d) in appDestinations.indexed) ...[
                  if (i == mitad)
                    const NativeGlassNavBarItem(
                      label: 'Solicitar',
                      symbol: 'plus.circle.fill',
                    ),
                  NativeGlassNavBarItem(
                    label: d.label,
                    symbol: d.simbolo,
                    selectedSymbol: d.simboloSeleccionado,
                  ),
                ],
              ],
              currentIndex: actual < mitad ? actual : actual + 1,
              tintColor: context.colors.primary,
              onTap: (i) {
                // Durante el cambio de tema los toques están bloqueados: un
                // cambio de pestaña ahí lo emite UIKit solo, no el usuario.
                if (ThemeTransition.isRunning(context)) {
                  setState(() {});
                  return;
                }
                if (i == mitad) {
                  showSolicitarVacacionesSheet(context);
                  // El "+" no es una pestaña: se reconstruye para que la barra
                  // nativa vuelva a marcar la pestaña actual.
                  setState(() {});
                  return;
                }
                _irA(i < mitad ? i : i - 1);
              },
              // Sin respaldo: el soporte ya se comprobó arriba, y al recrearse
              // no debe asomar la barra de Android ni un instante.
            ),
            // El "+" lo dibuja iOS, siempre al centro: aquí solo se marca.
            if (conSolicitar)
              Positioned.fill(
                bottom: MediaQuery.paddingOf(context).bottom > 0 ? 19 : 8,
                child: const IgnorePointer(
                  child: Center(
                    child: AnclaTutorial(
                      objetivo: ObjetivoTutorial.solicitarVacaciones,
                      radio: 24,
                      child: SizedBox.square(dimension: 48),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  bool get _barraNativa =>
      defaultTargetPlatform == TargetPlatform.iOS &&
      ref.read(liquidGlassProvider).value == true;

  /// Lugar de una pestaña en la barra, en coordenadas de la pantalla.
  Rect? _ranuraDe(int pestana, {required bool conSolicitar}) {
    final caja = _barraKey.currentContext?.findRenderObject();
    if (caja is! RenderBox || !caja.hasSize) return null;
    final zonaSegura = MediaQuery.paddingOf(context).bottom;
    final barra = _barraNativa
        ? _pildoraLiquidGlass(caja.size, zonaSegura).outerRect
        : Rect.fromLTRB(
            AppSpacing.xs,
            0,
            caja.size.width - AppSpacing.xs,
            caja.size.height - zonaSegura,
          );
    final mitad = (appDestinations.length / 2).ceil();
    final ancho =
        barra.width / (appDestinations.length + (conSolicitar ? 1 : 0));
    final lugar = conSolicitar && pestana >= mitad ? pestana + 1 : pestana;
    return Rect.fromLTWH(
      barra.left + ancho * lugar,
      barra.top,
      ancho,
      barra.height,
    ).shift(caja.localToGlobal(Offset.zero));
  }

  /// Píldora flotante de la barra Liquid Glass (iOS 26) dentro de su caja de
  /// 49 pt + zona segura. Medida en iPhone: ~20 pt a los lados y ~19 pt sobre
  /// el borde inferior cuando hay indicador de inicio.
  static RRect _pildoraLiquidGlass(Size size, double zonaSegura) {
    const lados = 20.0;
    final abajo = zonaSegura > 0 ? 19.0 : 8.0;
    final rect = Rect.fromLTRB(
      lados,
      0,
      size.width - lados,
      size.height - abajo,
    );
    return RRect.fromRectAndRadius(rect, Radius.circular(rect.height / 2));
  }

  /// Espacio extra al final del contenido cuando la mascota está visible.
  static const double _espacioMascota = 56;

  final _barraKey = GlobalKey();
  double _altoBarra = 72;

  void _medirBarra() {
    final alto = _barraKey.currentContext?.size?.height;
    if (alto != null && alto != _altoBarra && mounted) {
      setState(() => _altoBarra = alto);
    }
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final AppDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected
        ? context.colors.primary
        : context.colors.onSurfaceVariant;
    // excludeSemantics oculta el toque del hijo: la acción se declara aquí
    // para que TalkBack y VoiceOver puedan activar la pestaña.
    return Semantics(
      selected: selected,
      label: destination.label,
      excludeSemantics: true,
      button: true,
      onTap: onTap,
      child: TapScale(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSpacing.xs),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                selected ? destination.selectedIcon : destination.icon,
                size: 22,
                color: color,
              ),
              const SizedBox(height: AppSpacing.xs),
              Text(
                destination.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.text.labelSmall?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Botón circular "+" para solicitar vacaciones desde cualquier pestaña.
class _AccionCentral extends StatelessWidget {
  const _AccionCentral();

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Expanded(
      child: Center(
        heightFactor: 1,
        child: TapScale(
          semanticLabel: 'Solicitar vacaciones',
          onTap: () => showSolicitarVacacionesSheet(context),
          child: AnclaTutorial(
            objetivo: ObjetivoTutorial.solicitarVacaciones,
            radio: 22,
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: colors.primary,
                shape: BoxShape.circle,
                boxShadow: const [
                  BoxShadow(
                    color: Color(0x1F000000),
                    blurRadius: 4,
                    offset: Offset(0, 1),
                  ),
                ],
              ),
              child: Icon(Icons.add_rounded, size: 24, color: colors.onPrimary),
            ),
          ),
        ),
      ),
    );
  }
}
