/// Lo que la pantalla de login explica de la sesión anterior: por qué terminó
/// sin que la persona lo pidiera, o que no quedó bien cerrada.
enum MotivoCierreSesion {
  /// El token ya no es válido (401 de una petición autenticada).
  sesionVencida,

  /// RRHH bloqueó este celular (401 `EQUIPO_BLOQUEADO`).
  equipoBloqueado,

  /// La operación exige un celular aprobado: hay que volver a iniciar sesión
  /// con la identidad del celular (403 `EQUIPO_REQUERIDO`).
  equipoRequerido,

  /// La sesión pertenece a otro celular (409 `EQUIPO_NO_COINCIDE`).
  equipoNoCoincide,

  /// La persona salió, pero el celular no dejó borrar ni bloquear su sesión:
  /// podría volver al reabrir la app.
  sesionSinBorrar;

  /// Texto para mostrar a la persona.
  String get mensaje => switch (this) {
    sesionVencida => 'Tu sesión terminó. Vuelve a entrar.',
    equipoBloqueado => 'Este celular ya no está habilitado. Contacta a RRHH.',
    equipoRequerido => 'Necesitas un celular aprobado. Vuelve a entrar.',
    equipoNoCoincide => 'Tu sesión es de otro celular. Vuelve a entrar.',
    sesionSinBorrar =>
      'Tu sesión podría seguir guardada en este celular. Entra y ciérrala '
          'otra vez.',
  };
}

/// Decisión de la política ante un error de una petición autenticada.
/// `null` = no afecta a la sesión: el módulo que hizo la petición lo trata.
typedef DecisionSesion = MotivoCierreSesion?;

/// Política de errores de sesión (README §9). Dominio puro: recibe el estado
/// HTTP y el `code` del contrato, no conoce el cliente de red.
///
/// Solo los códigos documentados finalizan la sesión; no hay comodín
/// `EQUIPO_*`. Cualquier otro (403 de permiso insuficiente,
/// `EMPLEADO_NO_VINCULADO`, `FIRMA_INVALIDA`, `MARCACION_DESHABILITADA`, 409 de
/// vacaciones, 429, 5xx, códigos futuros) conserva la sesión y su información
/// original para el módulo correspondiente.
///
/// Se aplica únicamente a peticiones autenticadas cuyo token sigue vigente (el
/// cliente ya descarta los errores tardíos); el login y el refresh no pasan
/// por aquí.
abstract final class PoliticaSesion {
  static const equipoBloqueado = 'EQUIPO_BLOQUEADO';
  static const equipoRequerido = 'EQUIPO_REQUERIDO';
  static const equipoNoCoincide = 'EQUIPO_NO_COINCIDE';

  static DecisionSesion evaluar({required int statusCode, String? code}) {
    switch (statusCode) {
      case 401:
        return code == equipoBloqueado
            ? MotivoCierreSesion.equipoBloqueado
            : MotivoCierreSesion.sesionVencida;
      case 403:
        return code == equipoRequerido
            ? MotivoCierreSesion.equipoRequerido
            : null;
      case 409:
        return code == equipoNoCoincide
            ? MotivoCierreSesion.equipoNoCoincide
            : null;
    }
    return null;
  }
}
