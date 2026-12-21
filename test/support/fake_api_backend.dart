import 'dart:convert';

import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/clock_time.dart';
import 'package:man_power_app/core/utils/dates.dart';

/// Latencia simulada de red.
const fakeLatency = Duration(milliseconds: 350);

/// Backend en memoria que responde con el mismo contrato JSON que la API
/// real, solo para pruebas. Mantiene estado: crear, editar,
/// anular y reprogramar solicitudes se refleja en las siguientes consultas.
class FakeApiBackend implements ApiTransport {
  FakeApiBackend({this.latency = fakeLatency}) {
    _sembrarVacaciones();
  }

  final Duration latency;

  static const _token = 'mock-access-token';
  static const _empleadoId = 1042;

  static const Map<String, dynamic> _usuario = {
    'id': 3,
    'nombre': 'Mariana',
    'apellido': 'García',
    'username': 'mgarcia',
    'email': 'mgarcia@kais.com',
    'rol': 'USUARIO',
    'estado': 'activo',
    'empleadoId': _empleadoId,
    'roles': [
      {'id': 12, 'nombre': 'Empleado móvil'},
    ],
    'permisos': [
      'vacaciones.personales.ver',
      'vacaciones.personales.crear',
      'vacaciones.personales.editar',
      'vacaciones.personales.anular',
      'vacaciones.personales.programar',
    ],
  };

  final List<Map<String, dynamic>> _solicitudes = [];
  final List<Map<String, dynamic>> _movimientos = [];
  int _siguienteSolicitud = 26;

  /// Simula que Recursos Humanos resuelve una solicitud (p. ej. APROBADA).
  void resolverSolicitud(int id, String estado) {
    final s = _solicitudes.firstWhere((s) => s['id'] == id);
    s['estado'] = estado;
    s['resueltoPor'] = 'Recursos Humanos';
  }

  /// Si es `true`, la consulta de solicitudes responde con error 500.
  bool fallarSolicitudes = false;
  int _siguienteDetalle = 400;

  // ── Enrutado ─────────────────────────────────────────────────────────────

  @override
  Future<ApiResponse> send(ApiRequest r) async {
    await Future<void>.delayed(latency);
    try {
      return _route(r);
    } on _MockError catch (e) {
      return _error(e.status, e.message);
    }
  }

  ApiResponse _route(ApiRequest r) {
    final path = r.path;
    final body = (r.body as Map<String, dynamic>?) ?? const {};

    if (r.method == 'POST' && path == '/auth/login') return _login(body);
    if (r.headers['Authorization'] != 'Bearer $_token') {
      throw const _MockError(401, 'Unauthorized');
    }

    switch ((r.method, path)) {
      case ('GET', '/auth/me'):
        return _json(_usuario);
      case ('POST', '/auth/logout'):
        return const ApiResponse(204);
      case ('GET', '/mis-asistencias'):
        return _json(_reporte(_periodo(r.query)));
      case ('GET', '/mis-asistencias/marcaciones'):
        return _json(_marcaciones(r.query));
      case ('GET', '/vacaciones/mi-cuenta'):
        return _json(_cuenta());
      case ('GET', '/vacaciones/mis-solicitudes') when fallarSolicitudes:
        return _error(500, 'Error interno');
      case ('GET', '/vacaciones/mis-solicitudes'):
        return _json(_solicitudes.reversed.toList());
      case ('POST', '/vacaciones/solicitudes'):
        return _json(_crear(body), 201);
    }

    final m = RegExp(
      r'^/vacaciones/mis-solicitudes/(\d+)(/anular|/reprogramar)?$',
    ).firstMatch(path);
    if (m != null) {
      final id = int.parse(m.group(1)!);
      switch ((r.method, m.group(2))) {
        case ('PATCH', null):
          return _json(_editar(id, body));
        case ('POST', '/anular'):
          return _json(_anular(id, body), 201);
        case ('POST', '/reprogramar'):
          return _json(_reprogramar(id, body), 201);
      }
    }
    throw _MockError(404, 'Cannot ${r.method} $path');
  }

  // ── Auth ─────────────────────────────────────────────────────────────────

  ApiResponse _login(Map<String, dynamic> body) {
    final username = '${body['username'] ?? ''}'.trim();
    final password = '${body['password'] ?? ''}';
    if (username.isEmpty || password.isEmpty) {
      throw const _MockError(400, 'Revisa los campos marcados del formulario');
    }
    if (password.length < 4) {
      throw const _MockError(401, 'Credenciales invalidas');
    }
    return _json({
      'accessToken': _token,
      'user': _usuario,
      'usuario': _usuario,
    });
  }

  // ── Asistencias ──────────────────────────────────────────────────────────

  static const _horario = 'Jornada administrativa';
  static const _tramos = [
    ('Mañana', ClockTime(hour: 7, minute: 30), ClockTime(hour: 12, minute: 0)),
    ('Tarde', ClockTime(hour: 13, minute: 0), ClockTime(hour: 16, minute: 30)),
  ];

  (DateTime, DateTime) _periodo(Map<String, String> q) {
    final a = q['fechaInicio'];
    final b = q['fechaFin'];
    if (a == null || b == null) {
      throw const _MockError(400, 'fechaInicio y fechaFin son obligatorias');
    }
    final inicio = BusinessClock.parseDate(a);
    final fin = BusinessClock.parseDate(b);
    if (fin.isBefore(inicio)) {
      throw const _MockError(400, 'El rango de fechas está invertido');
    }
    if (fin.difference(inicio).inDays + 1 > 62) {
      throw const _MockError(400, 'El rango no puede superar 62 días');
    }
    if (fin.isAfter(BusinessClock.today())) {
      throw const _MockError(400, 'No se pueden consultar fechas futuras');
    }
    return (inicio, fin);
  }

  static int _min(ClockTime t) => t.hour * 60 + t.minute;
  static String _hhmm(ClockTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  static ClockTime _mas(ClockTime t, int minutos) {
    final m = _min(t) + minutos;
    return ClockTime(hour: m ~/ 60, minute: m % 60);
  }

  /// Instante UTC (ISO con Z) de una hora de pared de Bolivia.
  static String _instante(DateTime dia, ClockTime t) => DateTime.utc(
    dia.year,
    dia.month,
    dia.day,
    t.hour,
    t.minute,
  ).subtract(BusinessClock.utcOffset).toIso8601String();

  /// Marcas (entrada, salida) por tramo para un día laborable; `null` si
  /// aún no se registró (solo ocurre hoy).
  List<(ClockTime?, ClockTime?)> _marcasDelDia(DateTime dia) {
    final semilla = dia.day + dia.month * 31;
    final atraso = semilla % 6 == 2 ? 10 + semilla % 7 : 0;
    final esHoy = Dates.isSameDay(dia, BusinessClock.today());
    final ahora = _min(ClockTime.fromDateTime(BusinessClock.now()));
    ClockTime? marca(ClockTime t) => (!esHoy || _min(t) <= ahora) ? t : null;

    return [
      for (final (i, (_, ini, fin)) in _tramos.indexed)
        (
          marca(
            _mas(
              ini,
              i == 0
                  ? (atraso > 0 ? atraso : -(semilla % 5) - 1)
                  : -(semilla % 2),
            ),
          ),
          marca(_mas(fin, (semilla + i) % 4)),
        ),
    ];
  }

  Map<String, dynamic> _dia(DateTime dia) {
    final fecha = BusinessClock.formatDate(dia);
    if (dia.weekday >= DateTime.saturday) {
      return {
        'fecha': fecha,
        'estado': 'DIA_LIBRE',
        'horarioNombre': null,
        'entradaEsperada': null,
        'salidaEsperada': null,
        'entradaRegistrada': null,
        'salidaRegistrada': null,
        'minutosExigibles': null,
        'minutosTrabajados': null,
        'minutosAtraso': null,
        'minutosSalidaAnticipada': null,
        'minutosJustificados': null,
        'cantidadMarcaciones': 0,
        'detalleTramos': <Object>[],
        'observaciones': ['Día libre'],
      };
    }

    final marcas = _marcasDelDia(dia);
    final esHoy = Dates.isSameDay(dia, BusinessClock.today());
    var trabajados = 0;
    var atrasoTotal = 0;
    var cantidad = 0;
    final tramos = <Map<String, dynamic>>[];
    for (final (i, (nombre, ini, fin)) in _tramos.indexed) {
      final (ent, sal) = marcas[i];
      if (ent != null) cantidad++;
      if (sal != null) cantidad++;
      final atraso = ent == null ? 0 : (_min(ent) - _min(ini)).clamp(0, 999);
      final hecho = (ent != null && sal != null)
          ? (_min(sal) < _min(fin) ? _min(sal) : _min(fin)) -
                (_min(ent) > _min(ini) ? _min(ent) : _min(ini))
          : 0;
      trabajados += hecho;
      atrasoTotal += atraso;
      tramos.add({
        'numeroTramo': i + 1,
        'nombreTramo': nombre,
        'horaInicioEsperada': _hhmm(ini),
        'horaFinEsperada': _hhmm(fin),
        'entradaRegistrada': ent == null ? null : _hhmm(ent),
        'salidaRegistrada': sal == null ? null : _hhmm(sal),
        'minutosEsperados': _min(fin) - _min(ini),
        'minutosTrabajados': hecho,
        'minutosAtraso': atraso,
        'minutosSalidaAnticipada': 0,
        'estado': (ent == null || sal == null)
            ? 'INCOMPLETO'
            : (atraso > 0 ? 'CON_ATRASO' : 'COMPLETO'),
      });
    }

    final exigibles = _tramos.fold<int>(
      0,
      (t, e) => t + _min(e.$3) - _min(e.$2),
    );
    final primera = marcas.first.$1;
    final ultima = marcas.last.$2;
    return {
      'fecha': fecha,
      'estado': esHoy
          ? 'EN_CURSO'
          : (atrasoTotal > 0 ? 'CON_ATRASO' : 'COMPLETA'),
      'horarioNombre': _horario,
      'entradaEsperada': '${_hhmm(_tramos.first.$2)}:00',
      'salidaEsperada': '${_hhmm(_tramos.last.$3)}:00',
      'entradaRegistrada': primera == null ? null : _instante(dia, primera),
      'salidaRegistrada': ultima == null ? null : _instante(dia, ultima),
      'minutosExigibles': exigibles,
      'minutosTrabajados': esHoy ? null : trabajados,
      'minutosAtraso': atrasoTotal,
      'minutosSalidaAnticipada': 0,
      'minutosJustificados': 0,
      'cantidadMarcaciones': cantidad,
      'detalleTramos': tramos,
      'observaciones': [
        if (atrasoTotal > 0) 'Atraso de $atrasoTotal minutos',
        if (esHoy) 'Jornada en curso',
      ],
    };
  }

  Iterable<DateTime> _fechas(DateTime a, DateTime b) sync* {
    for (var d = a; !d.isAfter(b); d = DateTime(d.year, d.month, d.day + 1)) {
      yield d;
    }
  }

  Map<String, dynamic> _reporte((DateTime, DateTime) periodo) {
    final (inicio, fin) = periodo;
    final dias = _fechas(inicio, fin).map(_dia).toList();
    int contar(bool Function(Map<String, dynamic>) f) => dias.where(f).length;
    final finalizados = dias.where(
      (d) => d['estado'] == 'COMPLETA' || d['estado'] == 'CON_ATRASO',
    );
    final exigibles = finalizados.length;
    final trabajados = finalizados.fold<int>(
      0,
      (t, d) => t + (d['minutosTrabajados'] as int),
    );
    final atraso = finalizados.fold<int>(
      0,
      (t, d) => t + (d['minutosAtraso'] as int),
    );
    final conAtraso = contar((d) => d['estado'] == 'CON_ATRASO');
    const empleado = {
      'id': _empleadoId,
      'nombre': 'Mariana',
      'apellido': 'García',
      'ci': '1234567',
    };
    return {
      'fechaInicio': BusinessClock.formatDate(inicio),
      'fechaFin': BusinessClock.formatDate(fin),
      'diasPeriodo': dias.length,
      'empleado': empleado,
      'resumen': {
        'empleadoId': _empleadoId,
        'nombre': 'Mariana',
        'apellido': 'García',
        'ci': '1234567',
        'diasExigibles': exigibles,
        'diasSinMarcacion': 0,
        'diasMarcacionIncompleta': 0,
        'diasConAtraso': conAtraso,
        'cantidadAtrasos': conAtraso,
        'minutosAtraso': atraso,
        'minutosTrabajados': trabajados,
        'diasSinCalcular': 0,
        'diasSinHorario': 0,
        'diasEnCurso': contar((d) => d['estado'] == 'EN_CURSO'),
        'diasNoLaborables': contar((d) => d['estado'] == 'DIA_LIBRE'),
        'promedioMinutosDiarios': exigibles == 0
            ? null
            : trabajados / exigibles,
      },
      'dias': dias,
      'controlAsistencia': true,
      'dispositivoVinculado': true,
    };
  }

  Map<String, dynamic> _marcaciones(Map<String, String> q) {
    final (inicio, fin) = _periodo(q);
    final page = int.tryParse(q['page'] ?? '1') ?? 1;
    final limit = int.tryParse(q['limit'] ?? '30') ?? 30;
    if (page < 1 || limit < 1 || limit > 100) {
      throw const _MockError(400, 'page o limit inválidos');
    }
    final todas = <Map<String, dynamic>>[];
    for (final dia in _fechas(inicio, fin)) {
      if (dia.weekday >= DateTime.saturday) continue;
      for (final (ent, sal) in _marcasDelDia(dia)) {
        for (final t in [ent, sal]) {
          if (t != null) {
            todas.add({
              'fechaMarcacion': _instante(dia, t),
              'dispositivo': 'Recepción',
            });
          }
        }
      }
    }
    final desc = todas.reversed.toList();
    final totalPages = (desc.length / limit).ceil();
    return {
      'data': desc.skip((page - 1) * limit).take(limit).toList(),
      'total': desc.length,
      'page': page,
      'limit': limit,
      'totalPages': totalPages,
    };
  }

  // ── Vacaciones ───────────────────────────────────────────────────────────

  DateTime get _hoy => BusinessClock.today();
  String _fecha(DateTime d) => BusinessClock.formatDate(d);
  DateTime _dias(int n) => DateTime(_hoy.year, _hoy.month, _hoy.day + n);

  void _sembrarVacaciones() {
    final adquisicion = DateTime(_hoy.year, 1, 1);
    final gozada = _dias(-52);
    _movimientos.addAll([
      {
        'id': 91,
        'tipo': 'VACACION_GOZADA',
        'dias': -1,
        'saldoAnterior': 14,
        'saldoPosterior': 13,
        'fechaEfectiva': _fecha(gozada),
        'motivo': 'Consumo por solicitud #18',
        'registradoPor': 'Recursos Humanos',
        'fechaCreacion': '${_fecha(gozada)}T14:00:00.000Z',
        'movimientoReversadoId': null,
        'revertido': false,
        'puedeReversar': false,
      },
      {
        'id': 90,
        'tipo': 'ADQUISICION',
        'dias': 14,
        'saldoAnterior': 0,
        'saldoPosterior': 14,
        'fechaEfectiva': _fecha(adquisicion),
        'motivo': 'Adquisición anual de vacaciones',
        'registradoPor': 'RRHH',
        'fechaCreacion': '${_fecha(adquisicion)}T12:00:00.000Z',
        'movimientoReversadoId': null,
        'revertido': false,
        'puedeReversar': false,
      },
    ]);

    final anulada = _dias(-140);
    _solicitudes.addAll([
      _nuevaSolicitud(
        id: 12,
        estado: 'ANULADA',
        dias: [
          _detalle(anulada, 'COMPLETA'),
          _detalle(
            DateTime(anulada.year, anulada.month, anulada.day + 1),
            'COMPLETA',
          ),
        ],
        motivo: 'Viaje familiar',
        creacion: _dias(-160),
      )..addAll({
        'motivoResolucion': 'Cambio de planes',
        'resueltoPor': 'Mariana García',
        'fechaResolucion': '${_fecha(_dias(-150))}T13:30:00.000Z',
      }),
      _nuevaSolicitud(
        id: 18,
        estado: 'APROBADA',
        dias: [_detalle(gozada, 'COMPLETA')],
        motivo: 'Trámite personal',
        creacion: _dias(-60),
      )..addAll({
        'resueltoPor': 'Recursos Humanos',
        'fechaResolucion': '${_fecha(_dias(-58))}T15:00:00.000Z',
        'movimientoId': 91,
      }),
      _nuevaSolicitud(
        id: 25,
        estado: 'PENDIENTE',
        dias: [_detalle(_dias(20), 'COMPLETA'), _detalle(_dias(21), 'MANANA')],
        motivo: 'Descanso anual',
        creacion: _dias(-1),
      ),
    ]);
  }

  Map<String, dynamic> _detalle(DateTime fecha, String jornada) => {
    'id': _siguienteDetalle++,
    'fecha': _fecha(fecha),
    'cantidad': jornada == 'COMPLETA' ? 1 : 0.5,
    'jornada': jornada,
  };

  Map<String, dynamic> _nuevaSolicitud({
    required int id,
    required String estado,
    required List<Map<String, dynamic>> dias,
    required String? motivo,
    required DateTime creacion,
  }) {
    dias.sort((a, b) => (a['fecha'] as String).compareTo(b['fecha'] as String));
    return {
      'id': id,
      'cuentaId': 3,
      'empleadoId': _empleadoId,
      'empleadoNombre': 'Mariana García',
      'departamentoId': 4,
      'departamento': 'Contabilidad',
      'tipoVacacionId': 1,
      'tipoVacacionCodigo': 'VA',
      'tipoVacacionNombre': 'Vacación anual',
      'descuentaSaldo': true,
      'origen': 'SOLICITADA',
      'estado': estado,
      'cantidadDias': dias.fold<num>(0, (t, d) => t + (d['cantidad'] as num)),
      'fechaDesde': dias.first['fecha'],
      'fechaHasta': dias.last['fecha'],
      'motivoSolicitud': motivo,
      'motivoResolucion': null,
      'resueltoPor': null,
      'fechaResolucion': null,
      'movimientoId': null,
      'reprogramadaDesdeId': null,
      'reprogramadaAId': null,
      'fechaCreacion': '${_fecha(creacion)}T15:00:00.000Z',
      'dias': dias,
    };
  }

  Map<String, dynamic> _cuenta() {
    final saldo = _movimientos.fold<num>(0, (t, m) => t + (m['dias'] as num));
    final adquirido = _movimientos
        .where((m) => m['tipo'] == 'ADQUISICION')
        .fold<num>(0, (t, m) => t + (m['dias'] as num));
    final consumido = adquirido - saldo;
    return {
      'saldo': {
        'cuentaId': 3,
        'empleadoId': _empleadoId,
        'empleadoNombre': 'Mariana García',
        'saldo': saldo,
        'saldoNegativo': saldo < 0,
        'deudaAnticipada': saldo < 0 ? -saldo : 0,
        'totalAdquirido': adquirido,
        'totalAjustes': saldo - adquirido,
        'periodos': [
          {
            'periodoId': 80,
            'aniversario': 1,
            'fechaAdquisicion': _fecha(DateTime(_hoy.year, 1, 1)),
            'diasOtorgados': adquirido,
            'diasConsumidos': consumido,
            'diasDisponibles': saldo,
          },
        ],
        'movimientos': _movimientos,
      },
    };
  }

  /// Valida el body `{dias, motivo}` y devuelve los detalles.
  List<Map<String, dynamic>> _validarDias(
    Map<String, dynamic> body, {
    int? ignorarId,
    bool motivoObligatorio = false,
  }) {
    final dias = (body['dias'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>();
    if (dias.isEmpty) {
      throw const _MockError(400, 'Debes seleccionar al menos un día');
    }
    final motivo = body['motivo'] as String?;
    if ((motivoObligatorio && motivo == null) ||
        (motivo != null && (motivo.trim().length < 3 || motivo.length > 500))) {
      throw const _MockError(
        400,
        'El motivo debe tener entre 3 y 500 caracteres',
      );
    }
    final fechas = dias.map((d) => d['fecha'] as String).toList();
    if (fechas.toSet().length != fechas.length) {
      throw const _MockError(400, 'No se puede repetir una fecha');
    }
    for (final d in dias) {
      final cantidad = d['cantidad'] as num;
      final jornada = d['jornada'];
      final ok =
          (cantidad == 1 && jornada == 'COMPLETA') ||
          (cantidad == 0.5 && (jornada == 'MANANA' || jornada == 'TARDE'));
      if (!ok) {
        throw const _MockError(
          400,
          'Una jornada completa vale 1 dia y una media jornada vale 0,5 dias',
        );
      }
    }
    final ocupadas = <String>{
      for (final s in _solicitudes)
        if (s['id'] != ignorarId &&
            (s['estado'] == 'PENDIENTE' || s['estado'] == 'APROBADA'))
          for (final d in s['dias'] as List<dynamic>)
            (d as Map)['fecha'] as String,
    };
    if (fechas.any(ocupadas.contains)) {
      throw const _MockError(
        409,
        'Ya existe una solicitud pendiente o aprobada en una fecha seleccionada',
      );
    }
    return [
      for (final d in dias)
        _detalle(
          BusinessClock.parseDate(d['fecha'] as String),
          d['jornada'] as String,
        ),
    ];
  }

  Map<String, dynamic> _propia(int id) {
    for (final s in _solicitudes) {
      if (s['id'] == id) return s;
    }
    throw const _MockError(404, 'La solicitud no existe');
  }

  void _verificarNoIniciada(Map<String, dynamic> s) {
    if (!_hoy.isBefore(BusinessClock.parseDate(s['fechaDesde'] as String))) {
      throw const _MockError(403, 'La vacación ya inició');
    }
  }

  Map<String, dynamic> _crear(Map<String, dynamic> body) {
    final dias = _validarDias(body);
    final s = _nuevaSolicitud(
      id: _siguienteSolicitud++,
      estado: 'PENDIENTE',
      dias: dias,
      motivo: body['motivo'] as String?,
      creacion: _hoy,
    );
    _solicitudes.add(s);
    return s;
  }

  Map<String, dynamic> _editar(int id, Map<String, dynamic> body) {
    final s = _propia(id);
    if (s['estado'] != 'PENDIENTE') {
      throw const _MockError(409, 'La solicitud ya no permite modificaciones');
    }
    _verificarNoIniciada(s);
    final dias = _validarDias(body, ignorarId: id);
    final nueva = _nuevaSolicitud(
      id: id,
      estado: 'PENDIENTE',
      dias: dias,
      motivo: body['motivo'] as String?,
      creacion: _hoy,
    )..['fechaCreacion'] = s['fechaCreacion'];
    s
      ..clear()
      ..addAll(nueva);
    return s;
  }

  Map<String, dynamic> _anular(int id, Map<String, dynamic> body) {
    final s = _propia(id);
    final motivo = '${body['motivo'] ?? ''}'.trim();
    if (motivo.length < 3 || motivo.length > 500) {
      throw const _MockError(
        400,
        'El motivo debe tener entre 3 y 500 caracteres',
      );
    }
    if (s['estado'] != 'PENDIENTE' && s['estado'] != 'APROBADA') {
      throw const _MockError(409, 'La solicitud ya no permite modificaciones');
    }
    _verificarNoIniciada(s);
    s.addAll({
      'estado': 'ANULADA',
      'motivoResolucion': motivo,
      'resueltoPor': 'Mariana García',
      'fechaResolucion': DateTime.now().toUtc().toIso8601String(),
    });
    return s;
  }

  Map<String, dynamic> _reprogramar(int id, Map<String, dynamic> body) {
    final s = _propia(id);
    if (s['estado'] != 'PENDIENTE' && s['estado'] != 'APROBADA') {
      throw const _MockError(409, 'La solicitud ya no permite modificaciones');
    }
    _verificarNoIniciada(s);
    final dias = _validarDias(body, ignorarId: id, motivoObligatorio: true);
    final nueva = _nuevaSolicitud(
      id: _siguienteSolicitud++,
      estado: 'PENDIENTE',
      dias: dias,
      motivo: body['motivo'] as String?,
      creacion: _hoy,
    )..['reprogramadaDesdeId'] = id;
    s.addAll({
      'estado': 'REPROGRAMADA',
      'reprogramadaAId': nueva['id'],
      'motivoResolucion': body['motivo'],
      'resueltoPor': 'Mariana García',
      'fechaResolucion': DateTime.now().toUtc().toIso8601String(),
    });
    _solicitudes.add(nueva);
    return nueva;
  }

  // ── Utilidades ───────────────────────────────────────────────────────────

  static ApiResponse _json(Object body, [int status = 200]) =>
      ApiResponse(status, jsonEncode(body));

  static ApiResponse _error(int status, String message) => ApiResponse(
    status,
    jsonEncode({
      'message': message,
      'error': switch (status) {
        400 => 'Bad Request',
        401 => 'Unauthorized',
        403 => 'Forbidden',
        404 => 'Not Found',
        409 => 'Conflict',
        _ => 'Error',
      },
      'statusCode': status,
    }),
  );
}

class _MockError implements Exception {
  const _MockError(this.status, this.message);

  final int status;
  final String message;
}
