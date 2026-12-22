import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_client.dart';
import '../../../core/network/network_providers.dart';
import '../domain/politica_sesion.dart';

/// Lo que hay que explicar de la sesión anterior; `null` si nada (p. ej. la
/// persona cerró sesión y se borró bien). La pantalla de login lo muestra
/// y el siguiente inicio de sesión lo borra.
class MotivoCierreSesionNotifier extends Notifier<MotivoCierreSesion?> {
  @override
  MotivoCierreSesion? build() => null;

  void registrar(MotivoCierreSesion motivo) => state = motivo;

  void olvidar() => state = null;
}

final motivoCierreSesionProvider =
    NotifierProvider<MotivoCierreSesionNotifier, MotivoCierreSesion?>(
      MotivoCierreSesionNotifier.new,
    );

/// Aplica [PoliticaSesion] a los errores de peticiones autenticadas: si la
/// política manda finalizar, guarda el motivo y expira la sesión del token
/// usado (un error tardío de un token ya sustituido no llega hasta aquí).
/// `app/` lo conecta a `authErrorHandlerProvider` para que `core/` no conozca
/// las reglas de Auth.
final manejadorErroresSesionProvider = Provider<AuthErrorHandler>(
  (ref) => (error, {tokenUsado}) {
    if (tokenUsado == null) return;
    final motivo = PoliticaSesion.evaluar(
      statusCode: error.statusCode,
      code: error.code,
    );
    if (motivo == null) return;
    ref.read(motivoCierreSesionProvider.notifier).registrar(motivo);
    unawaited(ref.read(sessionTokenProvider.notifier).expirar(tokenUsado));
  },
);

/// La espera de la renovación de la sesión en curso, o `null` si no hay
/// ninguna (así quien envía no cede el turno). Al terminar, el token, el
/// usuario y los permisos ya son los vigentes. Nunca lanza: quien espera
/// comprueba después si la sesión sigue siendo la misma. La usan los envíos que
/// validan permisos antes de llamar al servidor.
final esperarRenovacionProvider = Provider<Future<void>? Function()>(
  (ref) =>
      () => ref
          .read(sessionTokenProvider.notifier)
          .renovacionEnCurso
          // La política de sesión ya decidió.
          ?.catchError((Object _) {}),
);
