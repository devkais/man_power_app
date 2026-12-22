import 'package:flutter_riverpod/misc.dart';

import '../../core/network/network_providers.dart';
import '../../features/auth/public/providers.dart';

/// Conecta la política de errores de sesión de Auth con el cliente de red.
/// `core/network` solo conoce el gancho `authErrorHandlerProvider`; las reglas
/// (qué error cierra la sesión y por qué) viven en `auth/domain/`.
List<Override> politicaDeSesionOverrides() => [
  authErrorHandlerProvider.overrideWith(
    (ref) => ref.watch(manejadorErroresSesionProvider),
  ),
];
