/// API pública de `vacaciones`: providers y ViewModels que otros módulos pueden leer o refrescar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/cambios_sin_guardar_providers.dart'
    show cambiosSinGuardarProvider;
export '../presentation/cambios_vacaciones_providers.dart'
    show
        avisosVacacionesProvider,
        cambiosVacacionesProvider,
        esAvisoDeVacaciones;
export '../presentation/vacaciones_providers.dart' show departamentoProvider;
export '../presentation/vacaciones_view_model.dart'
    show vacacionesViewModelProvider;
