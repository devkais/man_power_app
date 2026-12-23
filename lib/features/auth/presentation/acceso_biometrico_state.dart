import 'package:flutter/foundation.dart';

/// Acceso con huella o rostro. Solo dice si la app está abierta en este
/// celular: quién está dentro lo decide `AuthViewModel`. Nunca se guarda.
@immutable
sealed class AccesoBiometricoState {
  const AccesoBiometricoState();

  bool get activo => this is! AccesoDesactivado;

  /// Hay que desbloquear antes de ver algo.
  bool get bloquea =>
      this is AccesoBloqueado ||
      this is AccesoVerificando ||
      this is AccesoConError;
}

final class AccesoDesactivado extends AccesoBiometricoState {
  const AccesoDesactivado();
}

final class AccesoDesbloqueado extends AccesoBiometricoState {
  const AccesoDesbloqueado({this.oculto = false});

  /// La app no está en primer plano: se tapa, sin pedir nada, para que el
  /// contenido no quede en las apps recientes.
  final bool oculto;
}

final class AccesoBloqueado extends AccesoBiometricoState {
  const AccesoBloqueado({this.comprobando = false});

  /// Recién abierta: aún no se sabe si hay una sesión que desbloquear.
  final bool comprobando;
}

/// El diálogo del sistema está abierto para desbloquear.
final class AccesoVerificando extends AccesoBiometricoState {
  const AccesoVerificando();
}

final class AccesoConError extends AccesoBiometricoState {
  const AccesoConError(this.mensaje);
  final String mensaje;
}

/// Qué cubre la app entera (`app/acceso/cubierta_acceso.dart`).
enum CoberturaAcceso {
  ninguna,

  /// Solo el logo.
  privacidad,

  /// La pantalla de desbloqueo.
  bloqueo,
}

/// Desenlace de activar o desactivar. Sin [hecho] ni [aviso]: se canceló.
@immutable
class CambioAcceso {
  const CambioAcceso.realizado() : hecho = true, aviso = null;
  const CambioAcceso.sinCambios([this.aviso]) : hecho = false;

  final bool hecho;
  final String? aviso;
}
