part of 'fake_api_backend.dart';

class FakeSession {
  FakeSession(this._auth, this.username, this.installationId, this.token);

  final FakeAuth _auth;
  final String username;
  final String? installationId;
  final String token;

  Map<String, dynamic> get usuario => {
    ..._auth.perfil(username),
    if (installationId != null) ...{
      'estado': 'ACTIVO',
      'equipoMovilId': _auth._ids[(username, installationId)],
    },
  };
}

class FakeAuth {
  FakeAuth(this._reloj);

  final FakeServerClock _reloj;
  final _intentos = <String, List<DateTime>>{};
  final _limitados = <String, DateTime>{};
  final _sesiones = <String, FakeSession>{};
  final _equipos = <(String, String), String>{};
  final _permisos = <String, List<String>>{};
  final _ids = <(String, String), int>{};
  final _bloqueadas = <String>{};
  final _sinEmpleado = <String>{};
  final _atestados = <(String, String)>{};

  /// El contrato marca `atestacionIntegridad` como obligatoria en iOS y dice
  /// que se valida una sola vez por celular; no dice qué responde si falta. Por
  /// defecto se rechaza (400) mientras ese celular no haya enviado una; `true`
  /// ensaya un servidor que deja entrar sin ella.
  bool aceptaIosSinAtestacion = false;

  /// `false` imita al servidor de producción (22/12/2026): aún no conoce
  /// `atestacionIntegridad`, la rechaza como campo desconocido y no la exige.
  bool conoceAtestacion = true;

  /// Deja al usuario sin empleado vinculado (`empleadoId: null`).
  void desvincular(String username) => _sinEmpleado.add(username);

  /// Token de una sesión con celular aprobado (puede renovarse).
  String iniciarEnEquipo(String installationId, {String username = 'mgarcia'}) {
    aprobar(username, installationId);
    return _crearSesion(username, installationId.toLowerCase()).token;
  }

  int _secuencia = 0;

  static const _basePermisos = [
    'vacaciones.personales.ver',
    'vacaciones.personales.crear',
    'vacaciones.personales.editar',
    'vacaciones.personales.anular',
    'vacaciones.personales.programar',
  ];

  Map<String, dynamic> perfil(String username) {
    final mariana = username == 'mgarcia';
    return {
      'id': mariana ? 3 : 4,
      'nombre': mariana ? 'Mariana' : 'Juan',
      'apellido': mariana ? 'García' : 'Pérez',
      'username': username,
      'email': '$username@kais.com',
      'rol': 'USUARIO',
      'estado': 'activo',
      'empleadoId': _sinEmpleado.contains(username)
          ? null
          : mariana
          ? 1042
          : 1043,
      'roles': [
        {'id': 12, 'nombre': 'Empleado móvil'},
      ],
      'permisos': List<String>.of(_permisos[username] ?? _basePermisos),
    };
  }

  String iniciarPrueba({String username = 'mgarcia'}) {
    return _crearSesion(username, null).token;
  }

  FakeSession _crearSesion(String username, String? equipo) {
    final token = 'mock-${++_secuencia}';
    final sesion = FakeSession(this, username, equipo, token);
    _sesiones[token] = sesion;
    return sesion;
  }

  ApiResponse _respuesta(FakeSession sesion, {bool login = false}) => _json({
    'accessToken': sesion.token,
    'user': sesion.usuario,
    'usuario': sesion.usuario,
    if (login) 'message': 'Sesión iniciada',
  });

  ApiResponse login(Map<String, dynamic> body) {
    final campos = {
      'username',
      'password',
      'installationId',
      'plataforma',
      'appVersion',
      'clavePublica',
      if (conoceAtestacion) 'atestacionIntegridad',
      'nombre',
      'fabricante',
      'modelo',
      'sistemaVersion',
      'fid',
    };
    _soloCampos(body, campos);
    final username = body['username'] is String
        ? (body['username'] as String).trim()
        : '';
    _limitarIntentos(username);
    final password = body['password'];
    _exigirCampos({
      'username': username.isNotEmpty && username.length <= 50,
      'password':
          password is String && password.isNotEmpty && password.length <= 255,
    });
    password as String;
    if (password.length < 4 || !{'mgarcia', 'jperez'}.contains(username)) {
      throw const _MockError(401, 'Credenciales invalidas');
    }
    String? equipo;
    if (body.containsKey('installationId')) {
      final id = body['installationId'];
      final version = body['appVersion'];
      final clave = body['clavePublica'];
      _exigirCampos({
        'installationId': _uuidV4(id),
        'plataforma': const {'android', 'ios'}.contains(body['plataforma']),
        'appVersion':
            version is String &&
            version.trim().isNotEmpty &&
            version.length <= 30,
        'clavePublica':
            clave is String && clave.length <= 500 && _base64(clave),
        'nombre': _opcional(body, 'nombre', 100),
        'fabricante': _opcional(body, 'fabricante', 100),
        'modelo': _opcional(body, 'modelo', 100),
        'sistemaVersion': _opcional(body, 'sistemaVersion', 50),
        'fid': _opcional(body, 'fid', 255),
        // Solo iOS.
        'atestacionIntegridad':
            !body.containsKey('atestacionIntegridad') ||
            (body['plataforma'] == 'ios' &&
                _atestacion(body['atestacionIntegridad'])),
      });
      id as String;
      equipo = id.toLowerCase();
      if (body['plataforma'] == 'ios') {
        if (body.containsKey('atestacionIntegridad')) {
          _atestados.add((username, equipo));
        } else if (conoceAtestacion &&
            !aceptaIosSinAtestacion &&
            !_atestados.contains((username, equipo))) {
          throw const _MockError(
            400,
            'Revisa los campos marcados del formulario',
            fieldErrors: {
              'atestacionIntegridad':
                  'El campo atestacionIntegridad es obligatorio',
            },
          );
        }
      }
      _ids.putIfAbsent((username, equipo), () => _ids.length + 1);
      final estado = _equipos.putIfAbsent((
        username,
        equipo,
      ), () => 'pendiente');
      if (estado == 'bloqueado') {
        throw const _MockError(
          403,
          'Este celular ya no está habilitado. Contacta a RRHH.',
          code: 'EQUIPO_BLOQUEADO',
        );
      }
      if (estado != 'aprobado') {
        throw const _MockError(
          403,
          'Tu celular espera aprobación de RRHH. Vuelve a iniciar sesión cuando te avisen.',
          code: 'EQUIPO_PENDIENTE',
        );
      }
    } else if (body.keys.any((k) => !{'username', 'password'}.contains(k))) {
      throw const _MockError(400, 'Datos del celular inválidos');
    }
    return _respuesta(_crearSesion(username, equipo), login: true);
  }

  /// Más de 5 intentos por minuto y usuario bloquean durante 5 minutos.
  void _limitarIntentos(String username) {
    final ahora = _reloj.nowUtc;
    final hasta = _limitados[username];
    if (hasta != null && ahora.isBefore(hasta)) _limite();
    _limitados.remove(username);
    final recientes =
        (_intentos[username] ?? [])
            .where((t) => ahora.difference(t) < const Duration(minutes: 1))
            .toList()
          ..add(ahora);
    _intentos[username] = recientes;
    if (recientes.length > 5) {
      _limitados[username] = ahora.add(const Duration(minutes: 5));
      _intentos.remove(username);
      _limite();
    }
  }

  Never _limite() => throw const _MockError(
    429,
    'Demasiadas solicitudes. Intente nuevamente más tarde.',
  );

  bool _opcional(Map<String, dynamic> body, String key, int max) =>
      !body.containsKey(key) ||
      (body[key] is String && (body[key] as String).length <= max);

  bool _atestacion(Object? value) =>
      value is Map &&
      value.length == 2 &&
      value['keyId'] is String &&
      _base64(value['keyId'] as String) &&
      value['attestation'] is String &&
      _base64(value['attestation'] as String);

  FakeSession autenticar(ApiRequest r) {
    final cabecera = r.headers.entries
        .where((e) => e.key.toLowerCase() == 'authorization')
        .firstOrNull
        ?.value;
    final sesion = cabecera != null && cabecera.startsWith('Bearer ')
        ? _sesiones[cabecera.substring(7)]
        : null;
    if (sesion == null) throw const _MockError(401, 'Unauthorized');
    if (_bloqueadas.contains(sesion.token) ||
        (sesion.installationId != null &&
            _equipos[(sesion.username, sesion.installationId!)] !=
                'aprobado')) {
      throw const _MockError(
        401,
        'Este celular ya no está habilitado. Contacta a RRHH.',
        code: 'EQUIPO_BLOQUEADO',
      );
    }
    return sesion;
  }

  ApiResponse renovar(FakeSession sesion) {
    if (sesion.installationId == null) {
      throw _equipoRequerido;
    }
    cerrar(sesion);
    return _respuesta(_crearSesion(sesion.username, sesion.installationId));
  }

  void cerrar(FakeSession sesion) => _sesiones.remove(sesion.token);

  void aprobar(String username, String installationId) {
    final id = installationId.toLowerCase();
    if (_equipos.entries.any(
      (e) => e.value == 'aprobado' && e.key.$2 == id && e.key.$1 != username,
    )) {
      throw StateError('Bloquea primero el equipo compartido');
    }
    final anteriores = _equipos.entries
        .where(
          (e) =>
              e.value == 'aprobado' && e.key.$1 == username && e.key.$2 != id,
        )
        .map((e) => e.key.$2)
        .toList();
    for (final anterior in anteriores) {
      bloquear(username, anterior);
    }
    _ids.putIfAbsent((username, id), () => _ids.length + 1);
    _equipos[(username, id)] = 'aprobado';
  }

  void bloquear(String username, String installationId) {
    final id = installationId.toLowerCase();
    _equipos[(username, id)] = 'bloqueado';
    _bloqueadas.addAll(
      _sesiones.values
          .where((s) => s.username == username && s.installationId == id)
          .map((s) => s.token),
    );
  }

  void cambiarPermisos(String username, List<String> permisos) {
    _permisos[username] = List.of(permisos);
  }
}
