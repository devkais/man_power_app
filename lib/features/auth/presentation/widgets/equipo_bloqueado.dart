import 'package:flutter/material.dart';

import '../../../../core/extensions/context_extensions.dart';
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
    ilustracion: Icon(
      Icons.phonelink_erase_rounded,
      size: 48,
      color: context.colors.primary,
    ),
    titulo: 'Celular bloqueado',
    texto: mensaje,
    acciones: [
      PrimaryButton(label: 'Cambiar cuenta', onPressed: onCambiarUsuario),
    ],
  );
}
