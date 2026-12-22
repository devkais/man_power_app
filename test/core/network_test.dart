import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';

/// Transporte que devuelve siempre la misma respuesta y guarda la petición.
class _FakeTransport implements ApiTransport {
  _FakeTransport(this.response);

  final ApiResponse response;
  ApiRequest? last;

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    last = request;
    return response;
  }
}

void main() {
  group('ApiException', () {
    test('error de negocio', () {
      final e = ApiException.fromResponse(
        409,
        '{"message":"Ya existe una solicitud","error":"Conflict","statusCode":409}',
      );
      expect(e.message, 'Ya existe una solicitud');
      expect(e.statusCode, 409);
    });

    test('validación con fieldErrors y message en arreglo', () {
      final e = ApiException.fromResponse(
        400,
        '{"message":"Revisa los campos marcados del formulario",'
        '"fieldErrors":{"motivo":"motivo must be longer than or equal to 3 characters"}}',
      );
      expect(e.fieldErrors.keys, ['motivo']);
      expect(e.message, contains('Revisa los campos'));
      expect(
        ApiException.fromResponse(400, '{"message":["a","b"]}').message,
        'a\nb',
      );
    });

    test('429 y 5xx usan mensajes propios', () {
      expect(ApiException.fromResponse(429, '').message, contains('intentos'));
      expect(
        ApiException.fromResponse(503, '<html>').message,
        contains('disponible'),
      );
    });
  });

  group('ApiClient', () {
    test('envía Bearer y cabeceras; 204 devuelve null', () async {
      final t = _FakeTransport(const ApiResponse(204));
      final api = ApiClient(transport: t, token: () => 'abc');
      expect(await api.post('/auth/logout'), isNull);
      expect(t.last!.headers['Authorization'], 'Bearer abc');
      expect(t.last!.headers['Accept'], 'application/json');
      expect(t.last!.headers.containsKey('Content-Type'), isFalse);
    });

    test('401 con token avisa que la sesión expiró; el login no', () async {
      var expirada = 0;
      final t = _FakeTransport(
        const ApiResponse(401, '{"message":"Unauthorized","statusCode":401}'),
      );
      final api = ApiClient(
        transport: t,
        token: () => 'abc',
        onAuthError: (error, {tokenUsado}) {
          expect(tokenUsado, 'abc');
          expirada++;
        },
      );
      await expectLater(api.get('/auth/me'), throwsA(isA<ApiException>()));
      expect(expirada, 1);
      await expectLater(
        api.post('/auth/login', body: const {}, auth: false),
        throwsA(isA<ApiException>()),
      );
      expect(expirada, 1);
    });
  });

  test('parsea /mis-asistencias del contrato con horas de Bolivia', () {
    const json = '''
{"fechaInicio":"2026-12-01","fechaFin":"2026-12-01","diasPeriodo":1,
 "empleado":{"id":8,"nombre":"Ana","apellido":"Pérez","ci":"1234567"},
 "resumen":{"empleadoId":8,"nombre":"Ana","apellido":"Pérez","ci":"1234567",
  "diasExigibles":1,"diasSinMarcacion":0,"diasMarcacionIncompleta":0,
  "diasConAtraso":1,"cantidadAtrasos":1,"minutosAtraso":10,"minutosTrabajados":470,
  "diasSinCalcular":0,"diasSinHorario":0,"diasEnCurso":0,"diasNoLaborables":0,
  "promedioMinutosDiarios":null},
 "dias":[{"fecha":"2026-12-01","estado":"CON_ATRASO","horarioNombre":"Jornada administrativa",
  "entradaEsperada":"08:00:00","salidaEsperada":"17:00:00",
  "entradaRegistrada":"2026-12-01T12:10:00.000Z","salidaRegistrada":"2026-12-01T21:00:00.000Z",
  "minutosExigibles":480,"minutosTrabajados":470,"minutosAtraso":10,
  "minutosSalidaAnticipada":0,"minutosJustificados":0,"cantidadMarcaciones":4,
  "detalleTramos":[{"numeroTramo":1,"nombreTramo":"Mañana","horaInicioEsperada":"08:00",
   "horaFinEsperada":"12:00","entradaRegistrada":"08:10","salidaRegistrada":"12:00",
   "minutosEsperados":240,"minutosTrabajados":230,"minutosAtraso":10,
   "minutosSalidaAnticipada":0,"estado":"CON_ATRASO"}],
  "observaciones":["Atraso de 10 minutos"]},
  {"fecha":"2026-12-02","estado":"SIN_CALCULAR","horarioNombre":null,"entradaEsperada":null,
   "salidaEsperada":null,"entradaRegistrada":null,"salidaRegistrada":null,
   "minutosExigibles":null,"minutosTrabajados":null,"minutosAtraso":null,
   "minutosSalidaAnticipada":null,"minutosJustificados":null,"cantidadMarcaciones":null,
   "detalleTramos":[],"observaciones":[]}],
 "controlAsistencia":true,"dispositivoVinculado":true}''';
    final r = ReporteAsistencias.fromJson(
      jsonDecode(json) as Map<String, dynamic>,
    );
    final dia = r.dias.first;
    expect(dia.estado, EstadoAsistencia.conAtraso);
    expect(
      dia.entradaRegistrada,
      DateTime(2026, 12, 1, 8, 10),
    ); // 12:10Z → 08:10 BO
    expect(dia.tramos.single.minutosAtraso, 10);
    expect(r.resumen.promedioMinutosDiarios, isNull);
    // SIN_CALCULAR conserva null (no se convierte en 0 ni en ausencia).
    expect(r.dias.last.estado, EstadoAsistencia.sinCalcular);
    expect(r.dias.last.minutosTrabajados, isNull);
    expect(BusinessClock.formatDate(DateTime(2026, 1, 5)), '2026-01-05');
  });
}
