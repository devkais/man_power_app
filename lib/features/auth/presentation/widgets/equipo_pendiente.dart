import 'package:flutter/material.dart';

import '../../../../core/theme/tokens/app_spacing.dart';
import '../../../../core/widgets/widgets.dart';
import '../login_state.dart';
import 'aviso_equipo.dart';
import 'reloj_arena.dart';

/// El celular espera la aprobación de RRHH. El reintento es solo manual: el
/// contrato limita los intentos de login.
class EquipoPendienteView extends StatelessWidget {
  const EquipoPendienteView({
    super.key,
    required this.estado,
    required this.onReintentar,
    required this.onCambiarUsuario,
  });

  final LoginState estado;
  final VoidCallback onReintentar;

  /// También durante un intento: lo cancela.
  final VoidCallback onCambiarUsuario;

  @override
  Widget build(BuildContext context) {
    final mensaje = estado.mensaje;
    return AvisoEquipo(
      ilustracion: const RelojArena(),
      titulo: 'Celular pendiente',
      texto: 'Espera la aprobación de RRHH.',
      textoAccesible:
          'Espera la aprobación de Recursos Humanos. Cuando te avisen, '
          'reintenta el acceso.',
      aviso: Padding(
        padding: EdgeInsets.only(bottom: mensaje == null ? 0 : AppSpacing.lg),
        child: FeedbackBanner(
          message: mensaje,
          // Seguir pendiente no es un fallo.
          type: estado is EquipoPendiente
              ? FeedbackType.warning
              : FeedbackType.error,
          icon: estado is ErrorDeConexion ? Icons.cloud_off_rounded : null,
        ),
      ),
      acciones: [
        PrimaryButton(
          label: estado.ocupado ? 'Verificando…' : 'Reintentar acceso',
          icon: Icons.sync_rounded,
          spinIcon: true,
          loading: estado.ocupado,
          onPressed: onReintentar,
        ),
        const SizedBox(height: AppSpacing.xs),
        TextButton(
          onPressed: onCambiarUsuario,
          child: const Text('Cambiar cuenta'),
        ),
      ],
    );
  }
}
