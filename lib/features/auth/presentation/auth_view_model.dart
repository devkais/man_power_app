import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_info.dart';
import '../../../core/errors/app_exception.dart';
import '../../../core/network/api_exception.dart';
import '../../../core/network/network_providers.dart';
import '../../../core/notifications/programador_recordatorios.dart';
import '../../../core/platform/device_providers.dart';
import '../data/api_auth_repository.dart';
import '../data/local_equipo_repository.dart';
import '../domain/auth_repository.dart';
import '../domain/politica_sesion.dart';
import '../domain/registro_equipo.dart';
import '../domain/usuario.dart';
import 'acceso_biometrico_view_model.dart';
import 'auth_providers.dart';

final authRepositoryProvider = Provider<AuthRepository>(
  (ref) => ApiAuthRepository(ref.watch(apiClientProvider)),
);

/// Datos del celular que acompañan al login.
final equipoRepositoryProvider = Provider<EquipoRepository>(
  (ref) => LocalEquipoRepository(
    storage: ref.watch(installationStorageProvider),
    channel: ref.watch(deviceChannelProvider),
    integrity: ref.watch(deviceIntegrityProvider),
    platform: defaultTargetPlatform,
    appVersion: ref.watch(appInfoProvider).version,
  ),
);

/// Sesión actual: `null` si no hay usuario autenticado. Al arrancar intenta
/// restaurar la sesión con el token guardado (`GET /auth/me`). Si no puede
/// comprobarla (sin conexión, 5xx), el estado queda en error, el token
/// guardado se conserva y el splash ofrece reintentar ([omitirRestauracion]
/// lleva al login).
///
/// Con el acceso biométrico activo solo se comprueba si hay un token guardado:
/// la sesión no se establece ni se usa la red hasta que
/// [AccesoBiometricoViewModel] lo autoriza.
///
/// El token, su identidad lógica y su almacenamiento los administra
/// [SessionTokenController]; aquí solo se decide el flujo y se publica el
/// usuario. Cada operación comprueba, tras cada espera, que no haya empezado
/// otra (un login o una restauración tardíos no reviven una sesión cerrada).
class AuthViewModel extends AsyncNotifier<Usuario?> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);
  SessionTokenController get _sesion => ref.read(sessionTokenProvider.notifier);
  AccesoBiometricoViewModel get _acceso =>
      ref.read(accesoBiometricoProvider.notifier);

  /// Número de la última operación de entrada o salida iniciada.
  int _operacion = 0;

  /// La sesión vigente salió del token guardado y aún no se renovó.
  bool _porRenovar = false;

  @override
  Future<Usuario?> build() async {
    // Si la sesión termina (401, bloqueo del equipo…), se cierra la sesión
    // local y se cancelan sus recordatorios.
    ref.listen(sessionTokenProvider, (anterior, actual) {
      if (anterior != null && actual == null && state.value != null) {
        state = const AsyncData(null);
        unawaited(_cancelarRecordatorios());
      }
    });

    final operacion = ++_operacion;
    if (await _acceso.esDeOtraInstalacion()) {
      // Antes de que un login prepare la identidad nueva: después ya no se
      // sabría que el token es de la instalación anterior.
      _acceso.alCerrarSesion();
      unawaited(_cancelarRecordatorios());
      if (await _cerrarLocal() && ref.mounted) await _acceso.olvidar();
      return null;
    }
    if (operacion != _operacion) return null;
    if (!await _acceso.autorizarRestauracion()) return null;
    if (operacion != _operacion) return null;
    final token = await _sesion.restaurar();
    if (token == null || operacion != _operacion) return null;
    try {
      final usuario = await _repo.me();
      if (operacion != _operacion || ref.read(sessionTokenProvider) != token) {
        return null;
      }
      _porRenovar = true;
      _acceso.alRestaurar(usuario.id);
      return usuario;
    } on SessionChangedException {
      return null;
    } on Object {
      // 401/bloqueo: la política de sesión ya finalizó la sesión (el login
      // muestra el motivo).
      if (operacion != _operacion) return null;
      if (ref.read(sessionTokenProvider) != token) {
        // Los de la ejecución anterior siguen programados en el teléfono.
        unawaited(_cancelarRecordatorios());
        return null;
      }
      // Sin conexión, 5xx o respuesta inesperada: la sesión no se pierde. Se
      // suspende solo en memoria (el token guardado se conserva para el
      // reintento) y el error llega al splash.
      _sesion.suspender();
      rethrow;
    }
  }

  /// Los recordatorios de jornada son de la cuenta: terminan con la sesión. Un
  /// fallo de las notificaciones no afecta al cierre.
  Future<void> _cancelarRecordatorios() => ref
      .read(programadorRecordatoriosProvider)
      .cancelarTodo()
      .catchError((Object _) {});

  /// Desde el splash, tras no poder restaurar la sesión: ir al login sin
  /// reintentar. El token guardado se conserva hasta el próximo login.
  void omitirRestauracion() {
    _operacion++;
    state = const AsyncData(null);
  }

  /// «Usar contraseña» en el desbloqueo: lleva al login sin cerrar la sesión en
  /// el servidor. El token guardado se conserva hasta el próximo login, así que
  /// al reabrir la app se vuelve a pedir la huella o el rostro.
  void usarContrasena() {
    if (_acceso.abandonarArranque()) return;
    _operacion++;
    ref.read(motivoCierreSesionProvider.notifier).olvidar();
    state = const AsyncData(null);
    _sesion.suspender();
  }

  /// La persona abandonó el login en curso («Cambiar cuenta»): su
  /// respuesta, si llega, ya no autentica, y si el token alcanzó a guardarse
  /// se borra.
  void cancelarIngreso() {
    _operacion++;
    if (state.value == null && ref.read(sessionTokenProvider) != null) {
      unawaited(_cerrarLocal());
    }
  }

  /// Cierra la sesión en este celular. Devuelve `false`, y el login lo avisa,
  /// si no se pudo impedir que vuelva al reabrir la app.
  Future<bool> _cerrarLocal() async {
    final operacion = _operacion;
    if (await _sesion.cerrar()) return true;
    if (ref.mounted && operacion == _operacion) {
      ref
          .read(motivoCierreSesionProvider.notifier)
          .registrar(MotivoCierreSesion.sesionSinBorrar);
    }
    return false;
  }

  /// `true` una sola vez tras restaurar la sesión: el coordinador de ciclo de
  /// vida la renueva (`renovacion_sesion_sync.dart`).
  bool tomarRestauracion() {
    final pendiente = _porRenovar;
    _porRenovar = false;
    return pendiente;
  }

  /// `POST /auth/refresh`: sustituye el token conservando la sesión y
  /// actualiza usuario y permisos. Las llamadas simultáneas comparten una sola
  /// petición. Usuario y token se publican a la vez, antes de soltar a quien
  /// espera la renovación.
  ///
  /// Un 401 (también `EQUIPO_BLOQUEADO`) o 403 `EQUIPO_REQUERIDO` guarda el
  /// motivo y expira la sesión. Sin red, 5xx, 429 o respuesta inesperada se
  /// conservan la sesión y el token.
  Future<void> renovarSesion() async {
    final token = ref.read(sessionTokenProvider);
    if (token == null || state.value == null) return;
    Usuario? renovado;
    try {
      await _sesion.renovar(
        () async {
          try {
            final respuesta = await _repo.renovar(token);
            renovado = respuesta.usuario;
            return respuesta.accessToken;
          } on ApiException catch (e) {
            // Se decide antes de soltar a las peticiones que esperan: así ven
            // que la sesión terminó y no salen con el token rechazado. El
            // refresh no pasa por la política, se aplica aquí.
            if (ref.mounted && ref.read(sessionTokenProvider) == token) {
              ref.read(manejadorErroresSesionProvider)(e, tokenUsado: token);
            }
            rethrow;
          }
        },
        alAplicar: () {
          if (ref.mounted) state = AsyncData(renovado);
        },
      );
    } on Object {
      // La sesión se conserva (o la política ya la finalizó).
    }
  }

  /// [equipo] son los datos del celular ya preparados; si falta, se obtienen.
  Future<void> signIn(
    String username,
    String password, {
    RegistroEquipo? equipo,
  }) async {
    if (username.trim().isEmpty || password.isEmpty) {
      throw const AppException('Ingresa tu usuario y contraseña.');
    }
    final operacion = ++_operacion;
    _porRenovar = false;
    equipo ??= await ref.read(equipoRepositoryProvider).obtenerRegistro();
    if (operacion != _operacion) throw const SessionChangedException();
    final sesion = await _repo.signIn(
      username: username,
      password: password,
      equipo: equipo,
    );
    if (operacion != _operacion) throw const SessionChangedException();

    ref.read(motivoCierreSesionProvider.notifier).olvidar();
    try {
      await _sesion.iniciar(sesion.accessToken);
    } on Object {
      // El almacenamiento seguro falló: no se deja una sesión a medias (token
      // en memoria sin usuario).
      if (ref.read(sessionTokenProvider) == sesion.accessToken) {
        _sesion.suspender();
      }
      throw const AppException(
        'No se pudo guardar tu sesión en este celular. Vuelve a intentarlo.',
      );
    }
    if (operacion != _operacion) throw const SessionChangedException();
    // /auth/me confirma permisos vigentes; si falla por red se usa el del
    // login. Si la política de sesión la finaliza (401, equipo bloqueado…),
    // el login falla con el motivo.
    Usuario usuario = sesion.usuario;
    try {
      usuario = await _repo.me();
    } on SessionChangedException {
      throw const SessionChangedException();
    } on ApiException catch (e) {
      final motivo = PoliticaSesion.evaluar(
        statusCode: e.statusCode,
        code: e.code,
      );
      if (motivo != null) {
        // La política ya la finalizó en memoria; aquí se espera al borrado.
        if (operacion == _operacion) await _sesion.cerrar();
        throw AppException(
          motivo == MotivoCierreSesion.sesionVencida
              ? 'No se pudo validar tu sesión. Vuelve a iniciar sesión.'
              : motivo.mensaje,
        );
      }
    } on AppException {
      // Sin conexión: se conserva el usuario devuelto por el login.
    }
    if (operacion != _operacion ||
        ref.read(sessionTokenProvider) != sesion.accessToken) {
      throw const SessionChangedException();
    }
    _acceso.alIngresar(usuario.id);
    state = AsyncData(usuario);
  }

  /// Cierra la sesión local **de inmediato** (aunque haya una renovación
  /// pendiente o no haya red) y después avisa al servidor con el token de la
  /// sesión cerrada. Las peticiones de esa sesión que esperaban se cancelan.
  Future<void> signOut() async {
    final operacion = ++_operacion;
    final token = ref.read(sessionTokenProvider);
    ref.read(motivoCierreSesionProvider.notifier).olvidar();
    state = const AsyncData(null);
    _acceso.alCerrarSesion();
    final cierre = _cerrarLocal();
    // Un fallo o una espera de las notificaciones (p. ej. el diálogo de
    // permiso) no retrasa ni impide el resto del cierre.
    final recordatorios = _cancelarRecordatorios();
    final asegurada = await cierre;
    if (asegurada && ref.mounted) await _acceso.olvidar();
    if (token != null) {
      try {
        await _repo.signOut(token);
      } on Object {
        // Sin red, token ya inválido o una respuesta que no se entiende: la
        // sesión local terminó igualmente.
      }
    }
    // El almacén pudo recuperarse mientras respondía el servidor.
    if (!asegurada && await _sesion.completarCierre() && ref.mounted) {
      await _acceso.olvidar();
      if (operacion == _operacion) {
        ref.read(motivoCierreSesionProvider.notifier).olvidar();
      }
    }
    await recordatorios;
  }
}

/// Sin reintentos automáticos: una restauración fallida se reintenta solo
/// desde el splash, para que nunca coincida con un login en curso.
final authViewModelProvider = AsyncNotifierProvider<AuthViewModel, Usuario?>(
  AuthViewModel.new,
  retry: (_, _) => null,
);

/// Memoria de [usuarioActualProvider]; se descarta con él.
class _UltimoUsuario {
  Usuario? valor;
}

final _ultimoUsuarioProvider = Provider.autoDispose<_UltimoUsuario>(
  (ref) => _UltimoUsuario(),
);

/// Usuario autenticado. Solo usar dentro de rutas protegidas. Al terminar la
/// sesión (401, bloqueo, logout) conserva el último mientras el router
/// desmonta las pantallas que lo observan, que siguen dibujándose durante la
/// transición; con la última se olvida. Sin sesión ni pantallas lanza
/// [StateError].
final usuarioActualProvider = Provider.autoDispose<Usuario>((ref) {
  final ultimo = ref.watch(_ultimoUsuarioProvider);
  final usuario = ref.watch(authViewModelProvider).value ?? ultimo.valor;
  if (usuario == null) throw StateError('No hay sesión activa');
  return ultimo.valor = usuario;
});
