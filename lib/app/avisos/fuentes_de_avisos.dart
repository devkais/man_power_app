import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart';

import '../../features/actualizacion/presentation/actualizacion_view_model.dart';
import '../../features/auth/presentation/auth_view_model.dart';
import '../../features/avisos/presentation/avisos_providers.dart';
import '../../features/avisos/presentation/widgets/ejecutar_accion_aviso.dart';
import '../../features/vacaciones/public/providers.dart';
import 'avisos_demo.dart';
import 'ejecutar_accion_aviso.dart';

/// Fuentes de avisos de la app. Agregar una función que avisa algo es
/// agregar su provider aquí (una línea).
List<FuenteAvisos> get fuentesDeAvisos => [
  avisosVacacionesProvider,
  avisosActualizacionProvider,
  if (avisosDemoActivos) avisosDemoProvider,
];

/// Conecta la bandeja con las funciones de la app (ver `appOverrides`).
List<Override> avisosOverrides() => [
  fuentesDeAvisosProvider.overrideWithValue(fuentesDeAvisos),
  cuentaAvisosProvider.overrideWith(
    (ref) => ref.watch(authViewModelProvider.select((s) => s.value?.id)),
  ),
  ejecutarAccionAvisoProvider.overrideWithValue(ejecutarAccionAviso),
];
