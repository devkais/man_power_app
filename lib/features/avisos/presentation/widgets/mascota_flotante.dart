import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/extensions/context_extensions.dart';
import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../../../../shared/domain/avisos/aviso.dart';
import '../../../../shared/domain/tutorial/objetivo_tutorial.dart';
import '../../../../shared/presentation/mascota/globo_mascota.dart';
import '../../../../shared/presentation/mascota/mascota_avatar.dart';
import '../../../../shared/presentation/tutorial/ancla_tutorial.dart';
import '../avisos_providers.dart';
import '../bandeja_sheet.dart';
import 'nube_dialogo.dart';

/// Mascota de KAIS flotando sobre la barra inferior.
///
/// Toque en la nube → abre ese aviso. Toque en la cara → bandeja. Habla una
/// vez por visita y una vez por evento; la nube dura [duracionNube] (con
/// navegación accesible se queda hasta que la persona actúe). Si la frase no
/// cabe completa, no habla: quedan el contador y la bandeja.
class MascotaFlotante extends ConsumerStatefulWidget {
  const MascotaFlotante({
    super.key,
    required this.semilla,
    required this.visible,
    this.derecha = AppSpacing.md,
    this.callada = false,
    this.gesto,
  });

  /// Tamaño de la cara (el botón mide [tamano] + borde, ≥ 48 de área táctil).
  static const double tamano = 52;
  static const Duration duracionNube = Duration(seconds: 5);

  final String semilla;

  /// `false` en Perfil, con teclado o si el usuario la apagó.
  final bool visible;

  /// Separación desde el borde derecho (para quedar sobre Perfil).
  final double derecha;

  /// Se ve, pero no dice los avisos: esperan a que vuelva a hablar.
  final bool callada;

  /// Lo pone el tutorial al señalarla.
  final GestoMascota? gesto;

  @override
  ConsumerState<MascotaFlotante> createState() => _MascotaFlotanteState();
}

class _MascotaFlotanteState extends ConsumerState<MascotaFlotante> {
  late final AppLifecycleListener _ciclo;
  DateTime? _ocultaDesde;
  Timer? _cierre;
  Timer? _reposo;

  /// Anima la cara mientras habla y un momento después (vuelta a reposo).
  bool _animada = false;

  @override
  void initState() {
    super.initState();
    _ciclo = AppLifecycleListener(
      onHide: () => _ocultaDesde = DateTime.now(),
      onShow: () {
        final desde = _ocultaDesde;
        _ocultaDesde = null;
        if (desde != null &&
            DateTime.now().difference(desde) >=
                NubeController.pausaNuevaVisita) {
          ref.read(nubeProvider.notifier).nuevaVisita();
          _intentarHablarLuego();
        }
      },
    );
    _intentarHablarLuego();
  }

  @override
  void didUpdateWidget(MascotaFlotante old) {
    super.didUpdateWidget(old);
    final habla = widget.visible && !widget.callada;
    if (habla && (!old.visible || old.callada)) _intentarHablarLuego();
    if (!widget.visible && old.visible) _callar();
  }

  @override
  void dispose() {
    _ciclo.dispose();
    _cierre?.cancel();
    _reposo?.cancel();
    super.dispose();
  }

  void _intentarHablarLuego() =>
      WidgetsBinding.instance.addPostFrameCallback((_) => _intentarHablar());

  void _intentarHablar() {
    if (!mounted || !widget.visible || widget.callada) return;
    final nube = ref.read(nubeProvider.notifier);
    if (ref.read(nubeProvider) != null) return;
    final aviso = nube.candidato();
    if (aviso == null || !_cabe(aviso.frase)) return;
    nube.hablar(aviso);
    _reposo?.cancel();
    setState(() => _animada = true);
    _cierre?.cancel();
    if (!MediaQuery.accessibleNavigationOf(context)) {
      _cierre = Timer(MascotaFlotante.duracionNube, _callar);
    }
  }

  void _callar() {
    _cierre?.cancel();
    if (!mounted) return;
    if (ref.read(nubeProvider) == null) return;
    ref.read(nubeProvider.notifier).callar();
    // La cara vuelve a reposo con su animación y luego se detiene.
    _reposo?.cancel();
    _reposo = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) setState(() => _animada = false);
    });
  }

  double _anchoNube(BuildContext context) =>
      math.min(MediaQuery.sizeOf(context).width * 0.78, 300);

  /// ¿La frase entra completa en la nube (máx. 2 líneas) con el texto actual?
  bool _cabe(String frase) {
    final pintor = TextPainter(
      text: TextSpan(text: frase, style: NubeDialogo.estilo(context)),
      maxLines: NubeDialogo.maxLineas,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: _anchoNube(context) - NubeDialogo.anchoFijo);
    final cabe = !pintor.didExceedMaxLines;
    pintor.dispose();
    return cabe;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(avisosProvider, (_, _) => _intentarHablarLuego());
    if (!widget.visible) return const SizedBox.shrink();

    final hablando = ref.watch(nubeProvider);
    final noLeidos = ref.watch(avisosNoLeidosProvider);
    final sinAnimacion = MediaQuery.disableAnimationsOf(context);

    final cara = Semantics(
      button: true,
      label: noLeidos == 0
          ? 'Asistente de KAIS, sin avisos nuevos'
          : 'Asistente de KAIS, $noLeidos '
                '${noLeidos == 1 ? 'aviso' : 'avisos'} sin leer',
      excludeSemantics: true,
      onTap: _abrirBandeja,
      child: TapScale(
        onTap: _abrirBandeja,
        child: AnimatedScale(
          scale: hablando != null ? 1.08 : 1,
          duration: sinAnimacion ? Duration.zero : AppMotion.surfaceEnter,
          curve: Curves.easeOutBack,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              // Solo la mascota, completa, flotando.
              MascotaAvatar(
                semilla: widget.semilla,
                size: MascotaFlotante.tamano + 6,
                tono: hablando?.tono,
                gesto: widget.gesto,
                animada: _animada || widget.gesto != null,
              ),
              if (noLeidos > 0)
                Positioned(
                  top: -2,
                  right: -2,
                  child: ContadorAvisos(valor: noLeidos),
                ),
            ],
          ),
        ),
      ),
    );

    return Padding(
      padding: EdgeInsets.only(right: widget.derecha),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          AnimatedSwitcher(
            duration: sinAnimacion ? Duration.zero : AppMotion.stageEnter,
            reverseDuration: sinAnimacion
                ? Duration.zero
                : AppMotion.surfaceExit,
            layoutBuilder: (actual, previos) => Stack(
              alignment: Alignment.bottomRight,
              children: [...previos, ?actual],
            ),
            transitionBuilder: GloboMascota.transicion(NubeDialogo.punta),
            child: hablando == null
                ? const SizedBox.shrink()
                : Padding(
                    key: ValueKey(hablando.id),
                    // La punta queda sobre el centro de la cara.
                    padding: const EdgeInsets.only(
                      right: (MascotaFlotante.tamano + 6) / 2 - 4,
                      bottom: AppSpacing.xs,
                    ),
                    child: NubeDialogo(
                      aviso: hablando,
                      ancho: _anchoNube(context),
                      conCerrar: MediaQuery.accessibleNavigationOf(context),
                      onTap: () => _abrir(hablando),
                      onCerrar: _callar,
                    ),
                  ),
          ),
          AnclaTutorial(
            objetivo: ObjetivoTutorial.mascotaFlotante,
            child: cara,
          ),
        ],
      ),
    );
  }

  void _abrirBandeja() {
    HapticFeedback.selectionClick();
    _callar();
    showBandejaAvisos(context);
  }

  void _abrir(Aviso aviso) {
    HapticFeedback.selectionClick();
    _callar();
    abrirAviso(context, aviso);
  }
}

/// Globo rojo con los avisos sin leer (mascota y campana).
class ContadorAvisos extends StatelessWidget {
  const ContadorAvisos({super.key, required this.valor});

  final int valor;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      constraints: const BoxConstraints(minWidth: 20),
      height: 20,
      padding: const EdgeInsets.symmetric(horizontal: 5),
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colors.error,
        borderRadius: AppRadius.fullAll,
        border: Border.all(color: colors.surface, width: 1.5),
      ),
      child: Text(
        valor > 9 ? '9+' : '$valor',
        style: context.text.labelSmall?.copyWith(
          color: colors.onError,
          fontWeight: FontWeight.w700,
          height: 1,
        ),
      ),
    );
  }
}
