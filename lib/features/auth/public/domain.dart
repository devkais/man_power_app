/// API pública de `auth`: modelos y reglas de `domain/` que otros módulos pueden usar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../domain/politica_sesion.dart' show MotivoCierreSesion;
export '../domain/usuario.dart' show PermisoVacaciones, RolUsuario, Usuario;
