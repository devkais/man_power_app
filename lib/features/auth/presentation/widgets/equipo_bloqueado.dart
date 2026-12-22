import 'package:flutter/material.dart';

import '../../../../core/widgets/widgets.dart';
import 'aviso_equipo.dart';

/// RRHH bloqueó este celular.
class EquipoBloqueadoView extends StatelessWidget {
  const EquipoBloqueadoView({
    super.key,
    required this.mensaje,
    required this.onCambiarUsuario,
  });

  final String mensaje;
  final VoidCallback onCambiarUsuario;

  @override
  Widget build(BuildContext context) => AvisoEquipo(
    icono: Icons.phonelink_erase_rounded,
    titulo: 'Celular no habilitado',
    texto: mensaje,
    acciones: [
      PrimaryButton(label: 'Cambiar de usuario', onPressed: onCambiarUsuario),
    ],
  );
}
