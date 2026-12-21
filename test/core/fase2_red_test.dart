import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/business_day.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';

class _Respuesta implements ApiTransport {
  _Respuesta(this.res);
  final ApiResponse res;
  @override
  Future<ApiResponse> send(ApiRequest request) async => res;
}

DiaAsistencia _dia(
  String fecha,
  String estado, {
  int? exigibles,
  int? marcas,
  String? horario,
}) => DiaAsistencia.fromJson({
  'fecha': fecha,
  'estado': estado,
  'horarioNombre': horario,
  'minutosExigibles': exigibles,
  'cantidadMarcaciones': marcas,
  'detalleTramos': const <Object>[],
  'observaciones': const <Object>[],
});

void main() {
  group('Retry-After y reintentos', () {
    test('lee Retry-After en segundos o como fecha HTTP', () {
      expect(ApiException.parseRetryAfter('12'), const Duration(seconds: 12));
      expect(
        ApiException.parseRetryAfter(
          'Wed, 09 Dec 2026 15:00:30 GMT',
          ahora: DateTime.utc(2026, 12, 9, 15),
        ),
        const Duration(seconds: 30),
      );
      expect(ApiException.parseRetryAfter(null), isNull);
      expect(ApiException.parseRetryAfter('pronto'), isNull);
    });

    test('un 429 conserva la espera del servidor y la muestra', () async {
      final api = ApiClient(
        transport: _Respuesta(
          const ApiResponse(429, '{"statusCode":429}', {'retry-after': '20'}),
        ),
        token: () => 'abc',
      );
      try {
        await api.get('/vacaciones/mi-cuenta');
        fail('debió fallar');
      } on ApiException catch (e) {
        expect(e.retryAfter, const Duration(seconds: 20));
        expect(e.message, contains('20 segundos'));
      }
    });

    test('solo se reintentan fallos recuperables, pocas veces', () {
      const red = NetworkException();
      expect(reintentoLectura(0, red), const Duration(seconds: 1));
      expect(reintentoLectura(1, red), const Duration(seconds: 2));
      expect(reintentoLectura(2, red), isNull);
      expect(
        reintentoLectura(0, const ApiException('x', statusCode: 503)),
        isNotNull,
      );
      for (final permanente in [400, 401, 403, 404, 409]) {
        expect(
          reintentoLectura(0, ApiException('x', statusCode: permanente)),
          isNull,
        );
      }
      expect(
        reintentoLectura(
          0,
          const ApiException(
            'x',
            statusCode: 429,
            retryAfter: Duration(seconds: 5),
          ),
        ),
        const Duration(seconds: 5),
      );
      expect(
        reintentoLectura(0, const ApiException('x', statusCode: 429)),
        isNull,
      );
    });

    test(
      'el plazo es total: una respuesta colgada vence una sola vez',
      () async {
        final t = HttpApiTransport(
          baseUrl: 'https://test.local/api',
          client: MockClient((_) => Completer<http.Response>().future),
          timeout: const Duration(milliseconds: 50),
        );
        final reloj = Stopwatch()..start();
        await expectLater(
          t.send(const ApiRequest(method: 'GET', path: '/auth/me')),
          throwsA(isA<TimeoutException>()),
        );
        expect(reloj.elapsedMilliseconds, lessThan(1000));
      },
    );
  });

  group('Asistencias', () {
    test('fines de semana visibles solo si hay algo que ver', () {
      // Martes: siempre.
      expect(_dia('2026-12-08', 'DIA_LIBRE').visibleEnListas, isTrue);
      // Sábado libre: oculto.
      expect(_dia('2026-12-12', 'DIA_LIBRE').visibleEnListas, isFalse);
      // Sábado exigible sin marcas (ausencia): visible.
      expect(
        _dia(
          '2026-12-12',
          'AUSENCIA',
          exigibles: 240,
          marcas: 0,
        ).visibleEnListas,
        isTrue,
      );
      // Sábado con marcas: visible.
      expect(
        _dia('2026-12-12', 'SIN_HORARIO', marcas: 2).visibleEnListas,
        isTrue,
      );
      // Sábado con horario y cálculo pendiente: visible.
      expect(
        _dia('2026-12-12', 'PENDIENTE', horario: 'Sábados').visibleEnListas,
        isTrue,
      );
    });

    test('el día de negocio avanza y los periodos se recalculan', () {
      BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 9, 3, 59); // 23:59 BO
      final container = ProviderContainer(retry: reintentoLectura);
      addTearDown(container.dispose);
      expect(
        container.read(periodoMesActualProvider).fin,
        DateTime(2026, 12, 8),
      );

      BusinessClock.nowUtc = () => DateTime.utc(2026, 12, 9, 4, 1); // 00:01 BO
      container.read(businessDayProvider.notifier).check();
      expect(
        container.read(periodoMesActualProvider).fin,
        DateTime(2026, 12, 9),
      );
      expect(
        container.read(periodoRecienteProvider).fin,
        DateTime(2026, 12, 9),
      );
    });
  });
}
