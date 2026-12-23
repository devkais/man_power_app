import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/tokens/app_spacing.dart';
import '../../../core/widgets/widgets.dart';
import '../../../shared/presentation/mascota/mascota_avatar.dart';
import '../domain/acceso_biometrico.dart';
import 'acceso_biometrico_state.dart';
import 'acceso_biometrico_view_model.dart';
import 'auth_view_model.dart';
import 'widgets/aviso_equipo.dart';
import 'widgets/marco_acceso.dart';
import 'widgets/textos_acceso.dart';

/// Lo que se perdería al entrar con la contraseña, que abre otra sesión:
/// cambios sin guardar y el rastro de una marca enviada sin respuesta.
typedef TrabajoPendiente = ({bool cambios, bool marca});

/// Desbloqueo con huella o rostro. La dibuja `app/` **encima** del navegador,
/// no es una ruta: aquí no hay `Navigator` para abrir hojas ni diálogos.
class DesbloqueoPage extends ConsumerStatefulWidget {
  const DesbloqueoPage({super.key, required this.pendiente});

  /// Se consulta al elegir «Usar contraseña», para avisar antes.
  final TrabajoPendiente Function() pendiente;

  @override
  ConsumerState<DesbloqueoPage> createState() => _DesbloqueoPageState();
}

class _DesbloqueoPageState extends ConsumerState<DesbloqueoPage>
    with WidgetsBindingObserver {
  /// Lo que se avisa antes de continuar con la contraseña.
  String? _pendiente;

  AccesoBiometricoViewModel get _vm =>
      ref.read(accesoBiometricoProvider.notifier);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _abrirDialogo();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _abrirDialogo();
  }

  /// Con la pantalla ya pintada y la app en primer plano: antes, el sistema
  /// cancelaría el diálogo.
  void _abrirDialogo() => WidgetsBinding.instance.addPostFrameCallback((_) {
    final ciclo = WidgetsBinding.instance.lifecycleState;
    if (!mounted || !(ciclo == null || ciclo == AppLifecycleState.resumed)) {
      return;
    }
    _vm.desbloquearAlAbrir();
  });

  void _pedirContrasena() {
    final aviso = switch (widget.pendiente()) {
      (cambios: true, marca: true) =>
        'Se perderán los cambios sin guardar. Tu marca sigue por confirmar. '
            'Revísala en Asistencias al entrar.',
      (cambios: true, marca: false) => 'Se perderán los cambios sin guardar.',
      (cambios: false, marca: true) =>
        'Tienes una marca por confirmar. Revísala en Asistencias al entrar.',
      _ => null,
    };
    if (aviso == null) return _usarContrasena();
    setState(() => _pendiente = aviso);
  }

  void _usarContrasena() =>
      ref.read(authViewModelProvider.notifier).usarContrasena();

  @override
  Widget build(BuildContext context) {
    final estado = ref.watch(accesoBiometricoProvider);
    final tipo = ref.watch(tipoBiometriaProvider).value ?? TipoBiometria.otra;
    final verificando = estado is AccesoVerificando;
    final error = estado is AccesoConError ? estado.mensaje : null;
    final avisando = _pendiente != null;
    final mensaje = _pendiente ?? error;
    return MarcoAcceso(
      encabezado: const AppLogo.header(),
      contenido: [
        AvisoEquipo(
          ilustracion: MascotaAvatar(
            semilla: semillaMascota(_vm.usuarioAsociado ?? 0),
            size: 112,
            animada: true,
          ),
          titulo: 'KAIS',
          texto: 'Bienestar Laboral',
          aviso: Padding(
            padding: EdgeInsets.only(
              bottom: mensaje == null ? 0 : AppSpacing.lg,
            ),
            child: FeedbackBanner(
              message: mensaje,
              type: avisando ? FeedbackType.warning : FeedbackType.error,
            ),
          ),
          acciones: [
            if (avisando) ...[
              PrimaryButton(label: 'Continuar', onPressed: _usarContrasena),
              const SizedBox(height: AppSpacing.xs),
              TextButton(
                onPressed: () => setState(() => _pendiente = null),
                child: const Text('Volver'),
              ),
            ] else ...[
              PrimaryButton(
                label: tipo.entrar,
                loading: verificando,
                onPressed: _vm.desbloquear,
              ),
              const SizedBox(height: AppSpacing.xs),
              TextButton(
                onPressed: verificando ? null : _pedirContrasena,
                child: const Text('Usar contraseña'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}
