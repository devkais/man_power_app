/// API pública de `auth`: pantallas que arma el router. Solo para Views: un ViewModel no las importa.
/// Los demás módulos importan solo desde `public/` (README → 5.1);
/// para exponer algo nuevo, agrégalo a `show`.
library;

export '../presentation/login_page.dart' show LoginPage;
export '../presentation/widgets/aviso_sin_empleado.dart' show AvisoSinEmpleado;
export '../presentation/splash_page.dart' show SplashPage;
