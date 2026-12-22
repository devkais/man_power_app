import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/features/vacaciones/data/api_vacaciones_repository.dart';
import 'package:man_power_app/features/vacaciones/domain/vacaciones.dart';

import '../../support/fake_api_backend.dart';

void main() {
  setUp(() {
    // Martes 8 dic 2026, 11:00 en Bolivia.
    BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 8, 15);
  });

  group('diasDelRango', () {
    test('omite sábados y domingos', () {
      // Vie 11 → mar 15 dic: 11, 14 y 15 (media jornada el último).
      final dias = diasDelRango(
        DateTime(2026, 12, 11),
        DateTime(2026, 12, 15),
        jornadaUltimoDia: JornadaVacacion.manana,
      );
      expect(dias.map((d) => d.fecha.day), [11, 14, 15]);
      expect(dias.last.jornada, JornadaVacacion.manana);
      expect(totalDias(dias), 2.5);
    });

    test('todos completos salvo la jornada del último día', () {
      final dias = diasDelRango(
        DateTime(2026, 12, 28),
        DateTime(2026, 12, 29),
        jornadaUltimoDia: JornadaVacacion.manana,
      );
      expect(dias, hasLength(2));
      expect(dias.first.toJson(), {
        'fecha': '2026-12-28',
        'cantidad': 1,
        'jornada': 'COMPLETA',
      });
      expect(dias.last.toJson(), {
        'fecha': '2026-12-29',
        'cantidad': 0.5,
        'jornada': 'MANANA',
      });
      expect(totalDias(dias), 1.5);
    });

    test('cruza meses y rechaza rangos invertidos', () {
      // Mié 30 dic → sáb 2 ene: el sábado no cuenta.
      expect(
        diasDelRango(DateTime(2026, 12, 30), DateTime(2027, 1, 2)),
        hasLength(3),
      );
      expect(
        diasDelRango(DateTime(2026, 12, 10), DateTime(2026, 12, 9)),
        isEmpty,
      );
    });
  });

  test('parsea la solicitud del contrato (instantes en hora de Bolivia)', () {
    final s = SolicitudVacaciones.fromJson({
      'id': 25,
      'cuentaId': 3,
      'empleadoId': 8,
      'empleadoNombre': 'Ana Pérez',
      'departamentoId': 4,
      'departamento': 'Operaciones',
      'tipoVacacionId': 1,
      'tipoVacacionCodigo': 'VA',
      'tipoVacacionNombre': 'Vacación anual',
      'descuentaSaldo': true,
      'origen': 'SOLICITADA',
      'estado': 'PENDIENTE',
      'cantidadDias': 1.5,
      'fechaDesde': '2030-01-07',
      'fechaHasta': '2030-01-08',
      'motivoSolicitud': 'Descanso anual',
      'motivoResolucion': null,
      'resueltoPor': null,
      'fechaResolucion': null,
      'movimientoId': null,
      'reprogramadaDesdeId': null,
      'reprogramadaAId': null,
      'fechaCreacion': '2026-12-08T15:00:00.000Z',
      'dias': [
        {
          'id': 101,
          'fecha': '2030-01-07',
          'cantidad': 1,
          'jornada': 'COMPLETA',
        },
        {
          'id': 102,
          'fecha': '2030-01-08',
          'cantidad': 0.5,
          'jornada': 'MANANA',
        },
      ],
    });
    expect(s.estado, EstadoSolicitud.pendiente);
    expect(s.cantidadDias, 1.5);
    expect(s.fechaCreacion, DateTime(2026, 12, 8, 11));
    expect(s.dias.last.jornada, JornadaVacacion.manana);
    final hoy = BusinessClock.today();
    expect(s.puedeEditarse(hoy), isTrue);
    expect(s.puedeAnularse(hoy), isTrue);
    expect(s.diasComprometidos, 1.5);
  });

  group('ApiVacacionesRepository contra el backend simulado', () {
    late ApiVacacionesRepository repo;

    setUp(() async {
      final backend = FakeApiBackend(latency: Duration.zero);
      String? token;
      final api = ApiClient(transport: backend, token: () => token);
      final login = await api.post(
        '/auth/login',
        body: {'username': 'mgarcia', 'password': 'secreto'},
        auth: false,
      ) as Map<String, dynamic>;
      token = login['accessToken'] as String;
      repo = ApiVacacionesRepository(api);
    });

    test('cuenta y solicitudes', () async {
      final cuenta = await repo.obtenerCuenta();
      expect(cuenta!.totalAdquirido, 14);
      expect(cuenta.saldo, 13);
      final solicitudes = await repo.obtenerSolicitudes();
      expect(solicitudes.map((s) => s.id), [25, 18, 12]);
      final saldo = SaldoVacaciones(cuenta: cuenta, pendientes: 1.5);
      expect(saldo.disponibles, 11.5);
    });

    test('crear, solapamiento 409, editar, reprogramar y anular', () async {
      final dias = diasDelRango(DateTime(2027, 2, 1), DateTime(2027, 2, 2));
      final creada = await repo.solicitarVacaciones(
        dias: dias,
        motivo: 'Viaje',
      );
      expect(creada.estado, EstadoSolicitud.pendiente);
      expect(creada.cantidadDias, 2);

      await expectLater(
        repo.solicitarVacaciones(dias: dias),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having((e) => e.message, 'message', contains('Ya existe')),
        ),
      );

      final editada = await repo.editarSolicitud(
        creada.id,
        dias: diasDelRango(
          DateTime(2027, 2, 3),
          DateTime(2027, 2, 3),
          jornadaUltimoDia: JornadaVacacion.tarde,
        ),
      );
      expect(editada.id, creada.id);
      expect(editada.cantidadDias, 0.5);

      final nueva = await repo.reprogramarSolicitud(
        creada.id,
        dias: diasDelRango(DateTime(2027, 3, 1), DateTime(2027, 3, 1)),
        motivo: 'Cambio de fechas',
      );
      expect(nueva.reprogramadaDesdeId, creada.id);
      final original = (await repo.obtenerSolicitudes()).firstWhere(
        (s) => s.id == creada.id,
      );
      expect(original.estado, EstadoSolicitud.reprogramada);
      expect(original.reprogramadaAId, nueva.id);

      final anulada = await repo.anularSolicitud(nueva.id, motivo: 'Ya no');
      expect(anulada.estado, EstadoSolicitud.anulada);
      expect(anulada.motivoResolucion, 'Ya no');
    });

    test('anular exige motivo de 3 caracteres', () async {
      await expectLater(
        repo.anularSolicitud(25, motivo: 'no'),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 's', 400)),
      );
    });
  });
}
