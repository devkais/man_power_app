import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/auth_repository.dart';
import '../domain/registro_equipo.dart';
import '../domain/usuario.dart';

class ApiAuthRepository implements AuthRepository {
  const ApiAuthRepository(this._api);

  final ApiClient _api;

  @override
  Future<SesionIniciada> signIn({
    required String username,
    required String password,
    required RegistroEquipo equipo,
  }) => _sesion(
    () => _api.post(
      '/auth/login',
      body: cuerpoLogin(username, password, equipo),
      auth: false,
    ),
  );

  @override
  Future<SesionIniciada> renovar(String accessToken) => _sesion(
    () => _api.post('/auth/refresh', auth: false, bearer: accessToken),
  );

  /// Solo los campos del contrato: los opcionales ausentes o vacíos se omiten
  /// (el servidor rechaza cualquier campo desconocido).
  static Map<String, Object> cuerpoLogin(
    String username,
    String password,
    RegistroEquipo equipo,
  ) {
    final atestacion = equipo.atestacion;
    return {
      'username': username.trim(),
      'password': password,
      'installationId': equipo.installationId,
      'plataforma': equipo.plataforma.name,
      'appVersion': equipo.appVersion,
      'clavePublica': equipo.clavePublica,
      for (final MapEntry(:key, :value) in {
        'nombre': equipo.nombre,
        'fabricante': equipo.fabricante,
        'modelo': equipo.modelo,
        'sistemaVersion': equipo.sistemaVersion,
      }.entries)
        if (value != null && value.isNotEmpty) key: value,
      if (equipo.plataforma == PlataformaMovil.ios && atestacion != null)
        'atestacionIntegridad': {
          'keyId': atestacion.keyId,
          'attestation': atestacion.attestation,
        },
    };
  }

  @override
  Future<Usuario> me() => _leer(() async {
    final json = await _api.get('/auth/me') as Map<String, dynamic>;
    return Usuario.fromRespuesta(json);
  });

  @override
  Future<void> signOut(String accessToken) =>
      _api.post('/auth/logout', auth: false, bearer: accessToken);

  Future<SesionIniciada> _sesion(Future<dynamic> Function() pedir) =>
      _leer(() async {
        final json = await pedir() as Map<String, dynamic>;
        final token = json['accessToken'] as String;
        if (token.isEmpty) throw const RespuestaInvalidaException();
        return (accessToken: token, usuario: Usuario.fromRespuesta(json));
      });

  /// Un 200 mal formado (campos ausentes, tipos distintos, HTML de un portal)
  /// sale como error controlado, nunca como `TypeError`.
  Future<T> _leer<T>(Future<T> Function() operacion) async {
    try {
      return await operacion();
    } on TypeError {
      throw const RespuestaInvalidaException();
    } on FormatException {
      throw const RespuestaInvalidaException();
    } on UnreadableResponseException {
      throw const RespuestaInvalidaException();
    }
  }
}
