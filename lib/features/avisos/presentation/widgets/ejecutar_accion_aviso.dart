import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../shared/domain/avisos/aviso.dart';

/// Resuelve la acción de un aviso (abrir una hoja, navegar…). Necesita un
/// `BuildContext`, así que vive con las vistas y no con el estado de los
/// avisos (`avisos_providers.dart`).
typedef EjecutarAccionAviso = void Function(
  BuildContext context,
  AccionAviso accion,
);

/// Acción de un aviso, inyectada por `app/avisos` (ver `avisosOverrides`).
final ejecutarAccionAvisoProvider = Provider<EjecutarAccionAviso>(
  (ref) => (_, _) {},
);
