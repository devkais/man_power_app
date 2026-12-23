/// API pública de `auth`: pantallas que arma el router. Solo para Views: un ViewModel no las importa.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/activar_acceso_sheet.dart' show showActivarAccesoSheet;
export '../presentation/desbloqueo_page.dart' show DesbloqueoPage;
export '../presentation/login_page.dart' show LoginPage;
export '../presentation/widgets/aviso_sin_empleado.dart' show AvisoSinEmpleado;
export '../presentation/widgets/fila_acceso_biometrico.dart'
    show FilaAccesoBiometrico;
export '../presentation/splash_page.dart' show SplashPage;
