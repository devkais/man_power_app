/// Esperas del servidor, resultados incompletos y respuestas ilegibles.
library;

import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/core/errors/app_exception.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/core/utils/server_clock.dart';
import 'package:man_power_app/features/asistencias/domain/registros_periodo.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/asistencias/presentation/frescura_providers.dart';

import '../../support/reloj_negocio.dart';

final _hoy = periodoDelDia(DateTime(2026, 12, 8));
final _registros = registrosPeriodoProvider(_hoy);

ApiResponse _limite(int? segundos) => ApiResponse(429, '{"message":"x"}', {
  if (segundos != null) 'retry-after': '$segundos',
});

/// 101 marcas en dos páginas; [fallos] sustituye la siguiente respuesta de
/// cada página.
class _Red implements ApiTransport {
  final fallos = <int, ApiResponse>{};
  final paginas = <int>[];

  @override
  Future<ApiResponse> send(ApiRequest request) async {
    final n = int.parse(request.query['page']!);
    paginas.add(n);
    return fallos.remove(n) ??
        ApiResponse(
          200,
          jsonEncode({
            'data': [
              for (var i = n == 1 ? 0 : 100; i < (n == 1 ? 100 : 101); i++)
                {
                  'fechaMarcacion': DateTime.utc(
                    2026,
                    12,
                    8,
                    14,
                    -i,
                  ).toIso8601String(),
                },
            ],
            'total': 101,
            'page': n,
            'limit': 100,
            'totalPages': 2,
          }),
        );
  }
}

class _Prueba {
  _Prueba({Duration? Function(int, Object)? retry}) {
    c = ProviderContainer(
      retry: retry ?? (_, _) => null,
      overrides: [
        apiTransportProvider.overrideWithValue(red),
        tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
      ],
    );
    addTearDown(c.dispose);
  }

  final reloj = RelojDePrueba.instalar();
  final red = _Red();
  late final ProviderContainer c;

  AsyncValue<RegistrosPeriodo> get valor => c.read(_registros);

  Future<void> abrir() async {
    c.listen(_registros, (_, _) {});
    await pumpEventQueue();
  }

  Future<void> recargar() async {
    c.read(refrescarAsistenciasProvider)();
    await pumpEventQueue();
  }
}

void main() {
  group('429 en la primera página', () {
    test('de 1 s: se respeta el segundo entero', () async {
      final p = _Prueba()..red.fallos[1] = _limite(1);
      await p.abrir();
      expect(p.red.paginas, [1]);
      p.reloj.avanzar(const Duration(milliseconds: 999));
      await p.recargar();
      expect(p.red.paginas, [1]);
      expect(p.valor.error, isA<ApiException>());
      p.reloj.avanzar(const Duration(milliseconds: 1));
      await p.recargar();
      expect(p.red.paginas, [1, 1, 2]);
      expect(p.valor.value!.completo, isTrue);
    });

    for (final (nombre, ajuste) in [
      ('sin ajustar la hora', Duration.zero),
      ('si la hora de negocio se atrasa', const Duration(minutes: -10)),
      ('si la hora de negocio se adelanta', const Duration(minutes: 10)),
    ]) {
      testWidgets('el reintento automático sale a la red $nombre', (
        tester,
      ) async {
        final p = _Prueba(retry: reintentoLectura)..red.fallos[1] = _limite(1);
        p.c.listen(_registros, (_, _) {});
        await tester.pump();
        expect(p.red.paginas, [1]);
        if (ajuste != Duration.zero) {
          p.reloj.reloj.acceptSample(
            serverUtc: p.reloj.telefono.add(ajuste),
            latency: Duration.zero,
            source: ServerTimeSource.context,
          );
        }
        // El ajuste no acorta la espera.
        p.c.read(refrescarAsistenciasProvider)();
        await tester.pump();
        expect(p.red.paginas, [1]);

        p.reloj.avanzar(const Duration(seconds: 2));
        await tester.pump(const Duration(seconds: 2));
        await tester.pump();
        expect(p.red.paginas, [1, 1, 2]);
        expect(p.valor.value!.completo, isTrue);
        p.c.dispose();
      });
    }

    test('una respuesta anterior que llega tarde no anula la espera', () async {
      RelojDePrueba.instalar();
      final frescura = FrescuraConsultas();
      final lenta = Completer<int>();
      final primera = frescura.consultar('a', () => lenta.future);
      await expectLater(
        frescura.consultar<int>(
          'a',
          () async => throw const ApiException('x', statusCode: 429),
        ),
        throwsA(isA<ApiException>()),
      );
      lenta.complete(1);
      expect(await primera, 1);
      expect(frescura.enEspera('a'), isTrue);
    });
  });

  group('429 en la segunda página', () {
    for (final (nombre, cabecera, espera) in [
      ('de 120 s', 120, 120),
      ('sin Retry-After (60 s)', null, 60),
    ]) {
      test('$nombre: parciales a la vista y sin consultar', () async {
        final p = _Prueba()..red.fallos[2] = _limite(cabecera);
        await p.abrir();
        expect(p.red.paginas, [1, 2]);

        void parciales() {
          expect(p.red.paginas, [1, 2]);
          expect(p.valor.hasError, isFalse);
          expect(p.valor.value!.marcas, hasLength(100));
          expect(p.valor.value!.completo, isFalse);
        }

        parciales();
        await p.recargar();
        parciales();
        p.reloj.avanzar(Duration(seconds: espera - 1));
        await p.recargar();
        parciales();

        // Al vencer se repite entera.
        p.reloj.avanzar(const Duration(seconds: 1));
        await p.recargar();
        expect(p.red.paginas, [1, 2, 1, 2]);
        expect(p.valor.value!.marcas, hasLength(101));
        expect(p.valor.value!.completo, isTrue);
      });
    }

    test(
      'al reabrir la pantalla durante la espera siguen los parciales',
      () async {
        final p = _Prueba()..red.fallos[2] = _limite(120);
        final sub = p.c.listen(_registros, (_, _) {});
        await pumpEventQueue();
        sub.close();
        await pumpEventQueue();
        expect(p.c.read(_registros.exists), isFalse);
        await p.abrir();
        expect(p.red.paginas, [1, 2]);
        expect(p.valor.value!.marcas, hasLength(100));
      },
    );
  });

  test(
    'una consulta incompleta por otra causa no cuenta como fresca',
    () async {
      final p = _Prueba()..red.fallos[2] = const ApiResponse(500, '{}');
      await p.abrir();
      final frescura = p.c.read(frescuraConsultasProvider);
      expect(p.valor.value!.completo, isFalse);
      expect(frescura.vencida(claveRegistros(_hoy)), isTrue);
      await p.recargar();
      expect(p.valor.value!.completo, isTrue);
      expect(frescura.vencida(claveRegistros(_hoy)), isFalse);
    },
  );

  group('respuesta ilegible', () {
    for (final (nombre, cuerpo) in [
      ('HTML', '<html>proxy</html>'),
      ('vacía', ''),
      ('lista en lugar de objeto', '[]'),
      (
        'total con otro tipo',
        '{"data":[],"total":"101","page":1,"limit":100,"totalPages":2}',
      ),
      (
        'marca que no es un objeto',
        '{"data":[1],"total":101,"page":1,"limit":100,"totalPages":2}',
      ),
    ]) {
      test('$nombre, en la primera página: error breve', () async {
        final p = _Prueba()..red.fallos[1] = ApiResponse(200, cuerpo);
        await p.abrir();
        expect(p.red.paginas, [1]);
        expect(
          p.valor.error,
          isA<AppException>().having(
            (e) => e.message,
            'mensaje',
            'No pudimos cargar tus asistencias.',
          ),
        );
      });

      test('$nombre, en la segunda: se conserva la primera', () async {
        final p = _Prueba()..red.fallos[2] = ApiResponse(200, cuerpo);
        await p.abrir();
        expect(p.red.paginas, [1, 2]);
        expect(p.valor.hasError, isFalse);
        expect(p.valor.value!.marcas, hasLength(100));
        expect(p.valor.value!.completo, isFalse);
      });
    }

    test('el mensaje propio de la API pasa intacto', () async {
      final p = _Prueba()
        ..red.fallos[1] = const ApiResponse(400, '{"message":"Periodo largo"}');
      await p.abrir();
      expect(
        p.valor.error,
        isA<ApiException>().having(
          (e) => e.message,
          'mensaje',
          'Periodo largo',
        ),
      );
    });
  });
}
