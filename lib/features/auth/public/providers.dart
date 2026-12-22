/// API pública de `auth`: providers y ViewModels que otros módulos pueden leer o refrescar.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
///
/// Siguen siendo privados: el token y su almacenamiento, la contraseña, el
/// repositorio concreto y el estado del formulario de login.
library;

export '../presentation/auth_providers.dart'
    show
        esperarRenovacionProvider,
        manejadorErroresSesionProvider,
        motivoCierreSesionProvider;
export '../presentation/auth_view_model.dart'
    show AuthViewModel, authViewModelProvider, usuarioActualProvider;
export '../presentation/renovacion_sesion_sync.dart'
    show renovacionSesionSyncProvider;
