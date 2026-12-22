import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_exception.dart';
import '../domain/politica_sesion.dart';
import '../domain/registro_equipo.dart';
import 'auth_providers.dart';
import 'auth_view_model.dart';
import 'login_state.dart';

/// Flujo del login: prepara el celular, autentica y traduce cada respuesta a
/// un [LoginState]. La contraseña llega como argumento y no se conserva.
class LoginViewModel extends Notifier<LoginState> {
  /// Número del último intento: uno cancelado ya no publica ni autentica.
  int _intento = 0;

  @override
  LoginState build() => const LoginInicial();

  /// Cada llamada es un intento pedido por la persona: no hay reintentos ni
  /// sondeo automáticos. Una segunda llamada con otra en curso se ignora.
  Future<void> entrar(String username, String password) async {
    if (state.ocupado) return;
    final desdePendiente = state.desdePendiente;
    final usuario = username.trim();
    if (usuario.isEmpty || password.isEmpty) {
      state = const CredencialesInvalidas('Ingresa tu usuario y contraseña.');
      return;
    }
    // Límites del contrato.
    if (usuario.length > 50 || password.length > 255) {
      state = const CredencialesInvalidas(
        'El usuario o la contraseña son demasiado largos.',
      );
      return;
    }

    final intento = ++_intento;
    bool vigente() => ref.mounted && intento == _intento;
    ref.read(motivoCierreSesionProvider.notifier).olvidar();
    final auth = ref.read(authViewModelProvider.notifier);
    final equipos = ref.read(equipoRepositoryProvider);
    state = PreparandoEquipo(desdePendiente: desdePendiente);
    LoginState resultado;
    try {
      final equipo = await equipos.obtenerRegistro();
      if (!vigente()) return;
      state = Autenticando(desdePendiente: desdePendiente);
      await auth.signIn(usuario, password, equipo: equipo);
      resultado = const LoginCompletado();
    } on ErrorRegistroEquipo catch (e) {
      resultado = ErrorDeEquipo(e.message, desdePendiente: desdePendiente);
    } on ApiException catch (e) {
      resultado = _deRespuesta(e, desdePendiente);
    } on SessionChangedException {
      resultado = const LoginInicial();
    } on AppException catch (e) {
      resultado = ErrorDeConexion(e.message, desdePendiente: desdePendiente);
    } on Object {
      resultado = ErrorDeConexion(
        'No se pudo iniciar sesión. Inténtalo de nuevo.',
        desdePendiente: desdePendiente,
      );
    }
    // Al entrar, el router desmonta el login y este estado se descarta.
    if (vigente()) state = resultado;
  }

  /// "Cambiar de usuario": vuelve al formulario limpio y cancela el intento
  /// en curso (una respuesta tardía no autentica al usuario anterior).
  void reiniciar() {
    if (state.ocupado) {
      _intento++;
      ref.read(authViewModelProvider.notifier).cancelarIngreso();
    }
    state = const LoginInicial();
  }

  static const _camposVisibles = {'username', 'password'};

  LoginState _deRespuesta(ApiException e, bool desdePendiente) {
    if (e.code == PoliticaSesion.equipoBloqueado) {
      return const EquipoBloqueado();
    }
    return switch (e.statusCode) {
      403 when e.code == 'EQUIPO_PENDIENTE' => const EquipoPendiente(),
      // Un dato del celular rechazado no lo puede corregir la persona.
      400 when e.fieldErrors.keys.any((c) => !_camposVisibles.contains(c)) =>
        ErrorDeEquipo(
          'El servidor no aceptó los datos de este celular. Actualiza la app '
          'y, si continúa, comunícate con Recursos Humanos.',
          desdePendiente: desdePendiente,
        ),
      400 || 401 => CredencialesInvalidas(e.message),
      429 => DemasiadosIntentos(
        // Sin `Retry-After` se dice la espera del contrato para el login.
        e.retryAfter == null
            ? 'Demasiados intentos. Espera 5 minutos y vuelve a intentarlo.'
            : e.message,
        espera: e.retryAfter,
        desdePendiente: desdePendiente,
      ),
      _ => ErrorDeConexion(e.message, desdePendiente: desdePendiente),
    };
  }
}

/// Se descarta al salir de la pantalla de login.
final loginViewModelProvider =
    NotifierProvider.autoDispose<LoginViewModel, LoginState>(
      LoginViewModel.new,
    );
