import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_exception.dart';
import 'api_transport.dart';

/// Sesión sobre la que se ejecutan las peticiones autenticadas. La implementa
/// `SessionTokenController`; `core/network` no sabe nada de Auth.
abstract interface class SessionGate {
  /// Identidad de la sesión lógica vigente: cambia al iniciar, restaurar o
  /// finalizar la sesión, **no** al renovar el token.
  int get serie;

  /// Renovación del token en curso, o `null`. Las peticiones autenticadas la
  /// esperan antes de leer el token.
  Future<void>? get renovacionEnCurso;
}

/// Un error de una petición **autenticada**. [tokenUsado] es el token con el
/// que se envió; el gancho decide qué hacer (la política vive en Auth).
typedef AuthErrorHandler = void Function(
  ApiException error, {
  String? tokenUsado,
});

/// Recibe la hora del servidor de cada respuesta que traiga `Date` válida.
typedef ServerDateHandler = void Function(ServerDateSample muestra);

/// Cliente JSON de la API: añade cabeceras y token Bearer, decodifica la
/// respuesta y convierte los errores en [ApiException] / [NetworkException] (o
/// [UnreadableResponseException] si una respuesta correcta no es JSON).
///
/// Hay dos tipos de petición:
/// - **Pública** (`auth: false`: login; refresh y logout con `bearer`): no
///   espera renovaciones, no comprueba la sesión y su error nunca llega a
///   [onAuthError], así que un 401 de login no expulsa a otra sesión. Sin
///   `bearer` no envía `Authorization`; con `bearer` envía ESE token (el que
///   se renueva o se cierra), sin bloquearse esperando su propia renovación.
/// - **Autenticada** (por defecto): espera la renovación en curso, comprueba
///   que la sesión de origen siga vigente antes y después de la petición
///   (si cambió, lanza [SessionChangedException] también ante un error) y
///   avisa sus errores a [onAuthError]. Un 401 recibido mientras se renovaba
///   el token espera a la renovación y, si el token cambió dentro de la misma
///   sesión, se repite una sola vez con el nuevo (el servidor no ejecutó
///   nada); nunca expulsa a la sesión por un token ya sustituido.
class ApiClient {
  ApiClient({
    required this.transport,
    required this.token,
    this.onAuthError,
    this.onServerDate,
    this.session,
    this.appId = 'kais-man-power-app',
  });

  final ApiTransport transport;

  /// Token vigente (se lee en cada petición).
  final String? Function() token;
  final String appId;

  /// Se invoca con todo error de una petición autenticada cuyo token sigue
  /// siendo el vigente (un error tardío de un token ya sustituido se ignora).
  final AuthErrorHandler? onAuthError;

  /// Punto de entrega de la referencia temporal HTTP (cabecera `Date`).
  final ServerDateHandler? onServerDate;

  /// Sesión vigente; sin ella no hay coordinación de renovaciones.
  final SessionGate? session;

  Future<dynamic> get(
    String path, {
    Map<String, String> query = const {},
    bool auth = true,
  }) => _send('GET', path, query: query, auth: auth);

  /// [bearer] solo con `auth: false`: token explícito para `/auth/refresh` y
  /// `/auth/logout`, que no deben esperar la renovación en curso (sería un
  /// bloqueo circular) ni pasar por la política de sesión.
  Future<dynamic> post(
    String path, {
    Object? body,
    bool auth = true,
    String? bearer,
  }) {
    assert(bearer == null || !auth, 'bearer solo en peticiones auth: false');
    return _send('POST', path, body: body, auth: auth, bearer: bearer);
  }

  Future<dynamic> patch(String path, {Object? body}) =>
      _send('PATCH', path, body: body);

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, String> query = const {},
    Object? body,
    bool auth = true,
    String? bearer,
    bool reenviada = false,
  }) async {
    final gate = auth ? session : null;
    final origen = gate?.serie;
    // Lo que llega tarde de otra sesión (respuesta, error o fallo de red) no se
    // muestra ni afecta a la vigente.
    void comprobarSesion() {
      if (gate?.serie != origen) throw const SessionChangedException();
    }

    if (gate != null) {
      final renovacion = gate.renovacionEnCurso;
      if (renovacion != null) await _esperar(renovacion);
      comprobarSesion();
    }

    final token = auth ? this.token() : bearer;
    final headers = <String, String>{
      'Accept': 'application/json',
      'X-App-ID': appId,
      if (body != null) 'Content-Type': 'application/json',
      if (token != null) 'Authorization': 'Bearer $token',
    };

    final ApiResponse res;
    final enviado = DateTime.now().toUtc();
    final cronometro = Stopwatch()..start();
    try {
      res = await transport.send(
        ApiRequest(
          method: method,
          path: path,
          query: query,
          body: body,
          headers: headers,
        ),
      );
    } on Exception catch (e) {
      final deTransporte =
          e is SocketException ||
          e is TimeoutException ||
          e is http.ClientException ||
          e is HandshakeException;
      if (!deTransporte) rethrow;
      comprobarSesion();
      throw const NetworkException();
    }
    _entregarFecha(res, enviado, cronometro.elapsed);

    if (!res.isSuccess) {
      final error = ApiException.fromResponse(
        res.statusCode,
        res.body,
        headers: res.headers,
      );
      if (gate != null && token != null && error.isUnauthorized) {
        // El token pudo quedar sustituido por una renovación que seguía en
        // curso: se espera a que termine antes de culpar a la sesión.
        final renovacion = gate.renovacionEnCurso;
        if (renovacion != null) await _esperar(renovacion);
        comprobarSesion();
        final actual = this.token();
        if (!reenviada && actual != null && actual != token) {
          // Un 401 significa que el servidor no ejecutó nada: se repite una
          // sola vez con el token renovado de la MISMA sesión.
          return _send(
            method,
            path,
            query: query,
            body: body,
            auth: auth,
            reenviada: true,
          );
        }
      }
      comprobarSesion();
      if (auth &&
          onAuthError != null &&
          token != null &&
          this.token() == token) {
        onAuthError!(error, tokenUsado: token);
      }
      throw error;
    }
    comprobarSesion();
    // 204 (logout) no lleva cuerpo.
    if (res.statusCode == 204 || res.body.trim().isEmpty) return null;
    try {
      return jsonDecode(res.body);
    } on FormatException {
      throw const UnreadableResponseException();
    }
  }

  /// Espera la renovación en curso. Sin renovación no cede el turno: la
  /// petición sale en el mismo ciclo en que se pidió.
  static Future<void> _esperar(Future<void> renovacion) async {
    try {
      await renovacion;
    } catch (_) {
      // Si la renovación falló, la política de sesión ya decidió; quien
      // espera solo comprueba después si la sesión sigue siendo la misma.
    }
  }

  /// Entrega la muestra de hora; una cabecera ausente o defectuosa se ignora
  /// y un fallo del receptor nunca rompe la petición.
  void _entregarFecha(ApiResponse res, DateTime enviado, Duration latencia) {
    final receptor = onServerDate;
    if (receptor == null) return;
    String? valor;
    for (final e in res.headers.entries) {
      if (e.key.toLowerCase() == 'date') valor = e.value;
    }
    if (valor == null) return;
    try {
      receptor(
        ServerDateSample(
          serverUtc: HttpDate.parse(valor.trim()),
          sentAt: enviado,
          receivedAt: DateTime.now().toUtc(),
          latency: latencia,
        ),
      );
    } catch (_) {
      // Fecha inválida o receptor defectuoso: la muestra se descarta.
    }
  }
}
