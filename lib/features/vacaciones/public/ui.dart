/// API pública de `vacaciones`: widgets y hojas reutilizables. Solo para Views: un ViewModel no los importa.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/detalle_solicitud_sheet.dart'
    show showDetalleSolicitudSheet;
export '../presentation/solicitar_vacaciones_sheet.dart'
    show showSolicitarVacacionesSheet;
export '../presentation/widgets/solicitud_tile.dart' show SolicitudResumen;
