import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../storage/token_storage.dart';
import 'api_client.dart';
import 'api_transport.dart';

/// Dónde se guarda el token (almacenamiento seguro del sistema).
final tokenStorageProvider = Provider<TokenStorage>(
  (ref) => SecureTokenStorage(),
);

/// Transporte HTTP hacia `API_BASE_URL` (definida en el `.env`).
/// (ver `app/bootstrap.dart`).
final apiTransportProvider = Provider<ApiTransport>((ref) {
  final config = ref.watch(appConfigProvider);
  if (config.apiBaseUrl.isEmpty) {
    throw StateError(
      'API_BASE_URL no está definido. Ejecuta con --dart-define-from-file=.env',
    );
  }
  final transport = HttpApiTransport(baseUrl: config.apiBaseUrl);
  ref.onDispose(transport.close);
  return transport;
});

/// Responsable técnico único de la sesión lógica: su identidad ([serie]), el
/// token en memoria y su copia en el almacenamiento seguro. `null` = sin
/// sesión.
///
/// Operaciones (README → 6.2):
/// - [iniciar]: sesión nueva (identidad nueva) y token guardado.
/// - [restaurar]: sesión nueva a partir del token guardado.
/// - [renovar]: **conserva** la identidad y sustituye el token.
/// - [expirar] / [cerrar]: finalizan la sesión y borran el token.
/// - [suspender]: finaliza la sesión solo en memoria (el token guardado se
///   conserva; p. ej. sin conexión al arrancar).
///
/// Toda lectura, escritura y borrado del almacenamiento pasa por una única
/// cola: un borrado viejo nunca se ejecuta después de la escritura de una
/// sesión nueva. Los resultados tardíos (una restauración o renovación que
/// termina cuando la sesión ya cambió) se descartan.
class SessionTokenController extends Notifier<String?> implements SessionGate {
  /// Identidad de la sesión lógica vigente. Cambia al iniciar, restaurar y
  /// finalizar; **no** cambia al renovar el token.
  @override
  int serie = 0;

  /// Renovación del token en curso **de la sesión vigente**; las peticiones
  /// autenticadas la esperan antes de leer el token. Termina en cuanto acaba
  /// la renovación o en cuanto la sesión cambia (logout, expiración, otro
  /// login), sin esperar a la respuesta del servidor.
  @override
  Future<void>? get renovacionEnCurso => _esperaRenovacion?.future;

  Future<void> _cola = Future.value();
  Future<bool>? _renovacion;
  Completer<void>? _esperaRenovacion;

  /// Cuenta los cambios de sesión: una operación asíncrona que empezó en otra
  /// época ya no puede aplicar su resultado.
  int _epoca = 0;

  @override
  String? build() => null;

  TokenStorage get _almacen => ref.read(tokenStorageProvider);

  Future<T> _serializar<T>(Future<T> Function() operacion) {
    final resultado = _cola.then((_) => operacion());
    _cola = resultado.then((_) {}, onError: (_) {});
    return resultado;
  }

  void _publicar(String? token) {
    if (state == token) {
      ref.notifyListeners();
    } else {
      state = token;
    }
  }

  /// Nueva sesión (login): identidad nueva, aunque vuelva a entrar la misma
  /// cuenta. La memoria cambia de inmediato; el futuro termina al quedar
  /// guardado el token.
  Future<void> iniciar(String token) {
    _epoca++;
    _soltarRenovacion();
    serie++;
    _publicar(token);
    return _serializar(() => _almacen.write(token));
  }

  /// Recupera el token guardado y lo establece como sesión restaurada. Si
  /// mientras se leía se inició o cerró otra sesión, devuelve `null` y no
  /// restaura nada.
  Future<String?> restaurar() async {
    final epoca = ++_epoca;
    final token = await _serializar(_almacen.read);
    if (epoca != _epoca || state != null || token == null) return null;
    serie++;
    _publicar(token);
    return token;
  }

  /// Sustituye el token **conservando** la identidad de la sesión. [obtener]
  /// pide el token nuevo; si la sesión terminó o cambió mientras tanto, el
  /// resultado se descarta y devuelve `false`. Las renovaciones simultáneas de
  /// la misma sesión se agrupan en una sola; una sesión nueva nunca se une a la
  /// renovación pendiente de la anterior.
  Future<bool> renovar(Future<String> Function() obtener) {
    if (state == null) return Future.value(false);
    final enCurso = _renovacion;
    if (enCurso != null) return enCurso;
    final sesion = serie;
    final espera = Completer<void>();
    late final Future<bool> f;
    f = () async {
      try {
        final nuevo = await Future.sync(obtener);
        if (sesion != serie || state == null) return false;
        _publicar(nuevo);
        await _serializar(() => _guardarRenovado(nuevo));
        return true;
      } finally {
        if (identical(_renovacion, f)) _soltarRenovacion();
        if (!espera.isCompleted) espera.complete();
      }
    }();
    _renovacion = f;
    _esperaRenovacion = espera;
    return f;
  }

  /// Si el token nuevo no se puede guardar (se intenta dos veces) la sesión en
  /// curso sigue con él en memoria, y la siguiente renovación vuelve a
  /// guardarlo. Si la app se cierra antes, al abrirla se usará el anterior; el
  /// contrato no dice si sigue valiendo: si da 401, se pedirá el login.
  Future<void> _guardarRenovado(String token) =>
      _dosIntentos(() => _almacen.write(token));

  /// El almacén seguro puede fallar un instante: se reintenta una vez y un
  /// segundo fallo no se propaga (la memoria ya refleja el cambio).
  static Future<void> _dosIntentos(Future<void> Function() operacion) async {
    for (var intento = 0; intento < 2; intento++) {
      try {
        return await operacion();
      } on Object {
        // Se reintenta una vez.
      }
    }
  }

  /// Desvincula la renovación pendiente de la sesión que termina: quien la
  /// esperaba sigue de inmediato (y comprobará que la sesión cambió) y su
  /// resultado, cuando llegue, se descarta.
  void _soltarRenovacion() {
    final espera = _esperaRenovacion;
    _renovacion = null;
    _esperaRenovacion = null;
    if (espera != null && !espera.isCompleted) espera.complete();
  }

  Future<void> _finalizar({required bool borrar}) {
    _epoca++;
    _soltarRenovacion();
    if (state != null) serie++;
    _publicar(null);
    return borrar
        ? _serializar(() => _dosIntentos(_almacen.clear))
        : Future.value();
  }

  /// La API respondió 401 a una petición hecha con [token]. Solo se cierra la
  /// sesión si ese token sigue vigente: un 401 tardío de una sesión anterior
  /// no afecta a la actual.
  Future<void> expirar(String token) {
    if (state == null || state != token) return Future.value();
    return _finalizar(borrar: true);
  }

  /// Cierre voluntario (logout).
  Future<void> cerrar() => _finalizar(borrar: true);

  /// Finaliza la sesión solo en memoria; el token guardado se conserva.
  void suspender() => unawaited(_finalizar(borrar: false));
}

final sessionTokenProvider = NotifierProvider<SessionTokenController, String?>(
  SessionTokenController.new,
);

/// Identidad de la sesión lógica vigente. Los datos privados (asistencias,
/// vacaciones) lo observan: al salir, expirar o entrar otra sesión se descartan
/// su caché y las respuestas pendientes de la anterior. Renovar el token no lo
/// cambia.
final sesionIdProvider = Provider<int>((ref) {
  ref.watch(sessionTokenProvider);
  return ref.read(sessionTokenProvider.notifier).serie;
});

/// Receptor de la hora del servidor (cabecera `Date`). `null` hasta que el
/// reloj sincronizado se conecte desde `app/`.
final serverDateHandlerProvider = Provider<ServerDateHandler?>((ref) => null);

/// Política de errores de peticiones autenticadas. Por defecto, un 401 cierra
/// la sesión del token usado; `app/` la sustituye por la política completa de
/// Auth sin que `core/` conozca sus reglas.
final authErrorHandlerProvider = Provider<AuthErrorHandler>(
  (ref) => (error, {tokenUsado}) {
    if (error.isUnauthorized && tokenUsado != null) {
      unawaited(ref.read(sessionTokenProvider.notifier).expirar(tokenUsado));
    }
  },
);

final apiClientProvider = Provider<ApiClient>(
  (ref) => ApiClient(
    transport: ref.watch(apiTransportProvider),
    token: () => ref.read(sessionTokenProvider),
    session: ref.read(sessionTokenProvider.notifier),
    onAuthError: (error, {tokenUsado}) =>
        ref.read(authErrorHandlerProvider)(error, tokenUsado: tokenUsado),
    onServerDate: (m) => ref.read(serverDateHandlerProvider)?.call(m),
  ),
);
