import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:man_power_app/app/bootstrap.dart';
import 'package:man_power_app/core/config/app_config.dart';
import 'package:man_power_app/core/network/api_exception.dart';
import 'package:man_power_app/core/network/api_transport.dart';
import 'package:man_power_app/core/network/network_providers.dart';
import 'package:man_power_app/core/storage/token_storage.dart';
import 'package:man_power_app/features/asistencias/domain/asistencia.dart';
import 'package:man_power_app/features/asistencias/domain/jornada_en_vivo.dart';
import 'package:man_power_app/features/asistencias/presentation/asistencias_providers.dart';
import 'package:man_power_app/features/asistencias/presentation/marcaciones_mes_view_model.dart';
import 'package:man_power_app/features/auth/public/providers.dart';
import 'package:man_power_app/features/inicio/presentation/jornada_hoy_view_model.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../support/fake_api_backend.dart';
import '../../support/fake_equipo.dart';
import '../../support/reloj_negocio.dart';

/// Cuenta las consultas de marcaciones, con su `page` y `limit`.
class _Contador implements ApiTransport {
  _Contador(this.backend);

  final ApiTransport backend;
  final consultas = <Map<String, String>>[];

  @override
  Future<ApiResponse> send(ApiRequest request) {
    if (request.path == '/mis-asistencias/marcaciones') {
      consultas.add(request.query);
    }
    return backend.send(request);
  }
}

final _hoy = PeriodoAsistencia(DateTime(2026, 12, 8), DateTime(2026, 12, 8));

/// Instante UTC de una hora de pared de Bolivia del martes 8 de diciembre.
DateTime _bo(int hora, [int minuto = 0]) =>
    DateTime.utc(2026, 12, 8, hora + 4, minuto);

Future<({ProviderContainer c, FakeApiBackend backend, _Contador red})> _sesion({
  bool vinculado = false,
  DateTime? vigencia,
}) async {
  RelojDePrueba.instalar();
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final backend = FakeApiBackend(
    latency: Duration.zero,
    dispositivoVinculado: vinculado,
    vigenciaMarcacionMovil: vigencia,
  );
  final red = _Contador(conEquipoAprobado(backend));
  final c = ProviderContainer(
    retry: reintentoLectura,
    overrides: [
      ...appOverrides(
        prefs: prefs,
        config: const AppConfig(apiBaseUrl: 'https://test.local/api'),
      ),
      apiTransportProvider.overrideWithValue(red),
      equipoDePrueba(),
      tokenStorageProvider.overrideWithValue(MemoryTokenStorage()),
    ],
  );
  addTearDown(c.dispose);
  await c.read(authViewModelProvider.future);
  await c.read(authViewModelProvider.notifier).signIn('mgarcia', 'secreto');
  return (c: c, backend: backend, red: red);
}

extension on ProviderContainer {
  /// Espera los datos de hoy y devuelve la jornada interpretada.
  Future<JornadaEnVivo> jornada() async {
    final sub = listen(jornadaEnVivoProvider, (_, _) {});
    addTearDown(sub.close);
    await read(jornadaDelDiaProvider(_hoy.inicio).future);
    await read(registrosPeriodoProvider(_hoy).future);
    await read(tramosReferenciaProvider.future);
    return sub.read()!;
  }
}

void main() {
  test('las marcas del reloj y del celular figuran en el historial', () async {
    final s = await _sesion(vinculado: true);
    s.backend.marcacion(1042)
      ..sembrar(_bo(9), motivos: const [])
      ..sembrar(_bo(8), estado: 'PENDIENTE', motivos: ['PRECISION_BAJA'])
      ..sembrar(_bo(7), estado: 'RECHAZADA', motivos: ['FUERA_DE_RADIO']);
    final registros = await s.c.read(registrosPeriodoProvider(_hoy).future);
    expect(registros.completo, isTrue);
    final fuentes = {for (final m in registros.marcas) m.fuente};
    expect(fuentes, {FuenteMarca.biometrico, FuenteMarca.movil});
    final moviles = registros.marcas.where(
      (m) => m.fuente == FuenteMarca.movil,
    );
    expect(moviles.map((m) => m.estado), [
      EstadoMarca.valida,
      EstadoMarca.pendiente,
      EstadoMarca.rechazada,
    ]);
    // Las rechazadas y pendientes siguen en el historial con su motivo.
    expect(moviles.last.motivos, ['FUERA_DE_RADIO']);
    expect(registros.enRevision, 1);
    final reporte = await s.c.read(
      reporteAsistenciasProvider(PeriodoAsistencia(_hoy.inicio, _hoy.fin))
          .future,
    );
    expect(reporte.marcasPendientes, 1);
  });

  test(
    'un empleado sin reloj vinculado igual ve sus marcas del celular',
    () async {
      final s = await _sesion();
      s.backend.marcacion(1042).sembrar(_bo(7, 30));
      final registros = await s.c.read(registrosPeriodoProvider(_hoy).future);
      expect(registros.marcas, hasLength(1));
      final reporte = await s.c.read(
        reporteAsistenciasProvider(PeriodoAsistencia(_hoy.inicio, _hoy.fin))
            .future,
      );
      expect(reporte.dispositivoVinculado, isFalse);
      final j = await s.c.jornada();
      expect(j.marcasRegistradas, 1);
    },
  );

  test(
    'con vigencia, la marca válida entra en los tramos como MOVIL',
    () async {
      final s = await _sesion();
      s.backend.marcacion(1042).sembrar(_bo(7, 30));
      final j = await s.c.jornada();
      expect(j.origen, OrigenJornada.oficial);
      expect(j.fuentes.first, FuenteMarca.movil);
      expect(j.tieneTramoAbierto, isTrue);
      expect(j.minutosEn(11 * 60), 210);
    },
  );

  test('antes de la vigencia el reporte no la computa: se estima', () async {
    final s = await _sesion(vigencia: DateTime.utc(2026, 12, 9));
    s.backend.marcacion(1042).sembrar(_bo(7, 30));
    final dia = await s.c.read(jornadaDelDiaProvider(_hoy.inicio).future);
    expect(JornadaEnVivo.tieneTramosOficiales(dia), isFalse);
    final j = await s.c.jornada();
    expect(j.origen, OrigenJornada.estimacion);
    expect(j.esProvisional, isTrue);
    expect(j.minutosEn(11 * 60), 210);
  });

  test('las pendientes no suman y las rechazadas nunca cuentan', () async {
    final s = await _sesion();
    s.backend.marcacion(1042)
      ..sembrar(_bo(7, 30), estado: 'PENDIENTE', motivos: ['PRECISION_BAJA'])
      ..sembrar(_bo(7, 45), estado: 'RECHAZADA', motivos: ['FUERA_DE_RADIO']);
    final j = await s.c.jornada();
    expect(j.origen, OrigenJornada.estimacion);
    expect(j.marcasRegistradas, 0);
    expect(j.minutosEn(11 * 60), 0);
    expect(j.marcasEnRevision, 1);
  });

  test(
    'escenario 16: la marca aprobada por RRHH aparece al actualizar',
    () async {
      final s = await _sesion();
      final id = s.backend
          .marcacion(1042)
          .sembrar(
            _bo(7, 30),
            estado: 'PENDIENTE',
            motivos: ['PRECISION_BAJA'],
          );
      var j = await s.c.jornada();
      expect(j.minutosEn(11 * 60), 0);
      final periodo = PeriodoAsistencia(_hoy.inicio, _hoy.fin);
      expect(
        (await s.c.read(reporteAsistenciasProvider(periodo).future))
            .marcasPendientes,
        1,
      );

      s.backend.marcacion(1042).resolver(id, 'APROBADA');
      s.c.read(refrescarAsistenciasProvider)();
      j = await s.c.jornada();
      await s.c.read(reporteAsistenciasProvider(periodo).future);

      final registros = await s.c.read(registrosPeriodoProvider(_hoy).future);
      expect(registros.marcas.single.estado, EstadoMarca.aprobada);
      expect(registros.marcas.single.etiquetaEstado, 'Aprobada por RRHH');
      expect(j.origen, OrigenJornada.oficial);
      expect(j.fuentes.first, FuenteMarca.movil);
      expect(j.minutosEn(11 * 60), 210);
      expect(j.marcasEnRevision, 0);
      expect(
        (await s.c.read(reporteAsistenciasProvider(periodo).future))
            .marcasPendientes,
        0,
      );
    },
  );

  test(
    'una marca rechazada por RRHH se queda en el historial sin sumar',
    () async {
      final s = await _sesion();
      final id = s.backend
          .marcacion(1042)
          .sembrar(
            _bo(7, 30),
            estado: 'PENDIENTE',
            motivos: ['HORA_TELEFONO_DESFASADA'],
          );
      s.backend.marcacion(1042).resolver(id, 'RECHAZADA');
      final j = await s.c.jornada();
      expect(j.marcasRegistradas, 0);
      final registros = await s.c.read(registrosPeriodoProvider(_hoy).future);
      expect(registros.marcas.single.estado, EstadoMarca.rechazada);
    },
  );

  group('periodos con 0, 30, 31, 100 y 101 marcas', () {
    for (final (n, paginas) in [(0, 1), (30, 1), (31, 1), (100, 1), (101, 2)]) {
      test(
        '$n marcas: $paginas consulta(s) con limit=100 y registros completos',
        () async {
          final s = await _sesion();
          for (var i = 0; i < n; i++) {
            s.backend.marcacion(1042).sembrar(_bo(0, i));
          }
          final registros = await s.c.read(
            registrosPeriodoProvider(_hoy).future,
          );
          expect(registros.marcas, hasLength(n));
          expect(registros.total, n);
          expect(registros.completo, isTrue);
          expect(s.red.consultas, hasLength(paginas));
          expect(s.red.consultas.map((q) => q['limit']), everyElement('100'));
          expect(s.red.consultas.map((q) => q['page']), [
            for (var p = 1; p <= paginas; p++) '$p',
          ]);
          // Más reciente primero.
          for (var i = 1; i < registros.marcas.length; i++) {
            expect(
              registros.marcas[i - 1].instante.isAfter(
                registros.marcas[i].instante,
              ),
              isTrue,
            );
          }
        },
      );
    }

    test('el historial mensual sigue paginado de 30 en 30', () async {
      final s = await _sesion();
      for (var i = 0; i < 31; i++) {
        s.backend.marcacion(1042).sembrar(_bo(0, i));
      }
      s.c.listen(marcacionesMesViewModelProvider, (_, _) {});
      await s.c.read(
        marcacionesProvider(
          ConsultaMarcaciones(s.c.read(periodoMesActualProvider), 1),
        ).future,
      );
      var vm = s.c.read(marcacionesMesViewModelProvider);
      expect(vm.pagina, 1);
      expect(vm.total, 31);
      expect(vm.valor.value!.data, hasLength(30));
      expect(vm.valor.value!.totalPages, 2);
      expect(s.red.consultas.last['limit'], '30');

      s.c.read(marcacionesMesViewModelProvider.notifier).irA(2);
      await s.c.read(
        marcacionesProvider(
          ConsultaMarcaciones(s.c.read(periodoMesActualProvider), 2),
        ).future,
      );
      vm = s.c.read(marcacionesMesViewModelProvider);
      expect(vm.pagina, 2);
      expect(vm.valor.value!.data, hasLength(1));

      s.c.read(marcacionesMesViewModelProvider.notifier).reiniciar();
      expect(s.c.read(marcacionesMesViewModelProvider).pagina, 1);
    });

    test(
      'la consulta del día y la del historial tienen identidad distinta',
      () {
        final a = ConsultaMarcaciones(_hoy, 1);
        final b = ConsultaMarcaciones(_hoy, 1, limit: 100);
        expect(a, isNot(b));
        expect(a, ConsultaMarcaciones(_hoy, 1, limit: 30));
        expect(a.hashCode, isNot(b.hashCode));
      },
    );
  });

  test(
    'si una página adicional falla, el cálculo no se presenta completo',
    () async {
      final s = await _sesion(vigencia: DateTime.utc(2026, 12, 9));
      for (var i = 0; i < 101; i++) {
        s.backend.marcacion(1042).sembrar(_bo(0, i));
      }
      // La primera página pasa; la segunda falla en todos los intentos.
      s.backend.interceptarSiguiente(
        'GET',
        '/mis-asistencias/marcaciones',
        (procesar) => procesar(),
      );
      for (var i = 0; i < 6; i++) {
        s.backend.interceptarSiguiente(
          'GET',
          '/mis-asistencias/marcaciones',
          (_) => const ApiResponse(500, '{"message":"Error"}'),
        );
      }
      final j = await s.c.jornada();
      final registros = await s.c.read(registrosPeriodoProvider(_hoy).future);
      expect(registros.completo, isFalse);
      expect(registros.marcas, hasLength(100));
      // Sin tramos oficiales y con registros incompletos no hay cifra.
      expect(j.origen, OrigenJornada.insuficiente);
      expect(j.minutosEn(11 * 60), isNull);
    },
  );

  group('fallo de la página 2', () {
    Future<({ProviderContainer c, FakeApiBackend backend, _Contador red})>
    con101(ApiResponse Function() fallo) async {
      final s = await _sesion();
      for (var i = 0; i < 101; i++) {
        s.backend.marcacion(1042).sembrar(_bo(0, i));
      }
      s.backend.interceptarSiguiente(
        'GET',
        '/mis-asistencias/marcaciones',
        (procesar) => procesar(),
      );
      s.backend.interceptarSiguiente(
        'GET',
        '/mis-asistencias/marcaciones',
        (_) => fallo(),
      );
      return s;
    }

    test('sin red: incompleto, igual que con un error del servidor', () async {
      final s = await con101(() => throw const NetworkException());
      final r = await s.c
          .read(asistenciasRepositoryProvider)
          .obtenerRegistros(_hoy);
      expect(r.completo, isFalse);
      expect(r.marcas, hasLength(100));
    });

    test('formato ilegible: incompleto', () async {
      final s = await con101(
        () => const ApiResponse(
          200,
          '{"data":[{"fechaMarcacion":"ayer"}],'
          '"total":101,"page":2,"limit":100,"totalPages":2}',
        ),
      );
      final r = await s.c
          .read(asistenciasRepositoryProvider)
          .obtenerRegistros(_hoy);
      expect(r.completo, isFalse);
    });

    test('sesión terminada: es un error, no un resultado parcial', () async {
      final s = await con101(
        () => const ApiResponse(401, '{"message":"Unauthorized"}'),
      );
      await expectLater(
        s.c.read(asistenciasRepositoryProvider).obtenerRegistros(_hoy),
        throwsA(isA<ApiException>().having((e) => e.statusCode, 'estado', 401)),
      );
    });
  });

  test('sin el reporte no se estima: podría haber tramos oficiales', () async {
    final s = await _sesion();
    s.backend.marcacion(1042).sembrar(_bo(7, 30));
    s.backend.interceptarSiguiente(
      'GET',
      '/mis-asistencias',
      (_) => const ApiResponse(400, '{"message":"Error"}'),
    );
    final sub = s.c.listen(jornadaEnVivoProvider, (_, _) {});
    addTearDown(sub.close);
    await expectLater(
      s.c.read(jornadaDelDiaProvider(_hoy.inicio).future),
      throwsA(isA<ApiException>()),
    );
    await s.c.read(registrosPeriodoProvider(_hoy).future);
    expect(sub.read()!.origen, OrigenJornada.insuficiente);
    expect(sub.read()!.minutosEn(11 * 60), isNull);

    // Al actualizar se recupera.
    s.c.read(refrescarAsistenciasProvider)();
    expect((await s.c.jornada()).origen, OrigenJornada.oficial);
  });

  test(
    'reloj y celular al llegar: la estimación y ManPower coinciden',
    () async {
      Future<JornadaEnVivo> con(DateTime? vigencia) async {
        final s = await _sesion(vigencia: vigencia);
        s.backend.marcacion(1042)
          ..sembrar(_bo(7, 30))
          ..sembrar(_bo(7, 33));
        return s.c.jornada();
      }

      final estimada = await con(DateTime.utc(2026, 12, 9));
      final oficial = await con(null);
      expect(estimada.origen, OrigenJornada.estimacion);
      expect(oficial.origen, OrigenJornada.oficial);
      expect(estimada.marcas, oficial.marcas);
      expect(estimada.minutosEn(11 * 60), 210);
      expect(oficial.minutosEn(11 * 60), 210);
    },
  );

  test('leer la jornada consulta una sola vez cada dato', () async {
    final s = await _sesion();
    s.backend.marcacion(1042).sembrar(_bo(7, 30));
    await s.c.jornada();
    s.c.listen(jornadaHoyViewModelProvider, (_, _) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.red.consultas, hasLength(1));
    s.c.read(refrescarAsistenciasProvider)();
    await s.c.jornada();
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(s.red.consultas, hasLength(2));
  });

  test('si el total baja, el historial pasa a la última página', () async {
    final s = await _sesion();
    for (var i = 0; i < 31; i++) {
      s.backend.marcacion(1042).sembrar(_bo(0, i));
    }
    s.c.listen(marcacionesMesViewModelProvider, (_, _) {});
    s.c.read(marcacionesMesViewModelProvider.notifier).irA(9);
    for (var i = 0; i < 20 && s.red.consultas.last['page'] != '2'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final vm = s.c.read(marcacionesMesViewModelProvider);
    expect(vm.pagina, 2);
    expect(vm.valor.value!.data, hasLength(1));
    // Página 1 (inicial), 9 (fuera del total) y 2: sin bucles.
    expect(s.red.consultas.length, lessThanOrEqualTo(3));
  });

  test(
    'Inicio, el detalle y Perfil leen la misma jornada interpretada',
    () async {
      final s = await _sesion(vigencia: DateTime.utc(2026, 12, 9));
      s.backend.marcacion(1042)
        ..sembrar(_bo(7, 30))
        ..sembrar(_bo(8), estado: 'PENDIENTE', motivos: ['PRECISION_BAJA']);
      final vivo = await s.c.jornada();
      s.c.listen(jornadaHoyViewModelProvider, (_, _) {});
      await s.c.read(registrosPeriodoProvider(_hoy).future);
      final inicio = s.c.read(jornadaHoyViewModelProvider).value!;
      expect(inicio.vivo!.origen, vivo.origen);
      expect(inicio.huecos, vivo.marcas);
      expect(inicio.vivo!.marcasEnRevision, 1);
      expect(inicio.marcas, hasLength(1));
      // Perfil: marcas registradas y en revisión salen del mismo resultado.
      expect(vivo.marcasRegistradas, 1);
      expect(vivo.marcasEnRevision, 1);
    },
  );
}
