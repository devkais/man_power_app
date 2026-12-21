/// API pública de `vacaciones`: modelos y reglas de `domain/` que otros módulos pueden usar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../domain/cambios_solicitudes.dart' show EventoSolicitud;
export '../domain/vacaciones.dart' show EstadoSolicitud;
