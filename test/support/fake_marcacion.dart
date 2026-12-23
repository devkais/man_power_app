part of 'fake_api_backend.dart';

/// Simulación en memoria. Rechaza una firma que no sea base64 (la criptografía
/// se prueba con [firmaValida]); evalúa la ubicación contra
/// [geocercas] con distancia Haversine y la geocerca más cercana.
class FakeMarcacion {
  FakeMarcacion(this.reloj, this.empleadoId);

  final FakeServerClock reloj;
  bool habilitada = true;
  String biometriaRequerida = 'NINGUNA';

  /// El servidor deja en revisión una marca sin `tokenIntegridad` (la app no lo
  /// envía). Falta que ManPower confirme cuál de los dos casos aplica.
  bool exigeIntegridad = false;

  /// Si la firma corresponde a la cadena que el servidor arma con el cuerpo
  /// recibido. Por defecto solo exige base64 estándar.
  bool Function(String cadena, String firma) firmaValida = (_, firma) =>
      _base64(firma);

  /// Geocercas vigentes; vacía simula una sucursal sin geocerca.
  List<Map<String, dynamic>> geocercas = [
    {
      'sucursalId': 3,
      'nombre': 'Sucursal Centro',
      'latitud': -17.7833,
      'longitud': -63.1821,
      'radioMetros': 50,
      'precisionMaximaMetros': 50,
    },
  ];
  final int empleadoId;
  int _secuencia = 0;
  final _indices = <String, int>{};
  final _nonces = <String, (String, DateTime)>{};
  final _registros = <Map<String, dynamic>>[];

  List<Map<String, dynamic>> get registros =>
      _registros.map((r) => Map<String, dynamic>.of(r)).toList();

  ApiResponse contexto(Map<String, dynamic>? ultimaMarca) => _json({
    'horaServidor': reloj.nowUtc.toIso8601String(),
    'habilitada': habilitada,
    'geocercas': geocercas.map((g) => Map<String, dynamic>.of(g)).toList(),
    'biometriaRequerida': biometriaRequerida,
    'horarioHoy': [
      if (reloj.hoy.weekday <= 5) ...[
        {'horaInicio': '07:30', 'horaFin': '12:00'},
        {'horaInicio': '13:00', 'horaFin': '16:30'},
      ],
    ],
    'ultimaMarca': ultimaMarca,
  });

  ApiResponse desafio(String installationId) {
    final nonce = 'nonce-$empleadoId-${++_secuencia}';
    final expira = reloj.nowUtc.add(const Duration(seconds: 60));
    _nonces[nonce] = (installationId, expira);
    return _json({'nonce': nonce, 'expiraEn': expira.toIso8601String()}, 201);
  }

  ApiResponse registrar(String installationId, Map<String, dynamic> body) {
    const requeridos = {
      'nonce',
      'installationId',
      'latitud',
      'longitud',
      'precisionMetros',
      'fechaHoraTelefono',
      'ubicacionSimulada',
      'firma',
    };
    const opcionales = {'tokenIntegridad', 'verificacionBiometrica'};
    _soloCampos(body, {...requeridos, ...opcionales});
    final lat = body['latitud'];
    final lon = body['longitud'];
    final precision = body['precisionMetros'];
    final fechaTelefono = body['fechaHoraTelefono'];
    bool texto(Object? v, int max) =>
        v is String && v.isNotEmpty && v.length <= max;
    bool rango(Object? v, num min, num max) =>
        v is num && v.isFinite && v >= min && v <= max;
    final validos = {
      'nonce': texto(body['nonce'], 100),
      'installationId': _uuidV4(body['installationId']),
      'latitud': rango(lat, -90, 90),
      'longitud': rango(lon, -180, 180),
      'precisionMetros': rango(precision, 0, 100000),
      'fechaHoraTelefono':
          fechaTelefono is String &&
          RegExp(r'^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$')
              .hasMatch(fechaTelefono) &&
          DateTime.tryParse(fechaTelefono) != null,
      'ubicacionSimulada': body['ubicacionSimulada'] is bool,
      'firma': texto(body['firma'], 300),
      if (body.containsKey('tokenIntegridad'))
        'tokenIntegridad':
            body['tokenIntegridad'] is String &&
            (body['tokenIntegridad'] as String).length <= 20000,
      if (body.containsKey('verificacionBiometrica'))
        'verificacionBiometrica': const {
          'NINGUNA',
          'LOCAL',
        }.contains(body['verificacionBiometrica']),
    };
    _exigirCampos(validos);
    lat as num;
    lon as num;
    precision as num;
    if (body['installationId'] != installationId) {
      throw const _MockError(
        409,
        'Los datos del celular no coinciden con la sesión. Vuelve a iniciar '
        'sesión.',
        code: 'EQUIPO_NO_COINCIDE',
      );
    }
    final cadena =
        '${body['nonce']}|${lat.toStringAsFixed(6)}|'
        '${lon.toStringAsFixed(6)}|$fechaTelefono';
    if (!firmaValida(cadena, body['firma'] as String)) {
      throw const _MockError(
        403,
        'No se pudo verificar tu celular. Vuelve a iniciar sesión.',
        code: 'FIRMA_INVALIDA',
      );
    }
    if (!habilitada) {
      throw const _MockError(
        403,
        'La marcación desde el celular no está habilitada.',
        code: 'MARCACION_DESHABILITADA',
      );
    }
    if (_registros.any(
      (r) =>
          reloj.nowUtc
              .difference(DateTime.parse(r['fechaMarcacion'] as String))
              .abs() <
          const Duration(minutes: 1),
    )) {
      throw const _MockError(
        429,
        'Ya registraste una marca hace un momento.',
        code: 'MARCA_MUY_SEGUIDA',
      );
    }
    final nonce = body['nonce'] as String;
    final desafio = _nonces[nonce];
    if (desafio == null ||
        desafio.$1 != installationId ||
        reloj.nowUtc.isAfter(desafio.$2)) {
      throw const _MockError(
        409,
        'El desafío venció o ya se usó. Intenta marcar otra vez.',
        code: 'NONCE_USADO_O_VENCIDO',
      );
    }
    _nonces.remove(nonce);
    final motivos = <String>[];
    Map<String, dynamic>? cercana;
    var distancia = 0.0;
    for (final g in geocercas) {
      final d = _haversine(
        lat.toDouble(),
        lon.toDouble(),
        (g['latitud'] as num).toDouble(),
        (g['longitud'] as num).toDouble(),
      );
      if (cercana == null || d < distancia) {
        cercana = g;
        distancia = d;
      }
    }
    if (cercana == null) {
      motivos.add('SUCURSAL_SIN_GEOCERCA');
    } else {
      final radio = cercana['radioMetros'] as num;
      if (distancia - precision > radio) {
        motivos.add('FUERA_DE_RADIO');
      } else if (precision > (cercana['precisionMaximaMetros'] as num) ||
          distancia > radio) {
        motivos.add('PRECISION_BAJA');
      }
    }
    if (body['ubicacionSimulada'] == true) motivos.add('UBICACION_SIMULADA');
    if (body['tokenIntegridad'] == 'simulado-falla') {
      motivos.add('INTEGRIDAD_FALLIDA');
    } else if (exigeIntegridad && body['tokenIntegridad'] != 'simulado-ok') {
      motivos.add('INTEGRIDAD_NO_DISPONIBLE');
    }
    if (biometriaRequerida == 'LOCAL' &&
        body['verificacionBiometrica'] != 'LOCAL') {
      motivos.add('BIOMETRIA_FALTANTE');
    }
    if (reloj.nowUtc
            .difference(DateTime.parse(body['fechaHoraTelefono'] as String))
            .abs() >
        const Duration(minutes: 5)) {
      motivos.add('HORA_TELEFONO_DESFASADA');
    }
    // Motivo principal de rechazo, por prioridad fija.
    const rechazos = [
      'SUCURSAL_SIN_GEOCERCA',
      'UBICACION_SIMULADA',
      'INTEGRIDAD_FALLIDA',
      'FUERA_DE_RADIO',
    ];
    final rechazo = rechazos.where(motivos.contains).firstOrNull;
    final estado = rechazo != null
        ? 'RECHAZADA'
        : motivos.isEmpty
        ? 'VALIDA'
        : 'PENDIENTE';
    final metros = distancia.round();
    final sucursal = cercana?['nombre'] as String?;
    final fecha = reloj.nowUtc.toIso8601String();
    final id =
        '00000000-0000-4000-8000-${empleadoId.toRadixString(16).padLeft(6, '0')}${(_registros.length + 1).toRadixString(16).padLeft(6, '0')}';
    _indices[id] = _registros.length;
    _registros.add({
      'fechaMarcacion': fecha,
      'fuente': 'MOVIL',
      'dispositivo': null,
      'sucursal': sucursal,
      'estado': estado,
      'motivos': motivos,
    });
    return _json({
      'id': id,
      'estado': estado,
      'fechaMarcacion': fecha,
      'sucursal': sucursal,
      'sucursalId': cercana?['sucursalId'],
      // Con un decimal, como el ejemplo del contrato; `null` sin geocercas.
      'distanciaMetros': cercana == null ? null : (distancia * 10).round() / 10,
      'radioMetros': cercana?['radioMetros'],
      'motivos': motivos,
      'mensaje': switch (estado) {
        'RECHAZADA' => switch (rechazo) {
          'SUCURSAL_SIN_GEOCERCA' =>
            'No se registró: no hay sucursales habilitadas para marcar',
          'UBICACION_SIMULADA' =>
            'No se registró: ubicación simulada detectada',
          'FUERA_DE_RADIO' => 'No se registró: estás a $metros m de $sucursal',
          _ => 'No se registró: el celular o la app no pasaron la verificación de seguridad',
        },
        'PENDIENTE' when motivos.contains('PRECISION_BAJA') =>
          'Marca enviada a revisión: señal GPS débil',
        'PENDIENTE' when motivos.contains('BIOMETRIA_FALTANTE') =>
          'Marca enviada a revisión: falta la verificación con huella o rostro',
        'PENDIENTE' when motivos.contains('INTEGRIDAD_NO_DISPONIBLE') => 'Marca enviada a revisión: no se pudo verificar la seguridad del celular',
        'PENDIENTE' =>
          'Marca enviada a revisión: la hora del celular está desfasada',
        _ =>
          'Marca registrada a las ${reloj.ahora.hour.toString().padLeft(2, '0')}:${reloj.ahora.minute.toString().padLeft(2, '0')}',
      },
    }, 201);
  }

  /// Distancia en metros entre dos coordenadas (radio terrestre 6371000 m).
  static double _haversine(double lat1, double lon1, double lat2, double lon2) {
    double rad(double g) => g * math.pi / 180;
    final dLat = rad(lat2 - lat1);
    final dLon = rad(lon2 - lon1);
    final a =
        math.pow(math.sin(dLat / 2), 2) +
        math.cos(rad(lat1)) *
            math.cos(rad(lat2)) *
            math.pow(math.sin(dLon / 2), 2);
    return 2 * 6371000 * math.asin(math.sqrt(a));
  }

  /// Agrega una marca del celular ya existente en [instante] (UTC), sin pasar
  /// por el desafío ni respetar el intervalo mínimo: para preparar historiales
  /// largos o estados concretos. Devuelve su id para [resolver].
  String sembrar(
    DateTime instante, {
    String estado = 'VALIDA',
    String? sucursal = 'Sucursal Centro',
    List<String> motivos = const [],
  }) {
    final id =
        '00000000-0000-4000-8000-${empleadoId.toRadixString(16).padLeft(6, '0')}${(_registros.length + 1).toRadixString(16).padLeft(6, '0')}';
    _indices[id] = _registros.length;
    _registros.add({
      'fechaMarcacion': instante.toUtc().toIso8601String(),
      'fuente': 'MOVIL',
      'dispositivo': null,
      'sucursal': sucursal,
      'estado': estado,
      'motivos': motivos,
    });
    return id;
  }

  void resolver(String id, String estado) {
    if (!{'APROBADA', 'RECHAZADA'}.contains(estado)) {
      throw ArgumentError.value(estado);
    }
    final indice = _indices[id];
    if (indice == null || _registros[indice]['estado'] != 'PENDIENTE') {
      throw ArgumentError.value(id);
    }
    _registros[indice]['estado'] = estado;
  }
}
