import 'package:flutter/material.dart';

import '../../../../core/widgets/widgets.dart';
import 'aviso_equipo.dart';

/// El celular espera la aprobación de RRHH. El reintento es solo manual: el
/// contrato limita los intentos de login.
class EquipoPendienteView extends StatelessWidget {
  const EquipoPendienteView({
    super.key,
    required this.onReintentar,
    required this.onCambiarUsuario,
    this.cargando = false,
    this.error,
  });

  final VoidCallback onReintentar;

  /// También durante un intento: lo cancela.
  final VoidCallback onCambiarUsuario;
  final bool cargando;

  /// Fallo del último reintento.
  final String? error;

  @override
  Widget build(BuildContext context) => AvisoEquipo(
    icono: Icons.hourglass_top_rounded,
    titulo: 'Tu celular está pendiente',
    texto:
        'Recursos Humanos debe aprobar este dispositivo para que puedas '
        'acceder a la aplicación. Vuelve a entrar cuando te avisen.',
    error: error,
    acciones: [
      PrimaryButton(
        label: 'Ya me aprobaron, entrar',
        loading: cargando,
        onPressed: onReintentar,
      ),
      TextButton(
        onPressed: onCambiarUsuario,
        child: const Text('Cambiar de usuario'),
      ),
    ],
  );
}
