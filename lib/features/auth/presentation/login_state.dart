import 'package:flutter/foundation.dart';

/// Estado del formulario de login. No guarda la contraseña (ni el usuario):
/// viven en los controladores de texto de la View. La sesión autenticada es
/// asunto de `AuthViewModel`.
@immutable
sealed class LoginState {
  const LoginState({this.desdePendiente = false});

  /// El intento salió de la pantalla "Celular pendiente": sus pasos y
  /// errores se muestran allí, sin volver al formulario.
  final bool desdePendiente;

  /// Hay un intento en curso (no se acepta otro).
  bool get ocupado => false;

  /// Texto para la persona, si el estado tiene algo que explicar.
  String? get mensaje => null;
}

final class LoginInicial extends LoginState {
  const LoginInicial();
}

/// Obteniendo la identidad del celular (y, en iOS, la atestación).
final class PreparandoEquipo extends LoginState {
  const PreparandoEquipo({super.desdePendiente});

  @override
  bool get ocupado => true;
}

final class Autenticando extends LoginState {
  const Autenticando({super.desdePendiente});

  @override
  bool get ocupado => true;
}

/// 403 `EQUIPO_PENDIENTE`: solo se reintenta a mano.
final class EquipoPendiente extends LoginState {
  const EquipoPendiente({this.reintentado = false})
    : super(desdePendiente: true);

  /// La persona reintentó y RRHH aún no lo aprueba: sin decirlo, parecería que
  /// el botón no hizo nada.
  final bool reintentado;

  @override
  String? get mensaje =>
      reintentado ? 'Tu celular sigue pendiente de aprobación.' : null;
}

/// 403 `EQUIPO_BLOQUEADO`.
final class EquipoBloqueado extends LoginState {
  const EquipoBloqueado();

  @override
  String get mensaje => 'Este celular ya no está habilitado. Contacta a RRHH.';
}

/// Credenciales rechazadas (401) o datos que el servidor no admite.
final class CredencialesInvalidas extends LoginState {
  const CredencialesInvalidas(this.mensaje);

  @override
  final String mensaje;
}

/// 429 del login.
final class DemasiadosIntentos extends LoginState {
  const DemasiadosIntentos(this.mensaje, {this.espera, super.desdePendiente});

  @override
  final String mensaje;

  /// `Retry-After`, si el servidor lo envió (ya incluido en [mensaje]).
  final Duration? espera;
}

/// Sin red, 5xx o una respuesta que no se pudo usar.
final class ErrorDeConexion extends LoginState {
  const ErrorDeConexion(this.mensaje, {super.desdePendiente});

  @override
  final String mensaje;
}

/// No se pudo preparar la identidad del celular.
final class ErrorDeEquipo extends LoginState {
  const ErrorDeEquipo(this.mensaje, {super.desdePendiente});

  @override
  final String mensaje;
}

final class LoginCompletado extends LoginState {
  const LoginCompletado();
}
