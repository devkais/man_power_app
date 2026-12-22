/// API pública de `asistencias`: providers y ViewModels que otros módulos pueden leer o refrescar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/asistencias_providers.dart'
    show
        jornadaEnVivoProvider,
        jornadaHoyProvider,
        periodoRecienteProvider,
        refrescarAsistenciasProvider,
        registrosHoyProvider,
        registrosPeriodoProvider,
        reporteAsistenciasProvider,
        tramosReferenciaProvider;
