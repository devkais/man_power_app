import '../../../core/errors/app_exception.dart';
import 'registro_equipo.dart';
import 'usuario.dart';

/// Resultado del login y del refresh: token de acceso y usuario de la sesión.
typedef SesionIniciada = ({String accessToken, Usuario usuario});

/// Un 200 que no tiene la forma del contrato (o no es JSON).
class RespuestaInvalidaException extends AppException {
  const RespuestaInvalidaException()
    : super(
        'El servidor respondió de forma inesperada. Inténtalo de nuevo en '
        'unos minutos.',
      );
}

abstract interface class AuthRepository {
  /// `POST /auth/login` con los datos del celular.
  Future<SesionIniciada> signIn({
    required String username,
    required String password,
    required RegistroEquipo equipo,
  });

  /// `POST /auth/refresh` con [accessToken]: token nuevo y usuario vigente.
  /// Es una petición pública: no espera la renovación en curso (es ella) ni
  /// pasa por la política de sesión; quien la llama trata sus errores.
  Future<SesionIniciada> renovar(String accessToken);

  /// `GET /auth/me`: identidad y permisos vigentes.
  Future<Usuario> me();

  /// `POST /auth/logout` con el token de la sesión que se cierra. Se envía
  /// después de cerrar la sesión local, así que no espera renovaciones ni
  /// pasa por la política de sesión.
  Future<void> signOut(String accessToken);
}
