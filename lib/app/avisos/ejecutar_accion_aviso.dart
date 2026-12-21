import 'package:flutter/material.dart';

import '../../features/actualizacion/presentation/actualizar_sheet.dart';
import '../../features/vacaciones/public/ui.dart';
import '../../shared/domain/avisos/aviso.dart';

/// Resuelve la acción de un aviso. El `switch` es exhaustivo: una acción
/// nueva no compila hasta conectarla aquí.
void ejecutarAccionAviso(BuildContext context, AccionAviso accion) {
  switch (accion) {
    case AbrirSolicitud(:final solicitudId):
      showDetalleSolicitudSheet(context, solicitudId);
    case VerActualizacion():
      showActualizarSheet(context);
  }
}
