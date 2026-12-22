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
    titulo: 'Celular pendiente',
    texto: 'Espera la aprobación de RRHH.',
    textoAccesible:
        'Espera la aprobación de Recursos Humanos. Cuando te avisen, '
        'reintenta el acceso.',
    error: error,
    acciones: [
      PrimaryButton(
        label: 'Reintentar acceso',
        loading: cargando,
        onPressed: onReintentar,
      ),
      TextButton(
        onPressed: onCambiarUsuario,
        child: const Text('Cambiar cuenta'),
      ),
    ],
  );
}
