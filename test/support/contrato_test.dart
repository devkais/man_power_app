import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/auth/public/domain.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';

// Las rutas corresponden a los contratos locales de ManPower. Push queda
// pospuesto porque esta entrega no integra Firebase.
const operaciones = <(String, String, String, int)>[
  ('POST', '/auth/login', 'activa', 200),
  ('POST', '/auth/refresh', 'activa', 200),
  ('GET', '/auth/me', 'activa', 200),
  ('POST', '/auth/logout', 'activa', 204),
  ('PUT', '/equipos-moviles/me/push', 'pospuesta', 204),
  ('GET', '/movil/marcacion/contexto', 'activa', 200),
  ('POST', '/movil/marcacion/desafio', 'activa', 201),
  ('POST', '/movil/marcaciones', 'activa', 201),
  ('GET', '/mis-asistencias', 'activa', 200),
  ('GET', '/mis-asistencias/marcaciones', 'activa', 200),
  ('GET', '/vacaciones/mi-cuenta', 'activa', 200),
  ('GET', '/vacaciones/mis-solicitudes', 'activa', 200),
  ('POST', '/vacaciones/solicitudes', 'activa', 201),
  ('PATCH', '/vacaciones/mis-solicitudes/:id', 'activa', 200),
  ('POST', '/vacaciones/mis-solicitudes/:id/anular', 'activa', 201),
  ('POST', '/vacaciones/mis-solicitudes/:id/reprogramar', 'activa', 201),
];

// Datos ficticios. Reconstruidos a partir de los campos y reglas documentados,
// salvo contexto, desafío, marcas y marcaciones mixtas, adaptados de ejemplos
// completos del contrato móvil con identificadores y valores ficticios.
final campos = <String, List<String>>{
  'auth/login_aprobado': ['accessToken', 'user', 'usuario', 'message'],
  'auth/login_pendiente': ['statusCode', 'code', 'message'],
  'auth/login_bloqueado': ['statusCode', 'code', 'message'],
  'auth/refresh': ['accessToken', 'user', 'usuario'],
  'auth/perfil': [
    'id',
    'nombre',
    'apellido',
    'username',
    'email',
    'rol',
    'estado',
    'empleadoId',
    'roles',
    'permisos',
    'equipoMovilId',
  ],
  'asistencias/reporte_original': [
    'fechaInicio',
    'fechaFin',
    'diasPeriodo',
    'empleado',
    'controlAsistencia',
    'dispositivoVinculado',
    'resumen',
    'dias',
  ],
  'asistencias/reporte_actualizado': [
    'fechaInicio',
    'fechaFin',
    'diasPeriodo',
    'empleado',
    'controlAsistencia',
    'dispositivoVinculado',
    'marcasPendientes',
    'resumen',
    'dias',
  ],
  'asistencias/marcaciones_mixtas': [
    'data',
    'total',
    'page',
    'limit',
    'totalPages',
  ],
  'asistencias/marcaciones_estados': [
    'data',
    'total',
    'page',
    'limit',
    'totalPages',
  ],
  'asistencias/marcaciones_vacias': [
    'data',
    'total',
    'page',
    'limit',
    'totalPages',
  ],
  'marcacion_movil/contexto': [
    'horaServidor',
    'habilitada',
    'geocercas',
    'biometriaRequerida',
    'horarioHoy',
    'ultimaMarca',
  ],
  'marcacion_movil/desafio': ['nonce', 'expiraEn'],
  'marcacion_movil/peticion': [
    'nonce',
    'installationId',
    'latitud',
    'longitud',
    'precisionMetros',
    'fechaHoraTelefono',
    'ubicacionSimulada',
    'tokenIntegridad',
    'verificacionBiometrica',
    'firma',
  ],
  for (final n in ['valida', 'pendiente', 'rechazada'])
    'marcacion_movil/$n': [
      'id',
      'estado',
      'fechaMarcacion',
      'sucursal',
      'sucursalId',
      'distanciaMetros',
      'radioMetros',
      'motivos',
      'mensaje',
    ],
  'vacaciones/cuenta': ['saldo'],
  'vacaciones/solicitudes': [],
  'vacaciones/edicion': ['id', 'estado', 'dias', 'cantidadDias'],
  'vacaciones/anulacion': ['id', 'estado', 'dias', 'cantidadDias'],
  'vacaciones/reprogramacion': ['id', 'estado', 'dias', 'cantidadDias'],
};

dynamic leer(String nombre) =>
    jsonDecode(File('test/support/contrato/$nombre.json').readAsStringSync());

void main() {
  test('inventario de operaciones', () {
    expect(operaciones, hasLength(16));
    expect(operaciones.map((o) => (o.$1, o.$2)).toSet(), hasLength(16));
    expect(operaciones.where((o) => o.$3 == 'activa'), hasLength(15));
    expect(operaciones.map((o) => o.$4).toSet(), {200, 201, 204});
    expect(
      operaciones.singleWhere((o) => o.$2 == '/vacaciones/solicitudes').$4,
      201,
    );
    expect(operaciones.where((o) => o.$3 == 'pospuesta').single, (
      'PUT',
      '/equipos-moviles/me/push',
      'pospuesta',
      204,
    ));
  });

  test('todos los fixtures están inventariados', () {
    final archivos = Directory('test/support/contrato')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.json'))
        .map(
          (f) => f.path
              .replaceAll('\\', '/')
              .split('/contrato/')
              .last
              .replaceFirst(RegExp(r'\.json$'), ''),
        );
    expect(archivos.toSet(), campos.keys.toSet());
  });

  for (final entrada in campos.entries) {
    test('lectura y campos de ${entrada.key}', () {
      final dato = leer(entrada.key);
      if (entrada.key == 'vacaciones/solicitudes') {
        expect(dato, isA<List<dynamic>>());
        expect(dato, isNotEmpty);
      } else {
        expect(dato, isA<Map<String, dynamic>>());
        expect((dato as Map<String, dynamic>).keys, containsAll(entrada.value));
      }
    });
  }

  test('sesiones y errores', () {
    final perfil = leer('auth/perfil') as Map<String, dynamic>;
    for (final nombre in ['login_aprobado', 'refresh']) {
      final sesion = leer('auth/$nombre') as Map<String, dynamic>;
      expect(sesion['accessToken'], isNotEmpty);
      expect(sesion['user'], perfil);
      expect(sesion['usuario'], perfil);
      expect(
        Usuario.fromJson(sesion['user'] as Map<String, dynamic>).empleadoId,
        118,
      );
    }
    expect(leer('auth/login_pendiente')['code'], 'EQUIPO_PENDIENTE');
    expect(leer('auth/login_bloqueado')['code'], 'EQUIPO_BLOQUEADO');
    expect(
      Usuario.fromJson(perfil).permisos,
      contains('vacaciones.personales.ver'),
    );
  });

  test('reportes y páginas de marcas', () {
    final original = ReporteAsistencias.fromJson(
      leer('asistencias/reporte_original') as Map<String, dynamic>,
    );
    final actualizado =
        leer('asistencias/reporte_actualizado') as Map<String, dynamic>;
    final dia =
        (actualizado['dias'] as List<dynamic>).single as Map<String, dynamic>;
    final tramo =
        (dia['detalleTramos'] as List<dynamic>).single as Map<String, dynamic>;
    expect(actualizado['marcasPendientes'], 0);
    expect(
      (actualizado['resumen'] as Map<String, dynamic>).keys,
      isNot(contains(anyOf('empleadoId', 'nombre', 'apellido', 'ci'))),
    );
    expect(tramo['entradaFuente'], 'MANUAL');
    expect(tramo['salidaFuente'], 'BIOMETRICO');
    for (final campo in ['entradaRegistrada', 'salidaRegistrada']) {
      expect(DateTime.parse(tramo[campo] as String).isUtc, isTrue);
      expect(tramo[campo], dia[campo]);
    }
    final viejo = leer('asistencias/reporte_original') as Map<String, dynamic>;
    expect(viejo.containsKey('marcasPendientes'), isFalse);
    final tramoViejo =
        (viejo['dias'] as List<dynamic>).single['detalleTramos'].single
            as Map<String, dynamic>;
    expect(tramoViejo.containsKey('entradaFuente'), isFalse);
    expect(tramoViejo.containsKey('salidaFuente'), isFalse);
    expect(original.dias.single.estado, EstadoAsistencia.conAtraso);
    expect(dia['estado'], 'COMPLETA');
    expect(original.dias.single.tramos.single.minutosTrabajados, 235);
    expect(actualizado['resumen']['minutosTrabajados'], 240);
    for (final n in [
      'marcaciones_mixtas',
      'marcaciones_estados',
      'marcaciones_vacias',
    ]) {
      final json = leer('asistencias/$n') as Map<String, dynamic>;
      final pagina = PaginaMarcaciones.fromJson(json);
      expect(pagina.total, pagina.data.length);
      expect(pagina.totalPages, pagina.total == 0 ? 0 : 1);
    }
    final marcas =
        leer('asistencias/marcaciones_mixtas')['data'] as List<dynamic>;
    expect(marcas.map((m) => m['fuente']), ['MOVIL', 'BIOMETRICO']);
    expect(
      DateTime.parse(marcas.first['fechaMarcacion'] as String)
          .isAfter(DateTime.parse(marcas.last['fechaMarcacion'] as String)),
      isTrue,
    );
  });

  test('marcaciones con todos los estados móviles y la del reloj', () {
    final pagina = PaginaMarcaciones.fromJson(
      leer('asistencias/marcaciones_estados') as Map<String, dynamic>,
    );
    expect(pagina.data.map((m) => m.fuente), [
      FuenteMarca.movil,
      FuenteMarca.biometrico,
      FuenteMarca.movil,
      FuenteMarca.movil,
    ]);
    expect(pagina.data.map((m) => m.estado), [
      EstadoMarca.valida,
      null,
      EstadoMarca.aprobada,
      EstadoMarca.rechazada,
    ]);
    expect(pagina.data.map((m) => m.candidataParaEstimacion), [
      true,
      true,
      true,
      false,
    ]);
    expect(pagina.data[1].instante.millisecond, 345);
  });

  test('contexto, desafío y resultados móviles', () {
    final contexto = leer('marcacion_movil/contexto') as Map<String, dynamic>;
    expect(contexto['habilitada'], isTrue);
    expect(contexto['biometriaRequerida'], 'NINGUNA');
    final horario = (contexto['horarioHoy'] as List<dynamic>).single;
    expect(horario['horaInicio'], '08:00');
    expect(horario['horaFin'], '12:00');
    expect(contexto['ultimaMarca']['fuente'], 'MOVIL');
    expect(contexto['ultimaMarca']['estado'], 'VALIDA');
    expect(
      DateTime.parse(contexto['ultimaMarca']['fechaMarcacion'] as String).isUtc,
      isTrue,
    );
    final ids = <String>{};
    final cerca =
        (contexto['geocercas'] as List<dynamic>).single as Map<String, dynamic>;
    expect(
      cerca.keys,
      containsAll([
        'sucursalId',
        'nombre',
        'latitud',
        'longitud',
        'radioMetros',
        'precisionMaximaMetros',
      ]),
    );
    final desafio = leer('marcacion_movil/desafio') as Map<String, dynamic>;
    expect(desafio['nonce'], isNotEmpty);
    expect(DateTime.parse(desafio['expiraEn'] as String).isUtc, isTrue);
    for (final par in [
      ('valida', 'VALIDA'),
      ('pendiente', 'PENDIENTE'),
      ('rechazada', 'RECHAZADA'),
    ]) {
      final marca = leer('marcacion_movil/${par.$1}') as Map<String, dynamic>;
      expect(marca['estado'], par.$2);
      expect(marca['sucursalId'], cerca['sucursalId']);
      expect(marca['radioMetros'], cerca['radioMetros']);
      expect(ids.add(marca['id'] as String), isTrue);
      expect(
        marca['motivos'],
        {
          'VALIDA': [],
          'PENDIENTE': ['PRECISION_BAJA'],
          'RECHAZADA': ['FUERA_DE_RADIO'],
        }[par.$2],
      );
      expect(
        marca['mensaje'],
        {
          'VALIDA': 'Marca registrada a las 07:58',
          'PENDIENTE': 'Marca enviada a revisión',
          'RECHAZADA': 'No se registró: estás a 420 m de Sucursal Centro',
        }[par.$2],
      );
    }
  });

  test('cuenta y solicitudes de vacaciones', () {
    final cuenta = CuentaVacaciones.fromJson(
      leer('vacaciones/cuenta') as Map<String, dynamic>,
    );
    expect(cuenta.saldo, cuenta.periodos.single.diasDisponibles);
    expect(cuenta.movimientos.single.saldoPosterior, cuenta.saldo);
    final solicitudes = leer('vacaciones/solicitudes') as List<dynamic>;
    for (final raw in [
      ...solicitudes,
      leer('vacaciones/edicion'),
      leer('vacaciones/anulacion'),
      leer('vacaciones/reprogramacion'),
    ]) {
      final solicitud = SolicitudVacaciones.fromJson(
        raw as Map<String, dynamic>,
      );
      expect(solicitud.cuentaId, cuenta.cuentaId);
      expect(solicitud.empleadoId, cuenta.empleadoId);
      expect(totalDias(solicitud.dias), solicitud.cantidadDias);
      expect(solicitud.dias.first.fecha, solicitud.fechaDesde);
      expect(solicitud.dias.last.fecha, solicitud.fechaHasta);
      expect(
        (raw['dias'] as List<dynamic>)
            .map((d) => d['cantidad'])
            .reduce((a, b) => (a as num) + (b as num)),
        solicitud.cantidadDias,
      );
    }
    expect(leer('vacaciones/edicion')['estado'], 'PENDIENTE');
    expect(leer('vacaciones/anulacion')['estado'], 'ANULADA');
    final nueva = leer('vacaciones/reprogramacion') as Map<String, dynamic>;
    final historial = leer('vacaciones/solicitudes') as List<dynamic>;
    final anterior = historial.last as Map<String, dynamic>;
    expect(historial.first, nueva);
    expect(nueva['id'], 26);
    expect(nueva['estado'], 'PENDIENTE');
    expect(nueva['reprogramadaDesdeId'], anterior['id']);
    expect(nueva['reprogramadaAId'], isNull);
    expect(anterior['id'], 25);
    expect(anterior['estado'], 'REPROGRAMADA');
    expect(anterior['reprogramadaAId'], nueva['id']);
  });
}
