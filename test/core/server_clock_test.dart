import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/network/api_client.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/utils/business_clock.dart';
import 'package:man_power_app/core/utils/server_clock.dart';

import '../support/reloj_negocio.dart';

const _ms = Duration(milliseconds: 1);

class _Transporte implements ApiTransport {
  _Transporte(this.res);
  final ApiResponse res;
  @override
  Future<ApiResponse> send(ApiRequest request) async => res;
}

void main() {
  late RelojDePrueba tel;
  late ServerClock reloj;

  /// Servidor: martes 8 de diciembre de 2026, 15:00 UTC (11:00 en Bolivia).
  final servidor = DateTime.utc(2026, 12, 8, 15);

  setUp(() {
    tel = RelojDePrueba.instalar();
    reloj = tel.reloj;
  });

  bool aceptar(
    DateTime utc, {
    Duration latencia = Duration.zero,
    ServerTimeSource origen = ServerTimeSource.httpDate,
  }) => reloj.acceptSample(serverUtc: utc, latency: latencia, source: origen);

  group('ServerClock', () {
    test('sin referencia usa la hora del teléfono y lo indica', () {
      expect(reloj.synchronized, isFalse);
      expect(reloj.nowUtc(), tel.telefono);
      expect(reloj.offset, isNull);
      expect(BusinessClock.synchronized, isFalse);
    });

    test('teléfono adelantado 10 minutos: manda la hora del servidor', () {
      tel.cambiarHoraTelefono(const Duration(minutes: 10));
      expect(aceptar(servidor), isTrue);
      expect(reloj.synchronized, isTrue);
      expect(reloj.nowUtc(), servidor);
      expect(reloj.offset, const Duration(minutes: -10));
      expect(BusinessClock.now(), DateTime(2026, 12, 8, 11));

      tel.avanzar(const Duration(minutes: 5));
      expect(reloj.nowUtc(), servidor.add(const Duration(minutes: 5)));
      expect(BusinessClock.now(), DateTime(2026, 12, 8, 11, 5));
      // La hora real del teléfono sigue disponible para `fechaHoraTelefono`.
      expect(BusinessClock.deviceNowUtc(), tel.telefono);
      expect(BusinessClock.deviceNowUtc(), isNot(BusinessClock.nowUtc()));
    });

    test('teléfono atrasado dos horas: el día de negocio es el correcto', () {
      // Servidor: 00:30 del miércoles 9 en Bolivia. Teléfono: 22:30 del martes.
      final real = DateTime.utc(2026, 12, 9, 4, 30);
      tel.cambiarHoraTelefono(
        real.subtract(const Duration(hours: 2)).difference(tel.telefono),
      );
      expect(BusinessClock.now(), DateTime(2026, 12, 8, 22, 30));
      expect(BusinessClock.today(), DateTime(2026, 12, 8));
      aceptar(real);
      expect(BusinessClock.now(), DateTime(2026, 12, 9, 0, 30));
      expect(BusinessClock.today(), DateTime(2026, 12, 9));
      expect(reloj.offset, const Duration(hours: 2));
    });

    test('la zona del teléfono no cambia la hora de negocio', () {
      // El mismo instante, expresado con distintos desfases, da la misma hora.
      for (final iso in [
        '2026-12-08T11:00:00-04:00',
        '2026-12-08T15:00:00Z',
        '2026-12-09T00:00:00+09:00',
        '2026-12-08T06:00:00-09:00',
      ]) {
        expect(BusinessClock.fromInstant(iso), DateTime(2026, 12, 8, 11));
      }
      aceptar(DateTime.parse('2026-12-09T00:00:00+09:00'));
      expect(BusinessClock.now(), DateTime(2026, 12, 8, 11));
    });

    test('un instante sin zona es un error, no la hora del teléfono', () {
      for (final iso in [
        '2026-12-08T15:00:00',
        '2026-12-08 15:00',
        '2026-12-08',
      ]) {
        expect(
          () => BusinessClock.fromInstant(iso),
          throwsFormatException,
          reason: iso,
        );
      }
      expect(BusinessClock.fromInstantOrNull(null), isNull);
    });

    test('latencia alta, negativa o muestra tardía se descartan', () {
      expect(aceptar(servidor, latencia: const Duration(seconds: 3)), isFalse);
      expect(aceptar(servidor, latencia: -_ms), isFalse);
      expect(reloj.synchronized, isFalse);
      expect(aceptar(servidor, latencia: const Duration(seconds: 2)), isTrue);
    });

    test('respuestas invertidas: la tardía no sustituye a la más nueva', () {
      // A sale en t=0 y tarda 1,5 s. B sale en t=0,2 s y llega en 0,3 s.
      tel.avanzar(const Duration(milliseconds: 300));
      expect(
        aceptar(
          servidor.add(const Duration(milliseconds: 300)),
          latencia: const Duration(milliseconds: 100),
        ),
        isTrue,
      );
      tel.avanzar(const Duration(milliseconds: 1200));
      // Llega A (enviada en t=0, antes que B), con la hora que tenía.
      final rechazada = aceptar(
        servidor.add(const Duration(milliseconds: 750)),
        latencia: const Duration(milliseconds: 1500),
      );
      expect(rechazada, isFalse);
      // La referencia de B (+0,3 s, y medio viaje de 0,1 s) sigue vigente.
      expect(reloj.nowUtc(), servidor.add(const Duration(milliseconds: 1550)));
    });

    test('una cabecera Date no pisa una referencia reciente de contexto', () {
      expect(aceptar(servidor, origen: ServerTimeSource.context), isTrue);
      tel.avanzar(const Duration(minutes: 1));
      expect(
        aceptar(
          servidor.add(const Duration(minutes: 1, seconds: 1)),
          origen: ServerTimeSource.httpDate,
        ),
        isFalse,
      );
      expect(reloj.source, ServerTimeSource.context);
      // Pasada la ventana, la cabecera sí actualiza.
      tel.avanzar(const Duration(minutes: 10));
      expect(
        aceptar(
          servidor.add(const Duration(minutes: 11)),
          origen: ServerTimeSource.httpDate,
        ),
        isTrue,
      );
      expect(reloj.source, ServerTimeSource.httpDate);
      // El contexto siempre puede sustituir a una cabecera.
      expect(
        aceptar(
          servidor.add(const Duration(minutes: 11)),
          origen: ServerTimeSource.context,
        ),
        isTrue,
      );
    });

    test('suspensión prolongada: la referencia queda obsoleta', () {
      aceptar(servidor);
      tel.suspender(const Duration(minutes: 45));
      // El monotónico no avanzó: seguir sumándolo daría 11:00 en vez de 11:45.
      expect(reloj.synchronized, isFalse);
      expect(reloj.nowUtc(), tel.telefono);
      expect(reloj.offset, isNull);
    });

    test('reanudar sin internet: hora provisional identificable', () {
      aceptar(servidor);
      tel.suspender(const Duration(hours: 9)); // cruza la medianoche
      expect(BusinessClock.synchronized, isFalse);
      // Hora provisional = la del teléfono, y se sabe que no es oficial.
      expect(
        BusinessClock.now(),
        BusinessClock.fromInstant(tel.telefono.toIso8601String()),
      );
      // Al llegar una muestra vuelve a ser oficial.
      aceptar(tel.telefono.add(const Duration(minutes: 3)));
      expect(BusinessClock.synchronized, isTrue);
      expect(reloj.offset, const Duration(minutes: 3));
    });

    test('una petición que atravesó una suspensión se descarta', () {
      // Salió antes de dormir y volvió al despertar: el monotónico midió
      // 300 ms, pero en la pared pasaron 40 min. La hora del servidor sería
      // la de antes de dormir.
      expect(
        reloj.acceptSample(
          serverUtc: servidor,
          latency: const Duration(milliseconds: 300),
          wallLatency: const Duration(minutes: 40),
          source: ServerTimeSource.httpDate,
        ),
        isFalse,
      );
      expect(reloj.synchronized, isFalse);
      // Un viaje normal (pared y monotónico coinciden) sí se acepta.
      expect(
        reloj.acceptSample(
          serverUtc: servidor,
          latency: const Duration(milliseconds: 300),
          wallLatency: const Duration(milliseconds: 310),
          source: ServerTimeSource.httpDate,
        ),
        isTrue,
      );
    });

    test('al quedar obsoleta avisa una sola vez y fuera del build', () async {
      var avisos = 0;
      aceptar(servidor);
      reloj.addListener(() => avisos++);
      tel.suspender(const Duration(minutes: 45));
      expect(reloj.synchronized, isFalse);
      expect(reloj.nowUtc(), tel.telefono);
      // El aviso no es síncrono (podría ocurrir dentro de un build).
      expect(avisos, 0);
      await Future<void>.delayed(Duration.zero);
      expect(avisos, 1);
      // Más lecturas con la referencia obsoleta no repiten el aviso.
      reloj.nowUtc();
      await Future<void>.delayed(Duration.zero);
      expect(avisos, 1);
      // Con una muestra nueva vuelve a ser oficial (y avisa).
      aceptar(tel.telefono.add(const Duration(minutes: 1)));
      expect(avisos, 2);
      expect(reloj.synchronized, isTrue);
    });

    test('una pausa corta no invalida la referencia', () {
      aceptar(servidor);
      tel.suspender(const Duration(seconds: 90));
      expect(reloj.synchronized, isTrue);
    });

    test(
      'cambio manual de hora hacia atrás: la referencia sigue coherente',
      () {
        aceptar(servidor);
        tel.avanzar(const Duration(minutes: 5));
        tel.cambiarHoraTelefono(-const Duration(hours: 3));
        expect(reloj.synchronized, isTrue);
        expect(reloj.nowUtc(), servidor.add(const Duration(minutes: 5)));
      },
    );

    test('cambio manual hacia adelante: se trata como posible suspensión', () {
      aceptar(servidor);
      tel.cambiarHoraTelefono(const Duration(hours: 3));
      expect(reloj.synchronized, isFalse);
    });

    test('una referencia demasiado antigua deja de ser oficial', () {
      aceptar(servidor);
      tel.avanzar(const Duration(hours: 11, minutes: 59));
      expect(reloj.synchronized, isTrue);
      tel.avanzar(const Duration(minutes: 2));
      expect(reloj.synchronized, isFalse);
    });

    test('solo avisa de correcciones relevantes', () {
      var avisos = 0;
      reloj.addListener(() => avisos++);
      aceptar(servidor); // primera sincronización
      expect(avisos, 1);
      tel.avanzar(const Duration(minutes: 1));
      aceptar(servidor.add(const Duration(minutes: 1, milliseconds: 300)));
      expect(avisos, 1); // 0,3 s: irrelevante
      tel.avanzar(const Duration(minutes: 1));
      aceptar(servidor.add(const Duration(minutes: 5)));
      expect(avisos, 2);
    });
  });

  group('cabecera Date en ApiClient', () {
    test('una cabecera inválida se descarta y la petición sigue', () async {
      final muestras = <ServerDateSample>[];
      final client = ApiClient(
        transport: _Transporte(
          const ApiResponse(200, '{"a":1}', {'date': 'mañana por la tarde'}),
        ),
        token: () => null,
        onServerDate: muestras.add,
      );
      expect(await client.get('/x', auth: false), {'a': 1});
      expect(muestras, isEmpty);
    });

    test('una cabecera válida llega al reloj', () async {
      final client = ApiClient(
        transport: _Transporte(
          ApiResponse(200, '{"a":1}', {'date': HttpDate.format(servidor)}),
        ),
        token: () => null,
        onServerDate: (m) => reloj.acceptSample(
          serverUtc: m.serverUtc,
          latency: m.latency,
          source: ServerTimeSource.httpDate,
        ),
      );
      await client.get('/x', auth: false);
      expect(reloj.synchronized, isTrue);
      expect(reloj.nowUtc().difference(servidor).inSeconds.abs(), lessThan(2));
    });
  });
}
