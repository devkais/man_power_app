import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/utils/clock_time.dart';

import 'fake_server_clock.dart';

export 'fake_server_clock.dart';

part 'fake_auth.dart';
part 'fake_marcacion.dart';

/// Latencia simulada de red.
const fakeLatency = Duration(milliseconds: 350);

/// La prueba puede omitir el procesamiento o retener su respuesta ya generada.
typedef Intercepcion = FutureOr<ApiResponse> Function(
  ApiResponse Function() procesar,
);

/// Transporte de pruebas en memoria. No reenvía peticiones a la red.
class FakeApiBackend implements ApiTransport {
  FakeApiBackend({
    this.latency = fakeLatency,
    FakeServerClock? reloj,
    this.dispositivoVinculado = true,
    this.vigenciaMarcacionMovil,
  }) : reloj = reloj ?? FakeServerClock();

  final Duration latency;
  final FakeServerClock reloj;

  /// Si hay un reloj biométrico asociado al empleado. Sin él no hay marcas
  /// del reloj, pero sí puede haberlas del celular.
  final bool dispositivoVinculado;

  /// Fecha (día de Bolivia) desde la cual RRHH hace valer las marcas del
  /// celular en la jornada. Antes se guardan y salen en el historial, pero no
  /// entran en `detalleTramos`. `null` = vigente desde siempre.
  DateTime? vigenciaMarcacionMovil;
  late final auth = FakeAuth(reloj);
  final _empleados = <int, _DatosEmpleado>{};
  final _marcas = <int, FakeMarcacion>{};
  final _planes = <(String, String), Queue<Intercepcion>>{};

  FakeMarcacion marcacion(int empleadoId) =>
      _marcas.putIfAbsent(empleadoId, () => FakeMarcacion(reloj, empleadoId));

  _DatosEmpleado _datos(Map<String, dynamic> usuario) {
    final id = usuario['empleadoId'];
    if (id is! int) {
      throw const _MockError(
        403,
        'Tu usuario no está vinculado a un empleado. Comunícate con Recursos Humanos.',
        code: 'EMPLEADO_NO_VINCULADO',
      );
    }
    return _empleados.putIfAbsent(
      id,
      () => _DatosEmpleado(
        usuario,
        marcacion(id),
        dispositivoVinculado,
        () => vigenciaMarcacionMovil,
      ),
    );
  }

  /// Simula la decisión de RRHH sobre una solicitud de la cuenta indicada.
  void resolverSolicitud(
    int id,
    String estado, {
    String username = 'mgarcia',
  }) => _datos(auth.perfil(username)).resolverSolicitud(id, estado);

  /// Permite ensayar reintentos consecutivos de esta consulta.
  bool fallarSolicitudes = false;

  /// Se consume una vez, en orden de llegada para este método y ruta.
  /// Para perder la respuesta después de guardar, llamar primero a procesar().
  void interceptarSiguiente(String metodo, String ruta, Intercepcion accion) =>
      (_planes[(metodo, ruta)] ??= Queue()).add(accion);

  @override
  Future<ApiResponse> send(ApiRequest r) async {
    final cola = _planes[(r.method, r.path)];
    final accion = cola == null || cola.isEmpty ? null : cola.removeFirst();
    await Future<void>.delayed(latency);
    if (accion == null) return _procesar(r);
    return accion(() => _procesar(r));
  }

  ApiResponse _procesar(ApiRequest r) {
    final ApiResponse res;
    try {
      res = _route(r);
    } on _MockError catch (e) {
      return _fechar(e.respuesta());
    }
    return _fechar(res);
  }

  ApiResponse _fechar(ApiResponse res) => ApiResponse(
    res.statusCode,
    res.body,
    {'date': HttpDate.format(reloj.nowUtc), ...res.headers},
  );

  ApiResponse _route(ApiRequest r) {
    if (r.body != null && r.body is! Map<String, dynamic>) {
      throw const _MockError(400, 'El cuerpo debe ser un objeto JSON');
    }
    final body = (r.body as Map<String, dynamic>?) ?? const {};
    final ruta = (r.method, r.path);
    if (ruta == ('POST', '/auth/login')) return auth.login(body);
    final sesion = auth.autenticar(r);
    if (r.body != null &&
        (r.method == 'GET' ||
            const {
              '/auth/refresh',
              '/auth/logout',
              '/movil/marcacion/desafio',
            }.contains(r.path))) {
      throw const _MockError(400, 'Esta operación no admite cuerpo');
    }
    switch (ruta) {
      case ('GET', '/auth/me'):
        return _json(sesion.usuario);
      case ('POST', '/auth/refresh'):
        return auth.renovar(sesion);
      case ('POST', '/auth/logout'):
        auth.cerrar(sesion);
        return const ApiResponse(204);
    }

    final usuario = sesion.usuario;
    final equipo = sesion.installationId;
    // Se comprueba antes que el empleado (orden del contrato).
    if (r.path.startsWith('/movil/') && equipo == null) throw _equipoRequerido;
    final datos = _datos(usuario);
    if (r.path.startsWith('/movil/')) {
      switch (ruta) {
        case ('GET', '/movil/marcacion/contexto'):
          return datos.movil.contexto(datos.ultimaMarca);
        case ('POST', '/movil/marcacion/desafio'):
          return datos.movil.desafio(equipo!);
        case ('POST', '/movil/marcaciones'):
          return datos.movil.registrar(equipo!, body);
      }
    }
    void exigir(String permiso) {
      if (!(usuario['permisos'] as List).contains(
        'vacaciones.personales.$permiso',
      )) {
        throw const _MockError(403, 'Permiso insuficiente');
      }
    }

    switch (ruta) {
      case ('GET', '/mis-asistencias'):
        return _json(datos._reporte(datos._periodo(r.query)));
      case ('GET', '/mis-asistencias/marcaciones'):
        return _json(datos._marcaciones(r.query));
      case ('GET', '/vacaciones/mi-cuenta'):
        exigir('ver');
        return _json(datos._cuenta());
      case ('GET', '/vacaciones/mis-solicitudes'):
        exigir('ver');
        if (fallarSolicitudes) throw const _MockError(500, 'Error interno');
        return _json(datos._solicitudes.reversed.toList());
      case ('POST', '/vacaciones/solicitudes'):
        exigir('crear');
        return _json(datos._crear(body), 201);
    }
    final m = RegExp(
      r'^/vacaciones/mis-solicitudes/(\d+)(/anular|/reprogramar)?$',
    ).firstMatch(r.path);
    if (m != null) {
      final id = int.parse(m.group(1)!);
      switch ((r.method, m.group(2))) {
        case ('PATCH', null):
          exigir('editar');
          return _json(datos._editar(id, body));
        case ('POST', '/anular'):
          exigir('anular');
          return _json(datos._anular(id, body), 201);
        case ('POST', '/reprogramar'):
          exigir('programar');
          return _json(datos._reprogramar(id, body), 201);
      }
    }
    throw _MockError(404, 'Cannot ${r.method} ${r.path}');
  }
}

/// Marcas computadas de una jornada: (hora, fuente) de la entrada y la salida
/// de cada tramo, y cuántas marcas cuentan en total.
class _MarcasDia {
  const _MarcasDia(this.pares, this.cantidad);

  final List<((ClockTime?, String?), (ClockTime?, String?))> pares;
  final int cantidad;
}

/// Cada empleado conserva sus datos entre sesiones. Nunca se selecciona
/// por una variable global de «último login» ni por un ID de la petición.
class _DatosEmpleado {
  _DatosEmpleado(
    Map<String, dynamic> usuario,
    this.movil,
    this.dispositivoVinculado,
    this._vigenciaMovil,
  ) : _empleadoId = usuario['empleadoId'] as int,
      _cuentaId = usuario['id'] as int,
      _nombre = usuario['nombre'] as String,
      _apellido = usuario['apellido'] as String {
    _sembrarVacaciones();
  }

  final FakeMarcacion movil;
  final bool dispositivoVinculado;
  final DateTime? Function() _vigenciaMovil;
  FakeServerClock get reloj => movil.reloj;
  final int _empleadoId;
  final int _cuentaId;
  final String _nombre;
  final String _apellido;
  String get _nombreCompleto => '$_nombre $_apellido';

  final List<Map<String, dynamic>> _solicitudes = [];
  final List<Map<String, dynamic>> _movimientos = [];
  int _siguienteSolicitud = 26;
  int _siguienteDetalle = 400;

  void resolverSolicitud(int id, String estado) {
    final s = _propia(id);
    s['estado'] = estado;
    s['resueltoPor'] = 'Recursos Humanos';
    s['fechaResolucion'] = reloj.nowUtc.toIso8601String();
  }

  // ── Asistencias ──────────────────────────────────────────────────────────

  static const _horario = 'Jornada administrativa';
  static const _tramos = [
    ('Mañana', ClockTime(hour: 7, minute: 30), ClockTime(hour: 12, minute: 0)),
    ('Tarde', ClockTime(hour: 13, minute: 0), ClockTime(hour: 16, minute: 30)),
  ];

  (DateTime, DateTime) _periodo(
    Map<String, String> q, {
    bool paginada = false,
  }) {
    _soloCampos(q, {
      'fechaInicio',
      'fechaFin',
      if (paginada) ...['page', 'limit'],
    });
    final a = q['fechaInicio'];
    final b = q['fechaFin'];
    if (a == null || b == null) {
      throw const _MockError(400, 'fechaInicio y fechaFin son obligatorias');
    }
    final inicio = _parseFecha(a);
    final fin = _parseFecha(b);
    if (fin.isBefore(inicio)) {
      throw const _MockError(400, 'El rango de fechas está invertido');
    }
    if (fin.difference(inicio).inDays + 1 > 62) {
      throw const _MockError(400, 'El rango no puede superar 62 días');
    }
    if (fin.isAfter(reloj.hoy)) {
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
  static String _instante(DateTime dia, ClockTime t) =>
      FakeServerClock.instante(dia, t.hour, t.minute).toIso8601String();

  /// Marcas (entrada, salida) por tramo para un día laborable; `null` si
  /// aún no se registró (solo ocurre hoy).
  List<(ClockTime?, ClockTime?)> _biometricas(DateTime dia) {
    if (!dispositivoVinculado) return [for (final _ in _tramos) (null, null)];
    final semilla = dia.day + dia.month * 31;
    final atraso = semilla % 6 == 2 ? 10 + semilla % 7 : 0;
    final esHoy = dia == reloj.hoy;
    final ahora = _min(ClockTime.fromDateTime(reloj.ahora));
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

  /// Marcas que ManPower computa en la jornada de [dia]: las del reloj y las
  /// del celular `VALIDA` o `APROBADA` desde la vigencia (nunca `PENDIENTE` ni
  /// `RECHAZADA`). Las repetidas en 15 minutos cuentan como una: la más
  /// temprana si es entrada, la más tardía si es salida. Se ordenan por hora y
  /// se reparten de dos en dos entre los tramos; si hay más de las que caben, solo cuentan en `cantidad`.
  _MarcasDia _marcasDelDia(DateTime dia) {
    final todas = <(ClockTime, String)>[];
    for (final (ent, sal) in _biometricas(dia)) {
      if (ent != null) todas.add((ent, 'BIOMETRICO'));
      if (sal != null) todas.add((sal, 'BIOMETRICO'));
    }
    final vigencia = _vigenciaMovil();
    if (vigencia == null || !dia.isBefore(vigencia)) {
      for (final m in _moviles(dia, dia)) {
        if (m['estado'] != 'VALIDA' && m['estado'] != 'APROBADA') continue;
        final local = DateTime.parse(m['fechaMarcacion'] as String)
            .add(const Duration(hours: -4));
        todas.add((ClockTime(hour: local.hour, minute: local.minute), 'MOVIL'));
      }
    }
    todas.sort((a, b) => _min(a.$1).compareTo(_min(b.$1)));
    final grupos = <List<(ClockTime, String)>>[];
    for (final m in todas) {
      if (grupos.isNotEmpty && _min(m.$1) - _min(grupos.last.first.$1) <= 15) {
        grupos.last.add(m);
      } else {
        grupos.add([m]);
      }
    }
    (ClockTime?, String?) en(int i) {
      if (i >= grupos.length) return (null, null);
      final m = i.isEven ? grupos[i].first : grupos[i].last;
      return (m.$1, m.$2);
    }

    return _MarcasDia([
      for (var t = 0; t < _tramos.length; t++) (en(t * 2), en(t * 2 + 1)),
    ], todas.length);
  }

  Map<String, dynamic> _dia(DateTime dia) {
    final fecha = _fecha(dia);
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

    final delDia = _marcasDelDia(dia);
    final marcas = delDia.pares;
    final esHoy = dia == reloj.hoy;
    var trabajados = 0;
    var atrasoTotal = 0;
    final cantidad = delDia.cantidad;
    final tramos = <Map<String, dynamic>>[];
    for (final (i, (nombre, ini, fin)) in _tramos.indexed) {
      final ((ent, entFuente), (sal, salFuente)) = marcas[i];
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
        'entradaFuente': entFuente,
        'salidaFuente': salFuente,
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
    final primera = marcas.first.$1.$1;
    final ultima = marcas.last.$2.$1;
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
    for (
      var d = a;
      !d.isAfter(b);
      d = DateTime.utc(d.year, d.month, d.day + 1)
    ) {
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
    final empleado = {
      'id': _empleadoId,
      'nombre': _nombre,
      'apellido': _apellido,
      'ci': 'CI-$_empleadoId',
    };
    return {
      'fechaInicio': _fecha(inicio),
      'fechaFin': _fecha(fin),
      'diasPeriodo': dias.length,
      'empleado': empleado,
      'resumen': {
        'empleadoId': _empleadoId,
        'nombre': _nombre,
        'apellido': _apellido,
        'ci': 'CI-$_empleadoId',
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
      'dispositivoVinculado': dispositivoVinculado,
      'marcasPendientes': _moviles(
        inicio,
        fin,
      ).where((m) => m['estado'] == 'PENDIENTE').length,
    };
  }

  Iterable<Map<String, dynamic>> _moviles(DateTime inicio, DateTime fin) {
    final desde = FakeServerClock.instante(inicio);
    final hasta = FakeServerClock.instante(fin.add(const Duration(days: 1)));
    return movil.registros.where((m) {
      final instante = DateTime.parse(m['fechaMarcacion'] as String);
      return !instante.isBefore(desde) && instante.isBefore(hasta);
    });
  }

  List<Map<String, dynamic>> _historial(DateTime inicio, DateTime fin) {
    final todas = _moviles(inicio, fin).toList();
    for (final dia in _fechas(inicio, fin)) {
      if (dia.weekday >= DateTime.saturday) continue;
      for (final (ent, sal) in _biometricas(dia)) {
        for (final t in [ent, sal]) {
          if (t != null) {
            todas.add({
              'fechaMarcacion': _instante(dia, t),
              'fuente': 'BIOMETRICO',
              'dispositivo': 'Recepción',
              'sucursal': null,
              'estado': null,
              'motivos': <String>[],
            });
          }
        }
      }
    }
    return todas..sort(
      (a, b) =>
          DateTime.parse(b['fechaMarcacion'] as String)
              .compareTo(DateTime.parse(a['fechaMarcacion'] as String)),
    );
  }

  Map<String, dynamic>? get ultimaMarca {
    final m = _historial(_hoy, _hoy).firstOrNull;
    if (m == null) return null;
    return {
      for (final k in ['fechaMarcacion', 'fuente', 'estado']) k: m[k],
    };
  }

  Map<String, dynamic> _marcaciones(Map<String, String> q) {
    final (inicio, fin) = _periodo(q, paginada: true);
    final page = int.tryParse(q['page'] ?? '1');
    final limit = int.tryParse(q['limit'] ?? '30');
    if (page == null || limit == null || page < 1 || limit < 1 || limit > 100) {
      throw const _MockError(400, 'page o limit inválidos');
    }
    final desc = _historial(inicio, fin);
    return {
      'data': desc.skip((page - 1) * limit).take(limit).toList(),
      'total': desc.length,
      'page': page,
      'limit': limit,
      'totalPages': (desc.length / limit).ceil(),
    };
  }

  // ── Vacaciones ───────────────────────────────────────────────────────────

  DateTime get _hoy => reloj.hoy;
  String _fecha(DateTime d) => d.toIso8601String().substring(0, 10);

  DateTime _parseFecha(String texto) {
    final fecha = DateTime.tryParse('${texto}T00:00:00Z');
    if (fecha == null || _fecha(fecha) != texto) {
      throw const _MockError(400, 'Fecha inválida');
    }
    return fecha;
  }

  DateTime _dias(int n) => DateTime.utc(_hoy.year, _hoy.month, _hoy.day + n);

  void _sembrarVacaciones() {
    final adquisicion = DateTime.utc(_hoy.year, 1, 1);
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
            DateTime.utc(anulada.year, anulada.month, anulada.day + 1),
            'COMPLETA',
          ),
        ],
        motivo: 'Viaje familiar',
        creacion: _dias(-160),
      )..addAll({
        'motivoResolucion': 'Cambio de planes',
        'resueltoPor': _nombreCompleto,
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
    DateTime? creacion,
  }) {
    dias.sort((a, b) => (a['fecha'] as String).compareTo(b['fecha'] as String));
    return {
      'id': id,
      'cuentaId': _cuentaId,
      'empleadoId': _empleadoId,
      'empleadoNombre': _nombreCompleto,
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
      'fechaCreacion': creacion == null
          ? reloj.nowUtc.toIso8601String()
          : '${_fecha(creacion)}T15:00:00.000Z',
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
        'cuentaId': _cuentaId,
        'empleadoId': _empleadoId,
        'empleadoNombre': _nombreCompleto,
        'saldo': saldo,
        'saldoNegativo': saldo < 0,
        'deudaAnticipada': saldo < 0 ? -saldo : 0,
        'totalAdquirido': adquirido,
        'totalAjustes': saldo - adquirido,
        'periodos': [
          {
            'periodoId': 80,
            'aniversario': 1,
            'fechaAdquisicion': _fecha(DateTime.utc(_hoy.year, 1, 1)),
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
    _soloCampos(body, {'dias', 'motivo'});
    final lista = body['dias'];
    if (lista is! List || lista.isEmpty || lista.length > 366) {
      throw const _MockError(400, 'Selecciona entre 1 y 366 días');
    }
    final dias = <Map<String, dynamic>>[];
    for (final (i, dia) in lista.indexed) {
      if (dia is! Map<String, dynamic> ||
          dia['fecha'] is! String ||
          dia['cantidad'] is! num) {
        throw const _MockError(400, 'Detalle de solicitud inválido');
      }
      _soloCampos(dia, {'fecha', 'cantidad', 'jornada'}, prefijo: 'dias.$i.');
      _parseFecha(dia['fecha'] as String);
      dias.add(dia);
    }
    if (body.containsKey('motivo') && body['motivo'] is! String) {
      throw const _MockError(400, 'Motivo inválido');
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
        _detalle(_parseFecha(d['fecha'] as String), d['jornada'] as String),
    ];
  }

  Map<String, dynamic> _propia(int id) {
    for (final s in _solicitudes) {
      if (s['id'] == id) return s;
    }
    throw const _MockError(404, 'La solicitud no existe');
  }

  void _verificarNoIniciada(Map<String, dynamic> s) {
    if (!_hoy.isBefore(_parseFecha(s['fechaDesde'] as String))) {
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
    final nueva =
        _nuevaSolicitud(
            id: id,
            estado: 'PENDIENTE',
            dias: dias,
            motivo: body['motivo'] as String?,
          )
          ..['fechaCreacion'] = s['fechaCreacion']
          ..['reprogramadaDesdeId'] = s['reprogramadaDesdeId'];
    s
      ..clear()
      ..addAll(nueva);
    return s;
  }

  Map<String, dynamic> _anular(int id, Map<String, dynamic> body) {
    final s = _propia(id);
    _soloCampos(body, {'motivo'});
    final motivo = body['motivo'] is String
        ? (body['motivo'] as String).trim()
        : '';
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
      'resueltoPor': _nombreCompleto,
      'fechaResolucion': reloj.nowUtc.toIso8601String(),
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
    )..['reprogramadaDesdeId'] = id;
    s.addAll({
      'estado': 'REPROGRAMADA',
      'reprogramadaAId': nueva['id'],
      'motivoResolucion': body['motivo'],
      'resueltoPor': _nombreCompleto,
      'fechaResolucion': reloj.nowUtc.toIso8601String(),
    });
    _solicitudes.add(nueva);
    return nueva;
  }
}

bool _uuidV4(Object? value) =>
    value is String &&
    RegExp(
      r'^[\da-f]{8}-[\da-f]{4}-4[\da-f]{3}-[89ab][\da-f]{3}-[\da-f]{12}$',
      caseSensitive: false,
    ).hasMatch(value);

bool _base64(String valor) {
  try {
    return base64Decode(valor).isNotEmpty;
  } on FormatException {
    return false;
  }
}

const _equipoRequerido = _MockError(
  403,
  'Esta acción solo está disponible desde la app móvil con un celular aprobado.',
  code: 'EQUIPO_REQUERIDO',
);

/// 400 con `fieldErrors` si algún campo no es válido.
void _exigirCampos(Map<String, bool> validos) {
  final errores = {
    for (final MapEntry(:key, :value) in validos.entries)
      if (!value) key: 'El campo $key no es válido',
  };
  if (errores.isNotEmpty) {
    throw _MockError(
      400,
      'Revisa los campos marcados del formulario',
      fieldErrors: errores,
    );
  }
}

void _soloCampos(
  Map<String, dynamic> datos,
  Set<String> permitidos, {
  String prefijo = '',
}) {
  final errores = {
    for (final clave in datos.keys)
      if (!permitidos.contains(clave))
        '$prefijo$clave': 'property $clave should not exist',
  };
  if (errores.isNotEmpty) {
    throw _MockError(
      400,
      'Revisa los campos marcados del formulario',
      fieldErrors: errores,
    );
  }
}

ApiResponse _json(Object body, [int status = 200]) =>
    ApiResponse(status, jsonEncode(body));

class _MockError implements Exception {
  const _MockError(this.status, this.message, {this.code, this.fieldErrors});

  final int status;
  final String message;
  final String? code;
  final Map<String, String>? fieldErrors;

  ApiResponse respuesta() => _json({
    'message': message,
    if (fieldErrors != null)
      'fieldErrors': fieldErrors
    else ...{
      'statusCode': status,
      if (code != null)
        'code': code
      else
        'error': switch (status) {
          400 => 'Bad Request',
          401 => 'Unauthorized',
          403 => 'Forbidden',
          404 => 'Not Found',
          409 => 'Conflict',
          _ => 'Error',
        },
    },
  }, status);
}
