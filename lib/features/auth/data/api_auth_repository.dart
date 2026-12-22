import '../../../core/network/api_client.dart';
import '../../../core/network/api_exception.dart';
import '../domain/auth_repository.dart';
import '../domain/registro_equipo.dart';
import '../domain/usuario.dart';

class ApiAuthRepository implements AuthRepository {
  ApiAuthRepository(this._api);

  final ApiClient _api;

  static const _campoAtestacion = 'atestacionIntegridad';

  /// El servidor rechazó la atestación: no se vuelve a enviar mientras la app
  /// siga abierta (cada intento cuenta para el límite del login). No se
  /// guarda, así se envía sola cuando el servidor la admita.
  bool _omitirAtestacion = false;

  @override
  Future<SesionIniciada> signIn({
    required String username,
    required String password,
    required RegistroEquipo equipo,
  }) async {
    Future<SesionIniciada> enviar() => _sesion(
      () => _api.post(
        '/auth/login',
        body: cuerpoLogin(
          username,
          password,
          equipo,
          conAtestacion: !_omitirAtestacion,
        ),
        auth: false,
      ),
    );
    try {
      return await enviar();
    } on ApiException catch (e) {
      // El contrato pide la atestación en iOS, pero hay servidores que aún no
      // conocen el campo y responden 400. Se prueba una vez de la otra forma.
      if (equipo.atestacion == null || !_soloFallaAtestacion(e)) rethrow;
      _omitirAtestacion = !_omitirAtestacion;
      return enviar();
    }
  }

  static bool _soloFallaAtestacion(ApiException e) =>
      e.statusCode == 400 &&
      e.fieldErrors.isNotEmpty &&
      e.fieldErrors.keys.every((c) => c.split('.').first == _campoAtestacion);

  @override
  Future<SesionIniciada> renovar(String accessToken) => _sesion(
    () => _api.post('/auth/refresh', auth: false, bearer: accessToken),
  );

  /// Solo los campos del contrato: los opcionales ausentes o vacíos se omiten
  /// (el servidor rechaza cualquier campo desconocido).
  static Map<String, Object> cuerpoLogin(
    String username,
    String password,
    RegistroEquipo equipo, {
    bool conAtestacion = true,
  }) {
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
      if (conAtestacion &&
          equipo.plataforma == PlataformaMovil.ios &&
          atestacion != null)
        _campoAtestacion: {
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
